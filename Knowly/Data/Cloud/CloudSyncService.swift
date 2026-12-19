import Foundation

// Chunked snapshot sync against user_app_state (+ chunks), web
// cloud-app-state.ts semantics:
// - chunks land first under a fresh generation; the manifest flip
//   is the atomic commit point, compare-and-swap on updated_at;
// - a manifest-write error is ambiguous (may have committed), so a
//   staged generation is NEVER discarded on that path — only when
//   the chunk upload itself failed or the CAS matched zero rows;
// - obsolete generations are reclaimed only by the locked prune
//   RPC; there is no client-side delete fallback for reclaim;
// - missing-backend probes: chunk table absent -> inline envelope
//   when it fits and the DB is migrated, otherwise an actionable
//   error naming the migration; format_version absent -> retry
//   plain writes without it. (Live state 18 Dec 2026: unlimited-sync
//   migration run, chunks/format_version/prune verified; probes stay
//   because other deployments and schema caches lag.)

struct CloudCopy {
    var snapshot: JSONValue
    var updatedAt: String
}

enum CloudSyncFailure: Error {
    case message(String)
    var text: String {
        if case .message(let text) = self { return text }
        return "Sync failed."
    }
}

final class CloudSyncService {
    private let client: SupabaseClient
    /// Progress for the honest sync status line ("chunk 3 of 12").
    var onChunkProgress: ((_ done: Int, _ total: Int) -> Void)?

    init(client: SupabaseClient) { self.client = client }

    private func fail(_ text: String) -> CloudSyncFailure {
        .message(text)
    }

    // MARK: Load

    func load(userID: String, accessToken: String) async throws
        -> CloudCopy? {
        guard let row = try await client.selectOne(
            table: "user_app_state", columns: "payload,updated_at",
            filters: [.eq("user_id", userID)],
            accessToken: accessToken),
              let payload = row["payload"],
              let updatedAt = row["updated_at"]?.stringValue else {
            return nil
        }
        return try await decodeRow(payload: payload,
                                   updatedAt: updatedAt,
                                   userID: userID,
                                   accessToken: accessToken,
                                   retryOnFlip: true)
    }

    private func decodeRow(payload: JSONValue, updatedAt: String,
                           userID: String, accessToken: String,
                           retryOnFlip: Bool) async throws -> CloudCopy {
        if SyncManifest.isUnknownEnvelope(payload) {
            throw fail("This cloud copy was saved by a newer version "
                + "of Knowly. Update Knowly on this device to open "
                + "it — your local library was left untouched.")
        }
        guard let manifest = SyncManifest(payload: payload) else {
            guard payload.objectValue != nil else {
                throw fail(SyncCodecError.notAnObject.message)
            }
            return CloudCopy(snapshot: payload, updatedAt: updatedAt)
        }
        do {
            let chunks: [String]
            if manifest.storage == "inline" {
                chunks = manifest.data ?? []
            } else {
                chunks = try await readChunks(
                    userID: userID,
                    generation: manifest.generation ?? "",
                    accessToken: accessToken)
            }
            return CloudCopy(
                snapshot: try SyncCodec.decode(manifest: manifest,
                                               chunks: chunks),
                updatedAt: updatedAt)
        } catch {
            // Another device may have flipped the manifest
            // mid-download and pruned the generation being read.
            // Re-read once; retry only if the generation changed.
            guard retryOnFlip, manifest.storage != "inline",
                  let row = try? await client.selectOne(
                    table: "user_app_state",
                    columns: "payload,updated_at",
                    filters: [.eq("user_id", userID)],
                    accessToken: accessToken),
                  let nextPayload = row["payload"],
                  let nextUpdated = row["updated_at"]?.stringValue,
                  let next = SyncManifest(payload: nextPayload),
                  next.generation != manifest.generation else {
                throw mapCodecError(error)
            }
            return try await decodeRow(
                payload: nextPayload, updatedAt: nextUpdated,
                userID: userID, accessToken: accessToken,
                retryOnFlip: false)
        }
    }

    private func mapCodecError(_ error: Error) -> Error {
        if let codec = error as? SyncCodecError {
            return fail(codec.message)
        }
        return error
    }

    private func readChunks(userID: String, generation: String,
                            accessToken: String) async throws
        -> [String] {
        var rows: [(index: Int, data: String)] = []
        var offset = 0
        while true {
            let page = try await client.select(
                table: "user_app_state_chunks",
                columns: "chunk_index,data",
                filters: [.eq("user_id", userID),
                          .eq("generation", generation)],
                order: "chunk_index.asc",
                limit: SyncConstants.chunkReadPage, offset: offset,
                accessToken: accessToken)
            for row in page {
                if let index = row["chunk_index"]?.numberValue,
                   let data = row["data"]?.stringValue {
                    rows.append((Int(index), data))
                }
            }
            onChunkProgress?(rows.count, max(rows.count, 1))
            if page.count < SyncConstants.chunkReadPage { break }
            offset += SyncConstants.chunkReadPage
        }
        return rows.sorted { $0.index < $1.index }.map(\.data)
    }

    // MARK: Prepare (plain / chunks / inline decision)

    private struct Prepared {
        var payload: JSONValue
        var formatVersion: Int  // 1 plain, 2 chunks, 3 inline
        var generation: String?
    }

    private func prepare(userID: String, snapshot: JSONValue,
                         accessToken: String) async throws -> Prepared {
        let plainBytes = try snapshot.serializedData().count
        if plainBytes <= SyncConstants.maxPlainBytes {
            return Prepared(payload: snapshot, formatVersion: 1,
                            generation: nil)
        }
        let encoded: SyncCodec.Encoded
        do {
            encoded = try SyncCodec.encode(snapshot: snapshot)
        } catch let error as SyncCodecError {
            throw fail(error.message)
        }
        // Free quota held by obsolete generations before staging.
        try? await reclaim(userID: userID, force: false,
                           expectedUpdatedAt: nil,
                           accessToken: accessToken)
        let generation = UUID().uuidString.lowercased()
        let wroteChunks: Bool
        do {
            wroteChunks = try await writeChunks(
                userID: userID, generation: generation,
                chunks: encoded.chunks, accessToken: accessToken)
        } catch {
            // Partial generation never committed: safe to discard.
            await discardStaged(userID: userID, generation: generation,
                                accessToken: accessToken)
            throw error
        }
        if wroteChunks {
            var manifest = encoded.manifest
            manifest.generation = generation
            return Prepared(payload: manifest.wrapped,
                            formatVersion: 2, generation: generation)
        }
        // Chunk table unreachable: inline envelope if it fits.
        var inline = encoded.manifest
        inline.storage = "inline"
        inline.data = encoded.chunks
        let inlinePayload = inline.wrapped
        let inlineBytes = try inlinePayload.serializedData().count
        if inlineBytes <= SyncConstants.maxPlainBytes {
            if await migrationMissing(userID: userID,
                                      accessToken: accessToken) {
                throw fail(migrationMessage(plainBytes: plainBytes,
                                            snapshot: snapshot))
            }
            return Prepared(payload: inlinePayload, formatVersion: 3,
                            generation: nil)
        }
        throw fail(migrationMessage(plainBytes: plainBytes,
                                    snapshot: snapshot))
    }

    private func migrationMessage(plainBytes: Int,
                                  snapshot: JSONValue) -> String {
        let mb = Double(plainBytes) / 1_048_576
        return String(
            format: "Your library is %.1f MB, too large for the old "
                + "single-row cloud copy, and chunked sync is not "
                + "set up yet. Run migration "
                + "20261217110000_unlimited_sync_chunks.sql in "
                + "Supabase once, then retry — after that there is "
                + "no library-size limit. Your local library and "
                + "your existing cloud copy were left untouched.",
            mb)
    }

    /// Returns false only when the chunk table is missing (caller
    /// falls back to inline); other errors throw.
    private func writeChunks(userID: String, generation: String,
                             chunks: [String],
                             accessToken: String) async throws -> Bool {
        var index = 0
        while index < chunks.count {
            let batch = Array(chunks[index..<min(
                index + SyncConstants.chunkWriteBatch, chunks.count)])
            let rows = batch.enumerated().map { offset, data in
                JSONValue.object([
                    "user_id": .string(userID),
                    "generation": .string(generation),
                    "chunk_index": .number(Double(index + offset)),
                    "data": .string(data),
                ])
            }
            do {
                try await client.insert(
                    table: "user_app_state_chunks", rows: rows,
                    onConflict: "user_id,generation,chunk_index",
                    ignoreDuplicates: true, returning: false,
                    accessToken: accessToken)
            } catch let error as SupabaseError where error.isMissingTable {
                return false
            }
            index += batch.count
            onChunkProgress?(index, chunks.count)
        }
        return true
    }

    private func discardStaged(userID: String, generation: String,
                               accessToken: String) async {
        // Only for generations known never to have committed. The
        // DB delete guard also refuses the live generation.
        try? await client.delete(
            table: "user_app_state_chunks",
            filters: [.eq("user_id", userID),
                      .eq("generation", generation)],
            accessToken: accessToken)
    }

    private func migrationMissing(userID: String,
                                  accessToken: String) async -> Bool {
        do {
            _ = try await client.selectOne(
                table: "user_app_state", columns: "format_version",
                filters: [.eq("user_id", userID)],
                accessToken: accessToken)
            return false
        } catch let error as SupabaseError {
            return error.isMissingFormatColumn
        } catch {
            return false
        }
    }

    // MARK: Manifest row writes

    /// Write with format_version; on a pre-migration DB retry plain
    /// payloads without it. Partly-migrated payload-check rejection
    /// gets the actionable re-run message.
    private func writeManifest(
        prepared: Prepared,
        write: (JSONValue) async throws -> [JSONValue]) async throws
        -> [JSONValue] {
        func row(withFormat: Bool) -> JSONValue {
            var fields: [String: JSONValue] = [
                "payload": prepared.payload]
            if withFormat {
                fields["format_version"] =
                    .number(Double(prepared.formatVersion))
            }
            return .object(fields)
        }
        do {
            return try await write(row(withFormat: true))
        } catch let error as SupabaseError {
            if prepared.formatVersion != 1,
               error.isPayloadCheckRejection {
                throw fail("Chunked sync is only partly set up in "
                    + "Supabase, so this library could not be saved. "
                    + "Re-run migration "
                    + "20261217110000_unlimited_sync_chunks.sql in "
                    + "Supabase once, then retry. Your local library "
                    + "and your existing cloud copy were left "
                    + "untouched.")
            }
            if prepared.formatVersion != 2,
               error.isMissingFormatColumn {
                return try await write(row(withFormat: false))
            }
            throw error
        }
    }

    private func merge(_ base: JSONValue,
                       _ extra: [String: JSONValue]) -> JSONValue {
        var object = base.objectValue ?? [:]
        for (key, value) in extra { object[key] = value }
        return .object(object)
    }

    /// First cloud copy for the account.
    func create(userID: String, snapshot: JSONValue,
                accessToken: String) async throws -> String {
        let updatedAt = CloudTime.string(Date())
        let prepared = try await prepare(userID: userID,
                                         snapshot: snapshot,
                                         accessToken: accessToken)
        // Ambiguous-write rule: never discard the staged generation
        // on a manifest-write error.
        _ = try await writeManifest(prepared: prepared) { row in
            try await client.insert(
                table: "user_app_state",
                rows: [merge(row, ["user_id": .string(userID),
                                   "updated_at": .string(updatedAt)])],
                returning: false, accessToken: accessToken)
        }
        await reclaimQuietly(userID: userID, accessToken: accessToken)
        return updatedAt
    }

    /// Compare-and-swap replace. Nil = lost the race (another
    /// device published first); staged generation discarded.
    func replace(userID: String, snapshot: JSONValue,
                 expectedUpdatedAt: String,
                 requireChunkCleanup: Bool = false,
                 accessToken: String) async throws -> String? {
        let floor = (CloudTime.parse(expectedUpdatedAt)
            ?? Date()).addingTimeInterval(0.001)
        let updatedAt = CloudTime.string(max(Date(), floor))
        let prepared = try await prepare(userID: userID,
                                         snapshot: snapshot,
                                         accessToken: accessToken)
        let rows = try await writeManifest(prepared: prepared) { row in
            try await client.update(
                table: "user_app_state",
                patch: merge(row, ["updated_at": .string(updatedAt)]),
                filters: [.eq("user_id", userID),
                          .eq("updated_at", expectedUpdatedAt)],
                accessToken: accessToken)
        }
        guard let committed = rows.first?["updated_at"]?.stringValue
        else {
            if let generation = prepared.generation {
                await discardStaged(userID: userID,
                                    generation: generation,
                                    accessToken: accessToken)
            }
            return nil
        }
        if requireChunkCleanup {
            try await reclaim(userID: userID, force: true,
                              expectedUpdatedAt: committed,
                              accessToken: accessToken)
        } else {
            await reclaimQuietly(userID: userID,
                                 accessToken: accessToken)
        }
        return committed
    }

    /// Explicit user-confirmed overwrite (conflict resolution /
    /// account-switch replace). Never called implicitly.
    func overwrite(userID: String, snapshot: JSONValue,
                   accessToken: String) async throws -> String {
        let updatedAt = CloudTime.string(Date())
        let prepared = try await prepare(userID: userID,
                                         snapshot: snapshot,
                                         accessToken: accessToken)
        _ = try await writeManifest(prepared: prepared) { row in
            try await client.insert(
                table: "user_app_state",
                rows: [merge(row, ["user_id": .string(userID),
                                   "updated_at": .string(updatedAt)])],
                onConflict: "user_id", returning: false,
                accessToken: accessToken)
        }
        await reclaimQuietly(userID: userID, accessToken: accessToken)
        return updatedAt
    }

    // MARK: Reclaim (locked prune RPC only)

    private func reclaimQuietly(userID: String,
                                accessToken: String) async {
        try? await reclaim(userID: userID, force: false,
                           expectedUpdatedAt: nil,
                           accessToken: accessToken)
    }

    /// Routine reclaim failure is deferred; forced (erase) failure
    /// throws unless Postgres proves the chunk table absent.
    func reclaim(userID: String, force: Bool,
                 expectedUpdatedAt: String?,
                 accessToken: String) async throws {
        var args: [String: JSONValue] = [
            "p_grace_seconds": .number(Double(
                force ? 0 : SyncConstants.reclaimGraceSeconds)),
            "p_expected_user": .string(userID),
        ]
        if let expectedUpdatedAt {
            args["p_expected_updated_at"] = .string(expectedUpdatedAt)
        }
        do {
            _ = try await client.rpc(
                "prune_user_app_state_chunks", args: .object(args),
                accessToken: accessToken)
        } catch let error as SupabaseError {
            if !force { return }
            if error.message.lowercased().contains("superseded") {
                throw fail("Another device published a new cloud "
                    + "copy after the erase write, so the erasure "
                    + "was not confirmed and that newer copy was "
                    + "left untouched. Your local library was left "
                    + "untouched — sync this device, review the "
                    + "cloud copy, then erase again if you still "
                    + "want it gone.")
            }
            // Probe: only 42P01 proves nothing remains to delete.
            do {
                _ = try await client.select(
                    table: "user_app_state_chunks",
                    columns: "generation",
                    filters: [.eq("user_id", userID)], limit: 1,
                    accessToken: accessToken)
            } catch let probe as SupabaseError
                where probe.isTableProvablyAbsent {
                return
            } catch {
                // fall through to the throw below
            }
            throw fail("The cloud copy was emptied, but its old "
                + "backup parts could not be deleted yet. Run (or "
                + "re-run) migration "
                + "20261217110000_unlimited_sync_chunks.sql in "
                + "Supabase once so the API schema cache reloads, "
                + "then erase again to finish — your local library "
                + "was left untouched.")
        }
    }
}
