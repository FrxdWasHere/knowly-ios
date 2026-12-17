import SwiftUI
import UIKit

/// Bound Edition design tokens (Fred-approved visual source, 18 Dec 2026).
/// Values extracted in Phase 0 doc 07 from DESIGN.md + styles.css.
/// Dark surface collapses to the background exactly (no-box rule).
enum DesignTokens {

    struct ColorToken {
        let lightHex: String
        let darkHex: String

        var color: Color {
            Color(UIColor { traits in
                UIColor(hex: traits.userInterfaceStyle == .dark ? darkHex : lightHex)
            })
        }

        static let paper      = ColorToken(lightHex: "#FCF9F3", darkHex: "#151310")
        static let ink        = ColorToken(lightHex: "#1B1610", darkHex: "#E7E4DE")
        static let mutedInk   = ColorToken(lightHex: "#5C554B", darkHex: "#A79E92")
        static let surface    = ColorToken(lightHex: "#FFFFFF", darkHex: "#151310")
        static let surface2   = ColorToken(lightHex: "#F2EDE2", darkHex: "#151310")
        static let coralInk   = ColorToken(lightHex: "#C1282E", darkHex: "#D8796F")
        static let grape      = ColorToken(lightHex: "#8A4ADA", darkHex: "#9E80D1")
        static let hairline   = ColorToken(lightHex: "#DDD9CF", darkHex: "#433F3A")

        /// Papers/prints render as light paper in both modes (Fred rule).
        static let paperSheet = ColorToken(lightHex: "#FFFFFF", darkHex: "#FFFFFF")
        static let paperInk   = ColorToken(lightHex: "#1B1610", darkHex: "#1B1610")
    }

    /// 1px hairlines are the Bound Edition separator; no sticking-out boxes.
    static let hairlineWidth: CGFloat = 1
    static let cornerRadius: CGFloat = 12
    /// 44pt minimum touch target, independent of text scale (PR #92 rule).
    static let minimumTouchTarget: CGFloat = 44

    enum Typography {
        // Bundled-font audit pending (Phase 0 doc 08: OFL-1.1). Until fonts are
        // bundled, use system fonts with Dynamic Type text styles; never fixed
        // point sizes that ignore accessibility scaling.
        static let displayFamily = "Space Grotesk"   // pending bundling
        static let bodyFamily = "DM Sans"            // pending bundling
        static let monoFamily = "JetBrains Mono"     // pending bundling
    }

    /// Motion tokens in milliseconds (Phase 0 doc 07). Exits faster than entrances.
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
