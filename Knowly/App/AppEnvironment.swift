import Combine
import Foundation

/// App-wide environment. Deliberately small: no global library object.
/// Feature view models are scoped per feature (spec section 5.4).
@MainActor
final class AppEnvironment: ObservableObject {
    let persistence: PersistenceController
    let log: AppLog
    /// Phase 2 data layer: payload-preserving Core Data repositories and
    /// backup-v2 import/export. Local-first; no account required.
    let libraryStore: CoreDataLibraryStore
    let backupService: BackupImportService
    let fileStorage: FileStorageService
    /// Phase 3 core learning: decks/questions/SRS/quiz over the Phase 2
    /// payload repositories. Local-first; no account required.
    let learningStore: LearningStore
    /// Phase 4 courses/modules/cheat sheets over the same payload
    /// repositories. Local-first; no account required.
    let courseStore: CourseStore
    /// Phase 5 notebooks/media over the same payload repositories;
    /// media bytes are managed files via the Phase 2 file service.
    let notebookStore: NotebookStore
    /// Phase 6 productivity: progress/XP/streaks, history, journal,
    /// timetable, settings over the AppState residual.
    let productivityStore: ProductivityStore
    /// Phase 7 cloud/social: optional Supabase auth, chunked
    /// snapshot sync, friends/chat/rooms/duels/leagues. Local
    /// study never depends on it (spec 10.1).
    let cloudStore: CloudStore

    init(persistence: PersistenceController? = nil,
         log: AppLog = AppLog()) {
        // Screenshot/seed launch arguments are DEBUG-only and use
        // ephemeral storage, so demo data can never enter a real
        // library, backup, or sync snapshot (hire blocker).
        #if DEBUG
        let screenshotMode = ProcessInfo.processInfo.arguments
            .contains { $0.hasPrefix("-knowly-seed-")
                || $0.hasPrefix("-knowly-show-")
                || $0.hasPrefix("-knowly-force-") }
        #else
        let screenshotMode = false
        #endif
        if let persistence {
            self.persistence = persistence
        } else if screenshotMode {
            self.persistence = PersistenceController(inMemory: true)
        } else {
            self.persistence = .shared
        }
        self.log = log
        let files = screenshotMode
            ? FileStorageService(
                root: FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        "KnowlyScreenshots-\(UUID().uuidString)"))
            : FileStorageService()
        let store = CoreDataLibraryStore(persistence: self.persistence,
                                         mediaFiles: files)
        libraryStore = store
        fileStorage = files
        backupService = BackupImportService(store: store, files: files)
        learningStore = LearningStore(store: store)
        courseStore = CourseStore(store: store)
        notebookStore = NotebookStore(store: store, files: files)
        productivityStore = ProductivityStore(store: store)
        cloudStore = CloudStore(libraryStore: store,
                                backupService: backupService)
    }
}
