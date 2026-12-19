import Compression
import CryptoKit
import Foundation

// Chunked snapshot sync codec (spec section 10.2/10.3; web
// src/lib/cloud-app-state.ts is the contract). Constants and guards
// mirror the web writer/reader and the database format guard:
// - plain JSON <= 10 MiB travels as format 1 (legacy-readable);
// - larger snapshots gzip, split into 512 KiB raw chunks, base64,
//   under a fresh generation, manifest array-wrapped
//   ["__knowly_sync", manifest] as format 2;
// - inline compressed envelope is format 3 (schema-cache fallback);
// - raw ceiling 256 MiB on writer AND reader (zip-bomb guard);
// - sha256 over the raw JSON bytes; exact sizes verified on read;
// - unknown sync envelopes are refused, never applied as a library.

enum SyncConstants {
    static let maxPlainBytes = 10 * 1024 * 1024
    static let chunkRawBytes = 512 * 1024
    static let maxRawBytes = 256 * 1024 * 1024
    static let chunkWriteBatch = 4
    static let chunkReadPage = 200
    static let reclaimGraceSeconds = 900
    static let marker = "__knowly_sync"
}

struct SyncManifest: Equatable {
    var storage: String  // "chunks" | "inline"
    var generation: String?
    var chunkCount: Int
    var data: [String]?  // inline only
    var compressedBytes: Int
    var rawBytes: Int
    var sha256: String

    var jsonValue: JSONValue {
        var fields: [String: JSONValue] = [
            SyncConstants.marker: .number(2),
            "storage": .string(storage),
            "chunkCount": .number(Double(chunkCount)),
            "compressedBytes": .number(Double(compressedBytes)),
            "rawBytes": .number(Double(rawBytes)),
            "sha256": .string(sha256),
        ]
        if let generation { fields["generation"] = .string(generation) }
        if let data { fields["data"] = .array(data.map(JSONValue.string)) }
        return .object(fields)
    }

    /// Array-wrapped form: a legacy client rejects arrays, so it can
    /// never mistake a manifest for an empty library and upload over
    /// the real cloud copy.
    var wrapped: JSONValue {
        .array([.string(SyncConstants.marker), jsonValue])
    }

    init(storage: String, generation: String?, chunkCount: Int,
         data: [String]?, compressedBytes: Int, rawBytes: Int,
         sha256: String) {
        self.storage = storage
        self.generation = generation
        self.chunkCount = chunkCount
        self.data = data
        self.compressedBytes = compressedBytes
        self.rawBytes = rawBytes
        self.sha256 = sha256
    }

    /// Parse a wrapped or bare-object manifest (bare is read for the
    /// first unlimited-sync build, never written). Nil = not a
    /// manifest; callers check `isUnknownEnvelope` before treating a
    /// payload as a plain snapshot.
    init?(payload: JSONValue) {
        let candidate: JSONValue?
        if let array = payload.arrayValue, array.count == 2,
           array[0].stringValue == SyncConstants.marker {
            candidate = array[1]
        } else if payload[SyncConstants.marker] != nil {
            candidate = payload
        } else {
            candidate = nil
        }
        guard let manifest = candidate,
              manifest[SyncConstants.marker]?.numberValue == 2,
              let storage = manifest["storage"]?.stringValue,
              storage == "chunks" || storage == "inline",
              let compressed = manifest["compressedBytes"]?.numberValue,
              let raw = manifest["rawBytes"]?.numberValue,
              let sha = manifest["sha256"]?.stringValue else {
            return nil
        }
        self.storage = storage
        self.generation = manifest["generation"]?.stringValue
        self.chunkCount = Int(manifest["chunkCount"]?.numberValue ?? 0)
        self.data = manifest["data"]?.arrayValue?.compactMap(\.stringValue)
        self.compressedBytes = Int(compressed)
        self.rawBytes = Int(raw)
        self.sha256 = sha
    }

    /// A sync envelope from a newer Knowly: refuse, never apply.
    static func isUnknownEnvelope(_ payload: JSONValue) -> Bool {
        if SyncManifest(payload: payload) != nil { return false }
        if let array = payload.arrayValue {
            return array.first?.stringValue == SyncConstants.marker
        }
        return payload[SyncConstants.marker] != nil
    }

    /// Manifest sanity, mirroring the web reader + DB format guard.
    var validationProblem: String? {
        guard rawBytes >= 1, rawBytes <= SyncConstants.maxRawBytes else {
            return "implausible raw size"
        }
        guard compressedBytes >= 1 else { return "empty compressed data" }
        guard sha256.count == 64,
              sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase })
        else { return "bad checksum format" }
        guard chunkCount >= 1,
              compressedBytes <= chunkCount * SyncConstants.chunkRawBytes,
              compressedBytes > (chunkCount - 1)
                * SyncConstants.chunkRawBytes
        else { return "chunk count inconsistent with size" }
        if storage == "chunks" {
            guard let generation, UUID(uuidString: generation) != nil
            else { return "missing generation" }
        }
        if storage == "inline" {
            guard data?.count == chunkCount else {
                return "inline data incomplete"
            }
        }
        return nil
    }
}

enum SyncCodecError: Error, Equatable {
    case rawTooLarge(bytes: Int)
    case invalidManifest(String)
    case incompleteChunks(have: Int, want: Int)
    case sizeMismatch
    case integrityFailed
    case notAnObject
    case gzipFailed

    var message: String {
        switch self {
        case .rawTooLarge:
            return "Your library is too large to sync (over the "
                + "256 MB limit). Remove large notebook images or "
                + "delete old restore points, then try again. Your "
                + "existing cloud copy was left untouched."
        case .invalidManifest:
            return "The cloud backup has an invalid sync manifest. "
                + "Your local library was left untouched."
        case .incompleteChunks(let have, let want):
            return "The cloud backup is incomplete (\(have) of "
                + "\(want) parts). Your local library was left "
                + "untouched."
        case .sizeMismatch:
            return "The cloud backup is damaged (size mismatch). "
                + "Your local library was left untouched."
        case .integrityFailed:
            return "The cloud backup failed its integrity check. "
                + "Your local library was left untouched."
        case .notAnObject:
            return "The cloud backup has an invalid format. Your "
                + "local library was left untouched."
        case .gzipFailed:
            return "The cloud backup could not be decompressed. "
                + "Your local library was left untouched."
        }
    }
}

/// gzip via the Compression framework: raw DEFLATE (COMPRESSION_ZLIB
/// is the raw stream) wrapped in the gzip header/trailer the web
/// CompressionStream produces and expects.
enum Gzip {
    static func compress(_ data: Data) throws -> Data {
        let deflated = try deflate(data, compress: true,
                                   outputCap: data.count + 1024)
        var out = Data([0x1f, 0x8b, 0x08, 0x00,
                        0, 0, 0, 0,  // mtime
                        0x00, 0xff]) // xfl, OS unknown
        out.append(deflated)
        var crc = crc32(data).littleEndian
        var size = UInt32(truncatingIfNeeded: data.count).littleEndian
        withUnsafeBytes(of: &crc) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &size) { out.append(contentsOf: $0) }
        return out
    }

    /// Decompress with a hard output cap: abort past the declared
    /// size or the 256 MiB ceiling, whichever is smaller.
    static func decompress(_ data: Data,
                           expectedRawBytes: Int) throws -> Data {
        guard expectedRawBytes <= SyncConstants.maxRawBytes else {
            throw SyncCodecError.invalidManifest("implausible size")
        }
        guard data.count >= 18, data[0] == 0x1f, data[1] == 0x8b,
              data[2] == 0x08 else {
            throw SyncCodecError.gzipFailed
        }
        let flags = data[3]
        var offset = 10
        if flags & 0x04 != 0 {  // FEXTRA
            guard offset + 2 <= data.count else {
                throw SyncCodecError.gzipFailed
            }
            let extra = Int(data[offset]) | Int(data[offset + 1]) << 8
            offset += 2 + extra
        }
        if flags & 0x08 != 0 {  // FNAME
            while offset < data.count, data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 {  // FCOMMENT
            while offset < data.count, data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 }  // FHCRC
        guard offset < data.count - 8 else {
            throw SyncCodecError.gzipFailed
        }
        let trailer = data.suffix(8)
        let expectedCRC = trailer.prefix(4).withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))
        }
        let expectedSize = trailer.suffix(4).withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))
        }
        let body = data[offset..<(data.count - 8)]
        let inflated = try deflate(Data(body), compress: false,
                                   outputCap: expectedRawBytes)
        guard inflated.count == expectedRawBytes,
              UInt32(truncatingIfNeeded: inflated.count) == expectedSize,
              crc32(inflated) == expectedCRC else {
            throw SyncCodecError.integrityFailed
        }
        return inflated
    }

    private static func deflate(_ data: Data, compress: Bool,
                                outputCap: Int) throws -> Data {
        guard !data.isEmpty else { throw SyncCodecError.gzipFailed }
        let stream = UnsafeMutablePointer<compression_stream>.allocate(
            capacity: 1)
        defer { stream.deallocate() }
        let operation = compress ? COMPRESSION_STREAM_ENCODE
                                 : COMPRESSION_STREAM_DECODE
        guard compression_stream_init(stream, operation,
                                      COMPRESSION_ZLIB)
                == COMPRESSION_STATUS_OK else {
            throw SyncCodecError.gzipFailed
        }
        defer { compression_stream_destroy(stream) }
        var output = Data()
        let bufferSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(
            capacity: bufferSize)
        defer { buffer.deallocate() }
        return try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer)
            -> Data in
            stream.pointee.src_ptr = raw.bindMemory(to: UInt8.self)
                .baseAddress!
            stream.pointee.src_size = data.count
            var status = COMPRESSION_STATUS_OK
            repeat {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = bufferSize
                let flags = compress
                    ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                status = compression_stream_process(stream, flags)
                let produced = bufferSize - stream.pointee.dst_size
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                if output.count > outputCap {
                    throw SyncCodecError.integrityFailed
                }
                if status == COMPRESSION_STATUS_ERROR {
                    throw SyncCodecError.gzipFailed
                }
            } while status != COMPRESSION_STATUS_END
                && (stream.pointee.src_size > 0 || producedFull(
                    stream, bufferSize))
            return output
        }
    }

    private static func producedFull(
        _ stream: UnsafeMutablePointer<compression_stream>,
        _ bufferSize: Int) -> Bool {
        stream.pointee.dst_size == 0
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 {
            crc = crc & 1 != 0 ? 0xEDB88320 ^ (crc >> 1) : crc >> 1
        }
        return crc
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)]
                ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

enum SyncCodec {
    struct Encoded {
        var manifest: SyncManifest
        var chunks: [String]  // base64, in order
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map {
            String(format: "%02x", $0)
        }.joined()
    }

    /// Compress + chunk a snapshot. Pure; no network.
    static func encode(snapshot: JSONValue) throws -> Encoded {
        let raw = try snapshot.serializedData()
        guard raw.count <= SyncConstants.maxRawBytes else {
            throw SyncCodecError.rawTooLarge(bytes: raw.count)
        }
        let compressed = try Gzip.compress(raw)
        var chunks: [String] = []
        var offset = 0
        while offset < compressed.count {
            let end = min(offset + SyncConstants.chunkRawBytes,
                          compressed.count)
            chunks.append(compressed[offset..<end]
                .base64EncodedString())
            offset = end
        }
        if chunks.isEmpty { chunks.append("") }
        return Encoded(
            manifest: SyncManifest(
                storage: "chunks", generation: nil,
                chunkCount: chunks.count, data: nil,
                compressedBytes: compressed.count,
                rawBytes: raw.count, sha256: sha256Hex(raw)),
            chunks: chunks)
    }

    /// Reassemble, decompress and integrity-check. Any failure
    /// leaves the local library untouched (caller applies nothing).
    static func decode(manifest: SyncManifest,
                       chunks: [String]) throws -> JSONValue {
        if let problem = manifest.validationProblem {
            throw SyncCodecError.invalidManifest(problem)
        }
        guard chunks.count == manifest.chunkCount else {
            throw SyncCodecError.incompleteChunks(
                have: chunks.count, want: manifest.chunkCount)
        }
        var compressed = Data()
        for chunk in chunks {
            guard let part = Data(base64Encoded: chunk) else {
                throw SyncCodecError.sizeMismatch
            }
            compressed.append(part)
        }
        guard compressed.count == manifest.compressedBytes else {
            throw SyncCodecError.sizeMismatch
        }
        let raw = try Gzip.decompress(
            compressed, expectedRawBytes: manifest.rawBytes)
        guard raw.count == manifest.rawBytes,
              sha256Hex(raw) == manifest.sha256 else {
            throw SyncCodecError.integrityFailed
        }
        let parsed = try JSONValue.parse(raw)
        guard parsed.objectValue != nil else {
            throw SyncCodecError.notAnObject
        }
        return parsed
    }
}

// MARK: - Snapshot composition (device-local boundary)

/// Cloud snapshot = AppState + notes + restorePoints +
/// modulePrintPages (web CloudSnapshot). Potato Mode and the device
/// theme override NEVER travel: Potato is stripped from settings and
/// every restore point; the theme override lives only in
/// DeviceLocalSettings and is not part of AppState at all.
enum CloudSnapshot {
    static func compose(state: JSONValue, notes: JSONValue,
                        localContent: JSONValue) -> JSONValue {
        var snapshot = stripDeviceLocal(state)
        snapshot.set("notes", notes)
        let points = (localContent["restorePoints"]?.arrayValue ?? [])
            .map(BackupV2.stripRestorePointPotato)
        snapshot.set("restorePoints", .array(points))
        snapshot.set("modulePrintPages",
                     localContent["modulePrintPages"] ?? .object([:]))
        return snapshot
    }

    static func stripDeviceLocal(_ state: JSONValue) -> JSONValue {
        var state = state
        if var settings = state["settings"] {
            settings.set("potatoMode", nil)
            state.set("settings", settings)
        }
        return state
    }

    /// Split a downloaded snapshot back into backup-v2 parts so the
    /// strict Phase 2 validation + recovery-point apply path is
    /// reused verbatim. Missing pieces default empty (web
    /// Partial<AppState>); damaged internals are rejected there.
    static func parts(from snapshot: JSONValue)
        -> (state: JSONValue, notes: JSONValue,
            localContent: JSONValue) {
        var state = snapshot
        let notes = snapshot["notes"] ?? .object([
            "notebooks": .array([]), "pages": .array([])])
        let local = JSONValue.object([
            "restorePoints": snapshot["restorePoints"] ?? .array([]),
            "modulePrintPages": snapshot["modulePrintPages"]
                ?? .object([:]),
        ])
        state.set("notes", nil)
        state.set("restorePoints", nil)
        state.set("modulePrintPages", nil)
        for key in ["decks", "courses", "modules", "cheatSheets"]
        where state[key]?.arrayValue == nil {
            state.set(key, .array([]))
        }
        return (stripDeviceLocal(state), notes, local)
    }

    /// Effectively-empty guard (web isEffectivelyEmptyLibrary):
    /// settings/progress alone never count as content.
    static func isEffectivelyEmpty(_ snapshot: JSONValue) -> Bool {
        countItems(snapshot) == 0
    }

    static func countItems(_ snapshot: JSONValue) -> Int {
        var total = 0
        for key in ["decks", "courses", "modules", "cheatSheets",
                    "history", "results", "templates", "journal",
                    "timetable", "labels", "papers",
                    "readingHighlights", "savedQuizSessions",
                    "restorePoints"] {
            total += snapshot[key]?.arrayValue?.count ?? 0
        }
        total += snapshot["notes"]?["notebooks"]?.arrayValue?.count ?? 0
        total += snapshot["notes"]?["pages"]?.arrayValue?.count ?? 0
        if let pages = snapshot["modulePrintPages"]?.objectValue {
            total += pages.values.reduce(0) {
                $0 + ($1.arrayValue?.count ?? 0)
            }
        }
        return total
    }
}

// MARK: - Initial-load decision (web cloud-account-switch.ts port)

enum InitialCloudLoadPlan: Equatable {
    case createFromLocal
    case createFromDefault
    case restoreLocalSnapshot
    case alreadyInSync
    case uploadLocal
    case downloadCloud
    case deferEmptyLocal
}

enum AccountSwitch {
    /// Exact port of decideInitialCloudLoad, including the
    /// unparseable-lastSeen and empty-local guards.
    static func decide(userID: String, activeUserID: String?,
                       cloudUpdatedAt: String?, lastSeen: String?,
                       localMatchesCloud: Bool,
                       hasLocalSnapshot: Bool,
                       localIsEmpty: Bool) -> InitialCloudLoadPlan {
        guard let cloudUpdatedAt else {
            if let activeUserID, activeUserID != userID {
                return hasLocalSnapshot ? .restoreLocalSnapshot
                                        : .createFromDefault
            }
            if localIsEmpty {
                return hasLocalSnapshot ? .restoreLocalSnapshot
                                        : .deferEmptyLocal
            }
            return .createFromLocal
        }
        let lastSeenDate = CloudTime.parse(lastSeen)
        let cloudDate = CloudTime.parse(cloudUpdatedAt)
        let cloudChangedElsewhere = lastSeen == nil
            || lastSeenDate == nil || cloudDate == nil
            || cloudDate! > lastSeenDate!
        if localIsEmpty { return .downloadCloud }
        if activeUserID == userID, !cloudChangedElsewhere {
            return localMatchesCloud ? .alreadyInSync : .uploadLocal
        }
        return .downloadCloud
    }
}
