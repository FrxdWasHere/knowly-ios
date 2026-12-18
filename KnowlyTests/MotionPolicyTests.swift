import XCTest
@testable import Knowly

final class MotionPolicyTests: XCTestCase {
    func testPotatoAloneKeepsSpinnerStopsDecorative() {
        let p = MotionPolicy(osReduceMotion: false, inAppReduceMotion: false, potatoMode: true)
        XCTAssertFalse(p.allowsDecorativeAnimation)
        XCTAssertTrue(p.allowsLoadingSpinner)
        XCTAssertEqual(p.duration(milliseconds: DesignTokens.Motion.standard), 0)
    }

    func testExplicitReduceStopsEverything() {
        for p in [MotionPolicy(osReduceMotion: true, inAppReduceMotion: false, potatoMode: true),
                  MotionPolicy(osReduceMotion: false, inAppReduceMotion: true, potatoMode: false)] {
            XCTAssertFalse(p.allowsDecorativeAnimation)
            XCTAssertFalse(p.allowsLoadingSpinner)
        }
    }

    func testNoSignalsAllowsMotion() {
        let p = MotionPolicy(osReduceMotion: false, inAppReduceMotion: false, potatoMode: false)
        XCTAssertTrue(p.allowsDecorativeAnimation)
        XCTAssertEqual(p.duration(milliseconds: 200), 200)
    }
}
