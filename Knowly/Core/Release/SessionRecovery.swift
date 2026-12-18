import Foundation

/// Phase 8 crash/recovery (spec 14.3, Phase 8 deliverables).
///
/// Abnormal-exit detection: a marker file is written when the app
/// becomes active and removed when it backgrounds cleanly. iOS may
/// kill a backgrounded app at any time — that is normal and must not
/// be reported as a crash — so the marker only survives a foreground
/// crash, force-quit, or power loss. On next launch a surviving
/// marker surfaces a recovery notice (library intact? restore from
/// backup?) instead of silently presenting whatever state loaded.
///
/// Interrupted writes: managed files are written temp-then-rename
/// (FileStorageService), so a crash mid-write leaves at worst an
/// orphan `.<name>.tmp-<uuid>` file. `sweepOrphanedTempFiles` removes
/// those on launch; the destination file is always either the old or
/// the new complete contents, never torn.
///
/// Corrupt-store quarantine already exists in PersistenceController
/// (Phase 2): the store is moved aside intact, never deleted. This
/// type only reports it; it never deletes quarantined data.
struct SessionRecovery {
    let files: FileStorageService
    private let markerName = "session-active.marker"

    init(files: FileStorageService = FileStorageService()) {
        self.files = files
    }

    enum PreviousExit: Equatable {
        case cleanOrFirstLaunch
        case abnormal
    }

    /// Call once at launch, before `markActive`. A leftover marker
    /// means the previous session never backgrounded cleanly.
    func previousExit() -> PreviousExit {
        let url = (try? files.directory(.recovery))?
            .appendingPathComponent(markerName)
        guard let url, FileManager.default.fileExists(atPath: url.path)
        else { return .cleanOrFirstLaunch }
        return .abnormal
    }

    func markActive() {
        let stamp = ISO8601DateFormatter().string(from: Date())
        _ = try? files.write(Data(stamp.utf8), area: .recovery,
                             name: markerName)
    }

    /// Clean backgrounding: the next launch is not a crash report.
    func markCleanBackground() {
        guard let url = (try? files.directory(.recovery))?
            .appendingPathComponent(markerName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Remove orphaned temp files from interrupted atomic writes in
    /// every managed area. Only files matching the temp naming scheme
    /// are touched; user/library files are never swept. Returns the
    /// number removed.
    @discardableResult
    func sweepOrphanedTempFiles() -> Int {
        var removed = 0
        for area in FileStorageService.Area.allCases {
            guard let dir = try? files.directory(area),
                  let names = try? FileManager.default
                    .contentsOfDirectory(atPath: dir.path) else { continue }
            for name in names where Self.isOrphanedTempName(name) {
                let url = dir.appendingPathComponent(name)
                if (try? FileManager.default.removeItem(at: url)) != nil {
                    removed += 1
                }
            }
        }
        return removed
    }

    static func isOrphanedTempName(_ name: String) -> Bool {
        name.hasPrefix(".") && name.contains(".tmp-")
    }

    /// Quarantined store directories awaiting user recovery, newest
    /// first. Reporting only — deletion is a user decision in
    /// Settings > Backup and restore, never automatic.
    func quarantinedStores() -> [URL] {
        files.list(.quarantine)
    }
}
