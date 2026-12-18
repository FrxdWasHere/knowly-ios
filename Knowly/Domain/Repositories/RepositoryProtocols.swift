import Foundation

/// Repository protocols (spec section 5). Views never touch Core Data or
/// Supabase directly. Phase 2 implementations: CoreDataLibraryStore +
/// BackupImportService (payload-preserving; see docs/phase2/01).

protocol DeckRepository {
    func allDeckIDs() async throws -> [String]
    func deleteDeck(id: String) async throws
}

protocol CourseRepository {
    func allCourseIDs() async throws -> [String]
}

protocol ModuleRepository {
    func allModuleIDs() async throws -> [String]
}

protocol NotebookRepository {
    func allNotebookIDs() async throws -> [String]
    /// Pages in canonical sortIndex display order (Option A).
    func orderedPages(notebookID: String) async throws -> [OrderedNotebookPage]
}

protocol BackupService {
    /// Validate fully before any mutation; corrupt input never overwrites
    /// the existing library. Replace-only semantics (no merge exists).
    func validateBackup(data: Data) throws
}
