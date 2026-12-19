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
    /// Device theme override (UI draft 2.17): wins over the account
    /// theme for display; imports and sync never change it.
    enum ThemeOverride: String {
        case account, light, dark
    }
    @Published var themeOverride: ThemeOverride {
        didSet {
            defaults.set(themeOverride.rawValue,
                         forKey: "deviceLocal.themeOverride")
        }
    }

    /// DEBUG screenshot overrides (Phase 8 gallery): forced
    /// high-contrast / colorblind / density / font-scale so the
    /// applied palettes are eyeballable in CI screenshots. Release
    /// builds always nil; account settings rule there.
    let forcedHighContrast: Bool
    let forcedColorblind: Bool
    let forcedDensity: String?
    let forcedFontScale: Double?

    init(defaults: UserDefaults? = nil) {
        // Screenshot launch overrides (Fred's all-screens gallery)
        // are DEBUG-only, non-persisting (didSet does not fire in
        // init), and backed by a volatile defaults suite so a
        // screenshot run can never flip real device settings.
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let screenshotMode = args.contains {
            $0.hasPrefix("-knowly-seed-")
                || $0.hasPrefix("-knowly-show-")
                || $0.hasPrefix("-knowly-force-") }
        #else
        let args: [String] = []
        let screenshotMode = false
        #endif
        let resolved = defaults ?? (screenshotMode
            ? UserDefaults(suiteName:
                "knowly.screenshots.\(UUID().uuidString)") ?? .standard
            : .standard)
        self.defaults = resolved
        potatoMode = args.contains("-knowly-force-potato")
            || resolved.bool(forKey: "deviceLocal.potatoMode")
        inAppReduceMotion = resolved.bool(forKey: "deviceLocal.reduceMotion")
        themeOverride = args.contains("-knowly-force-dark") ? .dark
            : ThemeOverride(
                rawValue: resolved.string(
                    forKey: "deviceLocal.themeOverride") ?? "") ?? .account
        forcedHighContrast = args.contains("-knowly-force-highcontrast")
        forcedColorblind = args.contains("-knowly-force-colorblind")
        forcedDensity = args.contains("-knowly-force-compact")
            ? "compact"
            : args.contains("-knowly-force-spacious") ? "spacious" : nil
        forcedFontScale = args.contains("-knowly-force-fontscale-large")
            ? 1.6 : nil
    }
}
