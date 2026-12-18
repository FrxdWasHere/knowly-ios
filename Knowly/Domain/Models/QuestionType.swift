import Foundation

/// Exact serialized raw values from the web app (spec section 6.2).
/// Do not rename: backup-v2 compatibility depends on these strings.
enum QuestionType: String, CaseIterable, Codable {
    case flashcard
    case multipleChoice = "multiple-choice"
    case multipleSelect = "multiple-select"
    case trueFalse = "true-false"
    case fillBlank = "fill-blank"
    case shortAnswer = "short-answer"
    case ordering
    case matching
    case wordBank = "word-bank"
}

/// SRS grades (spec section 6.3). Ease starts 2.5, clamped 1.3...3.0;
/// leech threshold is 3 lapses. Scheduler port is Phase 3, golden-tested.
enum SRSGrade: String, CaseIterable, Codable {
    case again, hard, good, easy
}
