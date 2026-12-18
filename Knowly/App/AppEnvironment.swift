import Combine
import Foundation

/// App-wide environment. Deliberately small: no global library object.
/// Feature view models are scoped per feature (spec section 5.4).
final class AppEnvironment: ObservableObject {
    let persistence: PersistenceController
    let log: AppLog

    init(persistence: PersistenceController = .shared, log: AppLog = AppLog()) {
        self.persistence = persistence
        self.log = log
    }
}
