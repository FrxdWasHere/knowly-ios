import Foundation

/// Grading + shuffling port of web `answers.ts` + `interactive.ts`.
/// Serialization separators are exact: items " | ", pairs " => ",
/// multiple-select is a JSON array string, word-bank blanks are "___".
enum Grading {
    static let itemSeparator = " | "
    static let pairSeparator = " => "
    static let blankToken = "___"
    static let interactiveTypes: [QuestionType] = [
        .multipleSelect, .ordering, .matching, .wordBank,
    ]

    static func isInteractive(_ type: QuestionType) -> Bool {
        interactiveTypes.contains(type)
    }

    // MARK: Normalization (answers.ts normalize / interactive norm)

    static func normalize(_ value: String) -> String {
        let stripped = value.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { !".,;:!?\"'`".contains($0) }
        return stripped.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func looseNorm(_ value: String) -> String {
        value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Token-overlap similarity (answers.ts).
    static func similarity(_ a: String, _ b: String) -> Double {
        let at = Set(normalize(a).split(separator: " ").map(String.init))
        let bt = Set(normalize(b).split(separator: " ").map(String.init))
        guard !at.isEmpty, !bt.isEmpty else { return 0 }
        return Double(at.intersection(bt).count) / Double(max(at.count, bt.count))
    }

    // MARK: Serialization (interactive.ts)

    static func serializeOrdering(_ items: [String]) -> String {
        items.joined(separator: itemSeparator)
    }
    static func serializeMatching(_ pairs: [MatchPair]) -> String {
        pairs.map { "\($0.left)\(pairSeparator)\($0.right)" }
            .joined(separator: itemSeparator)
    }
    static func serializeWordBank(_ blanks: [String]) -> String {
        blanks.joined(separator: itemSeparator)
    }
    static func serializeMultipleSelect(_ options: [String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: options),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }
    static func parseMultipleSelect(_ value: String) -> [String] {
        guard let data = value.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data),
              let array = parsed as? [String] else { return [] }
        return array
    }
    static func parseOrdering(_ value: String, items: [String]) -> [String]? {
        guard !value.isEmpty else { return nil }
        let parts = value.components(separatedBy: itemSeparator)
        guard parts.count == items.count, parts.sorted() == items.sorted() else { return nil }
        return parts
    }
    static func countBlanks(_ text: String) -> Int {
        text.components(separatedBy: blankToken).count - 1
    }
    static func splitBlanks(_ text: String) -> [String] {
        text.components(separatedBy: blankToken)
    }

    static func canonicalAnswer(_ question: QuestionModel) -> String {
        switch question.type {
        case .multipleSelect:
            return serializeMultipleSelect(
                question.correctOptions ?? parseMultipleSelect(question.answer))
        case .ordering:
            return (question.items?.isEmpty == false)
                ? serializeOrdering(question.items!) : question.answer
        case .matching:
            return (question.pairs?.isEmpty == false)
                ? serializeMatching(question.pairs!) : question.answer
        case .wordBank:
            return (question.blanks?.isEmpty == false)
                ? serializeWordBank(question.blanks!) : question.answer
        default:
            return question.answer
        }
    }

    static func displayAnswer(_ question: QuestionModel) -> String {
        switch question.type {
        case .multipleSelect:
            return (question.correctOptions ?? parseMultipleSelect(question.answer))
                .joined(separator: ", ")
        case .ordering:
            let items = question.items
                ?? canonicalAnswer(question).components(separatedBy: itemSeparator)
            return items.enumerated()
                .map { "\($0.offset + 1). \($0.element)" }.joined(separator: "  ")
        case .matching:
            let text = (question.pairs ?? [])
                .map { "\($0.left) → \($0.right)" }.joined(separator: "   ·   ")
            return text.isEmpty ? canonicalAnswer(question) : text
        case .wordBank:
            return (question.blanks
                ?? canonicalAnswer(question).components(separatedBy: itemSeparator))
                .joined(separator: ", ")
        default:
            return question.answer
        }
    }

    /// Answers + distractors (interactive.ts wordBankPool).
    static func wordBankPool(_ question: QuestionModel) -> [String] {
        let blanks = question.blanks ?? []
        let extra = (question.wordBank ?? []).filter { !blanks.contains($0) }
        return blanks + extra
    }

    // MARK: Checking (answers.ts checkAnswer + interactive checkInteractive)

    static func check(_ question: QuestionModel, given: String) -> Bool {
        guard let type = question.type else { return false }
        if isInteractive(type) { return checkInteractive(question, given: given) }
        let g = normalize(given)
        let a = normalize(question.answer)
        guard !g.isEmpty else { return false }
        switch type {
        case .multipleChoice, .trueFalse:
            return g == a
        case .fillBlank:
            return g == a || similarity(given, question.answer) >= 0.8
        case .shortAnswer:
            return g == a || similarity(given, question.answer) >= 0.55
        case .flashcard:
            // Self-graded; never auto-passed by a typed answer (fail-closed).
            return false
        default:
            return g == a
        }
    }

    static func checkInteractive(_ question: QuestionModel, given: String) -> Bool {
        guard !given.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let expected = canonicalAnswer(question)
        switch question.type {
        case .multipleSelect:
            let correct = (question.correctOptions ?? parseMultipleSelect(expected))
                .map(looseNorm)
            let selected = parseMultipleSelect(given).map(looseNorm)
            guard !correct.isEmpty, correct.count == selected.count else { return false }
            return Set(correct).count == correct.count
                && Set(selected).count == selected.count
                && correct.allSatisfy { Set(selected).contains($0) }
        case .matching:
            func toMap(_ text: String) -> [String: String] {
                var map: [String: String] = [:]
                for chunk in text.components(separatedBy: itemSeparator) {
                    let parts = chunk.components(separatedBy: pairSeparator)
                    if parts.count == 2 { map[looseNorm(parts[0])] = looseNorm(parts[1]) }
                }
                return map
            }
            let exp = toMap(expected)
            let got = toMap(given)
            guard !exp.isEmpty, exp.count == got.count else { return false }
            return exp.allSatisfy { got[$0.key] == $0.value }
        default:
            let a = expected.components(separatedBy: itemSeparator).map(looseNorm)
            let b = given.components(separatedBy: itemSeparator).map(looseNorm)
            return a.count == b.count && zip(a, b).allSatisfy { $0.0 == $0.1 }
        }
    }

    /// Feedback explanation selection (answers.ts questionFeedbackExplanation).
    static func feedbackExplanation(_ question: QuestionModel, given: String?,
                                    correct: Bool) -> String? {
        switch question.type {
        case .multipleChoice, .multipleSelect, .trueFalse:
            if correct { return question.tutor?.whyCorrect ?? question.explanation }
            let normalizedGiven = given?.trimmingCharacters(in: .whitespaces).lowercased()
            let optionWhy = normalizedGiven.flatMap { givenText in
                question.tutor?.whyWrong?.first {
                    $0.option.trimmingCharacters(in: .whitespaces).lowercased() == givenText
                }?.why
            }
            return optionWhy ?? question.incorrectExplanation ?? question.explanation
        default:
            return correct ? question.explanation
                : (question.incorrectExplanation ?? question.explanation)
        }
    }
}

// MARK: - Shuffling everywhere (Fred rule)

/// Deterministic SplitMix64 so a presentation shuffles once and stays
/// stable through re-renders/rotation, and golden tests can pin order.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum Shuffling {
    /// Fisher–Yates, same algorithm shape as web shuffleArray.
    static func shuffled<T>(_ values: [T], seed: UInt64) -> [T] {
        var copy = values
        var rng = SeededRandom(seed: seed)
        guard copy.count > 1 else { return copy }
        for index in stride(from: copy.count - 1, through: 1, by: -1) {
            let swap = Int(rng.next() % UInt64(index + 1))
            copy.swapAt(index, swap)
        }
        return copy
    }

    static func shuffled<T>(_ values: [T]) -> [T] {
        shuffled(values, seed: UInt64.random(in: UInt64.min...UInt64.max))
    }

    /// Stable per-presentation seed from a session + question identity.
    static func seed(session: String, questionID: String, salt: String = "") -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(session)|\(questionID)|\(salt)".utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01b3
        }
        return hash
    }
}

/// What the learner sees for one question: every answer list shuffled
/// independently (options, ordering items, BOTH matching columns,
/// word-bank pool, true/false order). Correct mapping is by value, so
/// grading the serialized given is unaffected by presentation order.
struct QuestionPresentation: Equatable {
    var options: [String] = []
    var orderingItems: [String] = []
    var matchingLeft: [String] = []
    var matchingRight: [String] = []
    var wordBankPool: [String] = []
    var trueFalseOptions: [String] = []

    static func make(question: QuestionModel, sessionSeed: String) -> QuestionPresentation {
        func seed(_ salt: String) -> UInt64 {
            Shuffling.seed(session: sessionSeed, questionID: question.id, salt: salt)
        }
        var presentation = QuestionPresentation()
        switch question.type {
        case .multipleChoice, .multipleSelect:
            presentation.options = Shuffling.shuffled(question.options, seed: seed("options"))
        case .trueFalse:
            presentation.trueFalseOptions = Shuffling.shuffled(
                ["True", "False"], seed: seed("truefalse"))
        case .ordering:
            presentation.orderingItems = Shuffling.shuffled(
                question.items ?? [], seed: seed("ordering"))
        case .matching:
            let pairs = question.pairs ?? []
            presentation.matchingLeft = Shuffling.shuffled(
                pairs.map(\.left), seed: seed("matching-left"))
            presentation.matchingRight = Shuffling.shuffled(
                pairs.map(\.right), seed: seed("matching-right"))
        case .wordBank:
            presentation.wordBankPool = Shuffling.shuffled(
                Grading.wordBankPool(question), seed: seed("wordbank"))
        default:
            break
        }
        return presentation
    }
}
