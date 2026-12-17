import CoreData
import Foundation

/// Core Data stack (iOS 16: no SwiftData). Model v1 covers non-notebook
/// entities only; notebook entities wait for the page-order ruling.
/// Large file bytes live outside Core Data (spec section 7.3).
final class PersistenceController {
    static let shared = PersistenceController()

    let container: NSPersistentContainer

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Knowly")
        if inMemory {
            container.persistentStoreDescriptions.first?.url =
                URL(fileURLWithPath: "/dev/null")
        }
        container.loadPersistentStores { _, error in
            if let error = error {
                // Never silently delete the store. Surface and quarantine is
                // Phase 2 work; for the foundation, fail loudly in debug.
                assertionFailure("Core Data store failed to load: \(error)")
            }
        }
        container.viewContext.automaticallyMergesChangesFromParent = true
    }
}
