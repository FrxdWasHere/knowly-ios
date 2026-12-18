import Combine
import Foundation

/// Device-local settings: persist on this device regardless of account,
/// NEVER synced, NEVER in backups (Fred rule for Potato Mode).
/// The type name is the boundary: nothing here may enter AppState sync.
final class DeviceLocalSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var potatoMode: Bool {
        didSet { defaults.set(potatoMode, forKey: "deviceLocal.potatoMode") }
    }
    @Published var inAppReduceMotion: Bool {
        didSet { defaults.set(inAppReduceMotion, forKey: "deviceLocal.reduceMotion") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        potatoMode = defaults.bool(forKey: "deviceLocal.potatoMode")
        inAppReduceMotion = defaults.bool(forKey: "deviceLocal.reduceMotion")
    }
}
