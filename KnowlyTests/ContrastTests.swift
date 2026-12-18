import XCTest
@testable import Knowly

/// WCAG contrast pairings for Bound Edition tokens. A token tweak that
/// breaks AA must fail here, not on a user's phone.
final class ContrastTests: XCTestCase {

    private func luminance(hex: String) -> Double {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")))
            .scanHexInt64(&value)
        func channel(_ shift: UInt64) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    private func ratio(_ a: String, _ b: String) -> Double {
        let (hi, lo) = (max(luminance(hex: a), luminance(hex: b)),
                        min(luminance(hex: a), luminance(hex: b)))
        return (hi + 0.05) / (lo + 0.05)
    }

    func testTextPairingsMeetAA() {
        typealias C = DesignTokens.ColorToken
        let pairs: [(String, String, String)] = [
            ("light ink/paper", C.ink.lightHex, C.paper.lightHex),
            ("light muted/paper", C.mutedInk.lightHex, C.paper.lightHex),
            ("light coral/paper", C.coralInk.lightHex, C.paper.lightHex),
            ("light grape/paper", C.grape.lightHex, C.paper.lightHex),
            ("dark ink/paper", C.ink.darkHex, C.paper.darkHex),
            ("dark muted/paper", C.mutedInk.darkHex, C.paper.darkHex),
            ("dark coral/paper", C.coralInk.darkHex, C.paper.darkHex),
            ("dark grape/paper", C.grape.darkHex, C.paper.darkHex),
            ("paperInk/sheet", C.paperInk.darkHex, C.paperSheet.darkHex),
            ("paperMuted/sheet", C.paperMuted.darkHex, C.paperSheet.darkHex),
            ("paperCoral/sheet", C.paperCoral.darkHex, C.paperSheet.darkHex),
            ("onAccent/light coral", C.onAccent.lightHex, C.coralInk.lightHex),
            ("onAccent/dark coral", C.onAccent.darkHex, C.coralInk.darkHex),
            ("onAccent/dark grape", C.onAccent.darkHex, C.grape.darkHex),
        ]
        for (name, fg, bg) in pairs {
            XCTAssertGreaterThanOrEqual(ratio(fg, bg), 4.5, name)
        }
    }

    func testMotionAnimationFactoryUsesSeconds() {
        let on = MotionPolicy(osReduceMotion: false, inAppReduceMotion: false, potatoMode: false)
        XCTAssertNotNil(on.animation(milliseconds: 200))
        let off = MotionPolicy(osReduceMotion: false, inAppReduceMotion: false, potatoMode: true)
        XCTAssertNil(off.animation(milliseconds: 200))
    }
}
