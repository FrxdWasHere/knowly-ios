import Foundation

/// Import preview + staged transactional apply (spec 9.2).
/// Flow: parse/validate (no mutation) -> preview -> user confirms replace
/// -> write pre-import recovery point (full backup-v2 of current library)
/// -> stage the incoming file -> single Core Data transaction replace-all
/// -> verify counts. Any failure before commit leaves the library
/// untouched; failure after commit still has the recovery file.
/// Replace-only: web has no merge, native does not invent one.
final class BackupImportService {
    let store: CoreDataLibraryStore
    let files: FileStorageService
    let appVersion: String

    init(store: CoreDataLibraryStore, files: FileStorageService = FileStorageService(),
         appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0") {
        self.store = store
        self.files = files
        self.appVersion = appVersion
    }

    func preview(data: Data) -> BackupV2.ParseResult {
        BackupV2.parse(data)
    }

    func exportData() async throws -> Data {
        let snapshot = try await store.snapshot()
        return try BackupV2.encode(state: snapshot.state, notes: snapshot.notes,
                                   localContent: snapshot.localContent,
                                   avatar: snapshot.avatar, wallpaper: snapshot.wallpaper,
                                   appVersion: appVersion)
    }

    struct ApplyOutcome {
        var preview: BackupV2.Preview
        var recoveryFile: URL?
    }

    /// Apply a previously previewed bundle. Re-parses so a stale preview
    /// can never apply different bytes than the user confirmed.
    func apply(data: Data) async throws -> ApplyOutcome {
        let parsed: BackupV2.Parsed
        switch BackupV2.parse(data) {
        case .success(let value): parsed = value
        case .failure(let message):
            throw KnowlyError.corruptData(reason: message)
        }
        // Recovery point first: if this write fails, abort before mutation.
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        var recoveryFile: URL?
        do {
            let current = try await exportData()
            recoveryFile = try files.write(current, area: .recovery,
                                           name: "pre-import-\(stamp).knowly-backup.json")
        } catch {
            throw KnowlyError.persistenceFailed(
                reason: "Couldn't save a recovery point, so the import was cancelled. "
                    + "Your library is unchanged.")
        }
        _ = try files.write(data, area: .staging,
                            name: "staged-import-\(stamp).knowly-backup.json")
        try await store.replaceAll(with: parsed)
        // Verify the committed library matches the preview counts.
        let after = try await store.snapshot()
        let counts = BackupV2.counts(state: after.state, notes: after.notes,
                                     localContent: after.localContent)
        guard counts == parsed.preview.counts else {
            throw KnowlyError.persistenceFailed(
                reason: "Import verification failed. Your pre-import recovery point is saved "
                    + "in Settings > Backup and restore.")
        }
        pruneRecoveryPoints(keep: 5)
        return ApplyOutcome(preview: parsed.preview, recoveryFile: recoveryFile)
    }

    func recoveryPoints() -> [URL] {
        // Only real pre-import backups list/prune as recovery points;
        // anything else in the area is not a backup (PR #10).
        files.list(.recovery).filter {
            $0.lastPathComponent.hasSuffix(".knowly-backup.json")
        }
    }

    /// Recovery files contain the full library: bounded retention
    /// (newest 5) so they cannot accumulate personal data forever.
    func pruneRecoveryPoints(keep: Int) {
        for url in recoveryPoints().dropFirst(max(0, keep)) {
            try? files.remove(url)
        }
    }
}
