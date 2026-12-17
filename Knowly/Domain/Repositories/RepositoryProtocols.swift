import Foundation

/// Repository protocols (spec section 5). Views never touch Core Data or
/// Supabase directly; implementations land in Phase 2/3.
/// Notebook repository is intentionally absent: notebook page ordering is
/// not approved yet (docs/phase1/03-notebook-order-placeholder.md).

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

protocol BackupService {
    /// Validate fully before any mutation; corrupt input never overwrites
    /// the existing library. Replace-only semantics (no merge exists).
    func validateBackup(data: Data) throws
}
