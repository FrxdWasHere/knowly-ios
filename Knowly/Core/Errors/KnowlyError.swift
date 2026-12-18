import Foundation

/// Domain errors. Import/sync errors must never imply data was mutated when
/// it was not (backup-v2 contract: validate before mutating).
enum KnowlyError: Error, Equatable {
    case validationFailed(reason: String)
    case unsupportedBackupVersion(found: Int)
    case corruptData(reason: String)
    case persistenceFailed(reason: String)
    case syncUnavailable(reason: String)
    case notImplemented(feature: String)
}
