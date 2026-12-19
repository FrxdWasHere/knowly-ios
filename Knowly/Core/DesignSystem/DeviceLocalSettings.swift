import Combine
import Foundation

/// Device-local settings: persist on this device regardless of account,
/// NEVER synced to the Knowly account and never in Knowly backup-v2
/// exports (Fred rule for Potato Mode). Scope note (PR #2 CodeRabbit
/// follow-up): UserDefaults.standard is included in ordinary iOS
/// device backups (iCloud/Finder) and can be restored from them; the
/// guarantee is account/sync/export exclusion, not iOS-backup exclusion.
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
