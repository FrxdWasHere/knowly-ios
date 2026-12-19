import SwiftUI

/// Phase 8 visual application of the Phase 6 appearance settings.
/// Density, font scale, high-contrast and colorblind-safe palette were
/// stored in Phase 6 but not applied across screens (docs/phase6);
/// this policy is the single resolution point. Pure value type so the
/// mapping is unit-tested without a view hierarchy.
///
/// Colour application: `DesignTokens.ColorToken.color` resolves through
/// `AppearancePolicy.current`, set by the root view whenever account
/// settings or the OS contrast setting change. That keeps the hundreds
/// of existing `K.<token>.color` call sites correct without threading a
/// policy through every view. Layout application (density spacing, row
/// height, focus ring) goes through the SwiftUI environment instead.
struct AppearancePolicy: Equatable {
    enum Density: String, Equatable {
        case compact, cozy, spacious
        init(accountValue: String) {
            self = Density(rawValue: accountValue) ?? .cozy
        }
        /// Vertical rhythm multiplier. Compact never shrinks touch
        /// targets below the 44pt floor (see `rowMinHeight`).
        var spacingScale: CGFloat {
            switch self {
            case .compact: return 0.75
            case .cozy: return 1
            case .spacious: return 1.3
            }
        }
        var rowMinHeight: CGFloat {
            switch self {
            case .compact: return 48
            case .cozy: return 56
            case .spacious: return 68
            }
        }
    }

    var density: Density
    /// Account font scale, clamped to the Settings stepper range.
    var fontScale: Double
    /// Effective high contrast: account toggle OR iOS Increase Contrast.
    var highContrast: Bool
    var colorblindSafe: Bool
    var focusIndicators: Bool

    static let standard = AppearancePolicy(
        density: .cozy, fontScale: 1, highContrast: false,
        colorblindSafe: false, focusIndicators: true)

    /// UI state read by colour tokens on the main thread. Set only by
    /// the root view; never persisted here (account settings are the
    /// source of truth).
    static var current: AppearancePolicy = .standard

    init(density: Density, fontScale: Double, highContrast: Bool,
         colorblindSafe: Bool, focusIndicators: Bool) {
        self.density = density
        self.fontScale = min(1.6, max(0.8, fontScale))
        self.highContrast = highContrast
        self.colorblindSafe = colorblindSafe
        self.focusIndicators = focusIndicators
    }

    var spacingScale: CGFloat { density.spacingScale }
    var rowMinHeight: CGFloat { max(DesignTokens.minimumTouchTarget,
                                    density.rowMinHeight) }
    /// Focus ring width for primary/secondary buttons; 0 hides the
    /// extra ring (the button border itself always remains).
    var focusRingWidth: CGFloat { focusIndicators ? 3 : 0 }

    /// Dynamic Type steps to shift from the user's iOS text size.
    /// Font scale is relative to the OS size, never a replacement for
    /// it: a user at an accessibility size stays at least there when
    /// the account scale is 100%.
    var dynamicTypeStepShift: Int {
        Int(((fontScale - 1) * 5).rounded())
    }

    func shiftedDynamicTypeSize(from base: DynamicTypeSize) -> DynamicTypeSize {
        let all: [DynamicTypeSize] = [
            .xSmall, .small, .medium, .large, .xLarge, .xxLarge,
            .xxxLarge, .accessibility1, .accessibility2,
            .accessibility3, .accessibility4, .accessibility5,
        ]
        guard let index = all.firstIndex(of: base) else { return base }
        let shifted = min(all.count - 1,
                          max(0, index + dynamicTypeStepShift))
        return all[shifted]
    }

    /// Palette overrides by token name. Colorblind-safe swaps the
    /// red/purple accent pair for a blue/amber pair distinguishable
    /// under deuteranopia/protanopia; high contrast strengthens muted
    /// text, hairlines and accents. Every pairing is asserted >= 4.5:1
    /// (WCAG AA text) in Phase8GoldenTests, on paper and on-accent.
    /// Paper/print tokens are never overridden: papers render as light
    /// paper in both modes (Fred rule), and print contrast is already AA.
    func overrideHex(tokenName: String, dark: Bool) -> String? {
        switch (tokenName, colorblindSafe, highContrast) {
        case ("coralInk", true, true): return dark ? "#A8C8FF" : "#1E3A8A"
        case ("coralInk", true, false): return dark ? "#7FB0FF" : "#1D4ED8"
        case ("coralInk", false, true): return dark ? "#FF8A8E" : "#9E1B22"
        case ("grape", true, true): return dark ? "#FFD08A" : "#92400E"
        case ("grape", true, false): return dark ? "#F2B25C" : "#B45309"
        case ("grape", false, true): return dark ? "#CDA8FF" : "#6D28B8"
        case ("mutedInk", _, true): return dark ? "#D8D0C2" : "#3D362E"
        case ("hairline", _, true): return "#8A8175"
        default: return nil
        }
    }
}

private struct AppearancePolicyKey: EnvironmentKey {
    static let defaultValue: AppearancePolicy = .standard
}

extension EnvironmentValues {
    var appearancePolicy: AppearancePolicy {
        get { self[AppearancePolicyKey.self] }
        set { self[AppearancePolicyKey.self] = newValue }
    }
}
