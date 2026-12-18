import CoreData
import Foundation

/// Core Data stack (iOS 16: no SwiftData). Sync is Supabase whole-snapshot,
/// NOT CloudKit — model entities are syncable="NO" deliberately.
/// Notebook page order Option A: sortIndex canonical, createdAt historical.
///
/// Phase 2: model v2 (payload columns + library/restore entities),
/// lightweight migration from v1, and corruption quarantine — a store
/// that fails to load is moved aside intact (never deleted, never
/// silently overwritten, mirroring web's quarantine key) and a fresh
/// store is created so the app can offer backup restore. The quarantined
/// files stay recoverable; `loadError` must be surfaced in UI.
final class PersistenceController: ObservableObject {
    static let shared = PersistenceController()

    let container: NSPersistentContainer
    /// Non-nil when the store failed to load. Never present an empty
    /// library as if it were the user's; surface this state in UI.
    @Published private(set) var loadError: String?
    /// Where a corrupt store was quarantined, if that happened.
    @Published private(set) var quarantinedStoreURL: URL?

    init(inMemory: Bool = false, storeURL: URL? = nil) {
        container = NSPersistentContainer(name: "Knowly")
        if let description = container.persistentStoreDescriptions.first {
            if inMemory {
                description.url = URL(fileURLWithPath: "/dev/null")
            } else if let storeURL {
                description.url = storeURL
            }
            // Lightweight migration only; meaning-changing schema changes
            // get explicit stages (spec 7.3). Never delete the previous
            // database before migration + integrity checks succeed.
            description.shouldMigrateStoreAutomatically = true
            description.shouldInferMappingModelAutomatically = true
        }
        var capturedError: String?
        var quarantineURL: URL?
        container.loadPersistentStores { description, error in
            guard let error else { return }
            capturedError = error.localizedDescription
            AppLog().error("Core Data store failed to load; quarantining")
            if !inMemory, let url = description.url {
                quarantineURL = Self.quarantineStore(at: url)
            }
        }
        if capturedError != nil, quarantineURL != nil {
            // Retry once on a fresh store at the original location. The
            // quarantined copy is the recovery path, not this empty store.
            var retryError: String?
            container.loadPersistentStores { _, error in
                retryError = error?.localizedDescription
            }
            if retryError == nil {
                capturedError = "Your library database couldn't be opened and was "
                    + "quarantined intact. Restore from a backup to continue."
            }
        }
        loadError = capturedError
        quarantinedStoreURL = quarantineURL
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    /// Move store + WAL/SHM sidecars into KnowlyFiles/quarantine/<stamp>/.
    /// Returns the quarantine directory, or nil if the move failed (in
    /// which case the original files are left exactly where they were).
    static func quarantineStore(at storeURL: URL,
                                files: FileStorageService = FileStorageService()) -> URL? {
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        guard let base = try? files.directory(.quarantine) else { return nil }
        let destination = base.appendingPathComponent("store-\(stamp)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: destination,
                                                    withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] {
                let source = URL(fileURLWithPath: storeURL.path + suffix)
                guard FileManager.default.fileExists(atPath: source.path) else { continue }
                try FileManager.default.moveItem(
                    at: source,
                    to: destination.appendingPathComponent(source.lastPathComponent))
            }
            return destination
        } catch {
            AppLog().error("Store quarantine failed; original left in place")
            return nil
        }
    }

    func newBackgroundContext() -> NSManagedObjectContext {
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        return context
    }
}
