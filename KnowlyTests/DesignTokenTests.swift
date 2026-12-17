import XCTest
@testable import Knowly

final class DesignTokenTests: XCTestCase {
    func testBoundEditionPalette() {
        XCTAssertEqual(DesignTokens.ColorToken.paper.lightHex, "#FCF9F3")
        XCTAssertEqual(DesignTokens.ColorToken.paper.darkHex, "#151310")
        XCTAssertEqual(DesignTokens.ColorToken.ink.lightHex, "#1B1610")
        XCTAssertEqual(DesignTokens.ColorToken.coralInk.lightHex, "#C1282E")
    }

    func testDarkSurfaceMatchesBackground() {
        // No-box rule: dark surface must equal dark background exactly.
        XCTAssertEqual(DesignTokens.ColorToken.surface.darkHex,
                       DesignTokens.ColorToken.paper.darkHex)
        XCTAssertEqual(DesignTokens.ColorToken.surface2.darkHex,
                       DesignTokens.ColorToken.paper.darkHex)
    }

    func testPaperSheetIsLightInBothModes() {
        XCTAssertEqual(DesignTokens.ColorToken.paperSheet.lightHex,
                       DesignTokens.ColorToken.paperSheet.darkHex)
    }

    func testTouchFloorAndMotionOrdering() {
        XCTAssertEqual(DesignTokens.minimumTouchTarget, 44)
        XCTAssertLessThan(DesignTokens.Motion.fast, DesignTokens.Motion.standard)
        XCTAssertLessThan(DesignTokens.Motion.exit, DesignTokens.Motion.entrance)
    }
}
