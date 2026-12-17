import Foundation

/// Device-local settings: persist on this device regardless of account,
/// NEVER synced, NEVER in backups (Fred rule for Potato Mode).
/// The type name is the boundary: nothing here may enter AppState sync.
final class DeviceLocalSettings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var potatoMode: Bool {
        get { defaults.bool(forKey: "deviceLocal.potatoMode") }
        set { defaults.set(newValue, forKey: "deviceLocal.potatoMode") }
    }

    var inAppReduceMotion: Bool {
        get { defaults.bool(forKey: "deviceLocal.reduceMotion") }
        set { defaults.set(newValue, forKey: "deviceLocal.reduceMotion") }
    }
}
