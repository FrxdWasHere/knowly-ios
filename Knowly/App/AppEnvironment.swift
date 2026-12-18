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

    init(persistence: PersistenceController = .shared, log: AppLog = AppLog()) {
        self.persistence = persistence
        self.log = log
        let files = FileStorageService()
        let store = CoreDataLibraryStore(persistence: persistence,
                                         mediaFiles: files)
        libraryStore = store
        fileStorage = files
        backupService = BackupImportService(store: store, files: files)
        learningStore = LearningStore(store: store)
        courseStore = CourseStore(store: store)
        notebookStore = NotebookStore(store: store, files: files)
        productivityStore = ProductivityStore(store: store)
    }
}
