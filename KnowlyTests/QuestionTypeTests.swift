import XCTest
@testable import Knowly

final class QuestionTypeTests: XCTestCase {
    func testExactSerializedRawValues() {
        XCTAssertEqual(QuestionType.allCases.map(\.rawValue), [
            "flashcard", "multiple-choice", "multiple-select", "true-false",
            "fill-blank", "short-answer", "ordering", "matching", "word-bank",
        ])
    }

    func testSRSGrades() {
        XCTAssertEqual(SRSGrade.allCases.map(\.rawValue),
                       ["again", "hard", "good", "easy"])
    }
}
