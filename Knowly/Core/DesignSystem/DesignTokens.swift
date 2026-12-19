import SwiftUI
import UIKit

/// Bound Edition design tokens (Fred-approved visual source, 18 Dec 2026).
/// Values extracted in Phase 0 doc 07 from DESIGN.md + styles.css.
/// Dark surface collapses to the background exactly (no-box rule).
enum DesignTokens {

    struct ColorToken {
        let lightHex: String
        let darkHex: String
        /// Token identity for Phase 8 appearance overrides
        /// (high-contrast / colorblind-safe palettes).
        var name: String = ""

        /// Resolved hex under an appearance policy. Pure and
        /// unit-tested: every override pairing must stay AA.
        func resolvedHex(policy: AppearancePolicy, dark: Bool) -> String {
            policy.overrideHex(tokenName: name, dark: dark)
                ?? (dark ? darkHex : lightHex)
        }

        var color: Color {
            // Resolve the policy inside the trait closure, not as a
            // snapshot: a mounted view whose body is not re-evaluated
            // after a palette change still recolours (PR #10).
            Color(UIColor { traits in
                UIColor(hex: resolvedHex(
                    policy: AppearancePolicy.current,
                    dark: traits.userInterfaceStyle == .dark))
            })
        }

        static let paper      = ColorToken(lightHex: "#FCF9F3", darkHex: "#151310", name: "paper")
        static let ink        = ColorToken(lightHex: "#1B1610", darkHex: "#FCF9F3", name: "ink")
        static let mutedInk   = ColorToken(lightHex: "#6B6157", darkHex: "#A39A8E", name: "mutedInk")
        static let surface    = ColorToken(lightHex: "#FFFFFF", darkHex: "#151310", name: "surface")
        static let surface2   = ColorToken(lightHex: "#F2EDE2", darkHex: "#151310", name: "surface2")
        static let coralInk   = ColorToken(lightHex: "#C1282E", darkHex: "#E5565B", name: "coralInk")
        static let grape      = ColorToken(lightHex: "#8A4ADA", darkHex: "#B38BEA", name: "grape")
        static let hairline   = ColorToken(lightHex: "#DDD9CF", darkHex: "#433F3A", name: "hairline")

        /// Papers/prints render as light paper in both modes (Fred rule).
        /// Sheet content must use the paper* palette only: ordinary dark-mode
        /// tokens on a white sheet fail contrast catastrophically.
        static let paperSheet = ColorToken(lightHex: "#FFFFFF", darkHex: "#FFFFFF", name: "paperSheet")
        static let paperInk   = ColorToken(lightHex: "#1B1610", darkHex: "#1B1610", name: "paperInk")
        static let paperMuted = ColorToken(lightHex: "#5C554B", darkHex: "#5C554B", name: "paperMuted")
        static let paperCoral = ColorToken(lightHex: "#C1282E", darkHex: "#C1282E", name: "paperCoral")
        static let paperGrape = ColorToken(lightHex: "#8A4ADA", darkHex: "#8A4ADA", name: "paperGrape")
        /// Text on a filled coral/grape surface. Dark fills need dark text.
        static let onAccent   = ColorToken(lightHex: "#FFFFFF", darkHex: "#151310", name: "onAccent")
        static let skeleton   = ColorToken(lightHex: "#EDE7DA", darkHex: "#211D18", name: "skeleton")
        /// Control-boundary hairline meeting 3:1 where a hairline is the sole
        /// boundary of an interactive element (WCAG 1.4.11).
        static let hairlineStrong = ColorToken(lightHex: "#8A8175", darkHex: "#8A8175", name: "hairlineStrong")
    }

    /// Hairlines are the Bound Edition separator; no sticking-out boxes.
    /// 1pt nominal; use 1/UIScreen.main.scale for a physical-pixel hairline.
    static let hairlineWidth: CGFloat = 1
    static let cornerRadius: CGFloat = 12
    /// 44pt minimum touch target, independent of text scale (PR #92 rule).
    static let minimumTouchTarget: CGFloat = 44

    /// Bundled Knowly fonts (OFL-1.1, static files in Resources/Fonts,
    /// registered via UIAppFonts). Dynamic Type via relativeTo; system
    /// fallback if a font fails to load. PostScript names verified from
    /// the TTF name tables.
    enum Typography {
        static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
            make("SpaceGrotesk-Bold", size, style, .default, .bold)
        }
        static func title(_ size: CGFloat = 22) -> Font {
            make("SpaceGrotesk-SemiBold", size, .title2, .default, .semibold)
        }
        static func body(_ size: CGFloat = 17, relativeTo style: Font.TextStyle = .body) -> Font {
            make("DMSans-Regular", size, style, .default, .regular)
        }
        static func headline(_ size: CGFloat = 17) -> Font {
            make("DMSans-SemiBold", size, .headline, .default, .semibold)
        }
        static func mono(_ size: CGFloat = 15, relativeTo style: Font.TextStyle = .subheadline) -> Font {
            make("JetBrainsMono-Medium", size, style, .monospaced, .medium)
        }
        private static func make(_ name: String, _ size: CGFloat, _ style: Font.TextStyle,
                                 _ design: Font.Design, _ weight: Font.Weight) -> Font {
            if UIFont(name: name, size: size) != nil {
                return .custom(name, size: size, relativeTo: style)
            }
            return .system(style, design: design).weight(weight)
        }
    }

    /// Motion tokens in milliseconds (Phase 0 doc 07). Entrance is slowest; exits are quicker than entrances.
    enum Motion {
        static let fast: Double = 120
        static let standard: Double = 200
        static let exit: Double = 240
        static let emphasized: Double = 320
        static let entrance: Double = 450
    }
}

extension UIColor {
    convenience init(hex: String) {
        var value: UInt64 = 0
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
