import CoreData
import Foundation

/// Core Data stack (iOS 16: no SwiftData). Sync is Supabase whole-snapshot,
/// NOT CloudKit — model entities are syncable="NO" deliberately.
/// Notebook page order Option A: sortIndex canonical, createdAt historical.
final class PersistenceController: ObservableObject {
    static let shared = PersistenceController()

    let container: NSPersistentContainer
    /// Non-nil when the store failed to load. Never present an empty
    /// library as if it were the user's; surface this state in UI.
    @Published private(set) var loadError: String?

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Knowly")
        if inMemory {
            container.persistentStoreDescriptions.first?.url =
                URL(fileURLWithPath: "/dev/null")
        }
        var capturedError: String?
        container.loadPersistentStores { _, error in
            if let error = error {
                capturedError = error.localizedDescription
                AppLog().error("Core Data store failed to load")
            }
        }
        loadError = capturedError
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    func newBackgroundContext() -> NSManagedObjectContext {
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        return context
    }
}
