import Foundation

/// Phase 3 domain models. Deck/question payloads stay verbatim JSONValue
/// trees (Phase 2 contract): typed accessors read known fields, mutations
/// edit known keys, unknown web fields survive untouched. Raw type strings
/// are exact web values; never rename them.

extension JSONValue {
    var stringArray: [String] { (arrayValue ?? []).compactMap(\.stringValue) }
    static func strings(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }
    /// Encode any Codable value into the lossless tree.
    static func encoding<T: Encodable>(_ value: T) -> JSONValue? {
        guard let data = try? JSONEncoder().encode(value),
              let parsed = try? JSONValue.parse(data) else { return nil }
        return parsed
    }
    func decoding<T: Decodable>(_ type: T.Type) -> T? {
        guard let data = try? serializedData() else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

struct MatchPair: Codable, Equatable, Hashable {
    var left: String
    var right: String
}

struct TutorNotes: Codable, Equatable {
    struct WhyWrong: Codable, Equatable { var option: String; var why: String }
    var simple: String?
    var whyCorrect: String?
    var mnemonic: String?
    var example: String?
    var whyWrong: [WhyWrong]?
}

struct QuestionModel: Identifiable, Equatable, Hashable {
    var payload: JSONValue

    init(payload: JSONValue) { self.payload = payload }

    init(id: String = UUID().uuidString, type: QuestionType, prompt: String, answer: String) {
        payload = .object([
            "id": .string(id), "type": .string(type.rawValue),
            "question": .string(prompt), "answer": .string(answer),
            "difficulty": .string("medium"),
        ])
    }

    var id: String { payload["id"]?.stringValue ?? "" }
    var typeRaw: String { payload["type"]?.stringValue ?? "" }
    var type: QuestionType? { QuestionType(rawValue: typeRaw) }
    var prompt: String { payload["question"]?.stringValue ?? "" }
    var answer: String { payload["answer"]?.stringValue ?? "" }
    var options: [String] { payload["options"]?.stringArray ?? [] }
    var correctOptions: [String]? {
        payload["correctOptions"] == nil ? nil : payload["correctOptions"]?.stringArray
    }
    var explanation: String? { payload["explanation"]?.stringValue }
    var incorrectExplanation: String? { payload["incorrectExplanation"]?.stringValue }
    var difficulty: String { payload["difficulty"]?.stringValue ?? "medium" }
    var concept: String? { payload["concept"]?.stringValue }
    var hint: String? { payload["hint"]?.stringValue }
    var tags: [String] { payload["tags"]?.stringArray ?? [] }
    var items: [String]? { payload["items"] == nil ? nil : payload["items"]?.stringArray }
    var pairs: [MatchPair]? { payload["pairs"]?.decoding([MatchPair].self) }
    var blanks: [String]? { payload["blanks"] == nil ? nil : payload["blanks"]?.stringArray }
    var wordBank: [String]? { payload["wordBank"] == nil ? nil : payload["wordBank"]?.stringArray }
    var tutor: TutorNotes? { payload["tutor"]?.decoding(TutorNotes.self) }

    mutating func set(_ key: String, _ value: JSONValue?) { payload.set(key, value) }
    mutating func setString(_ key: String, _ value: String?) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        payload.set(key, (trimmed?.isEmpty ?? true) ? nil : .string(trimmed!))
    }
    mutating func setStrings(_ key: String, _ values: [String]?) {
        payload.set(key, values.map(JSONValue.strings))
    }
}

extension QuestionType {
    /// Web TYPE_LABELS (answers.ts), exact wording.
    var label: String {
        switch self {
        case .flashcard: return "Flashcard"
        case .multipleChoice: return "Multiple Choice"
        case .multipleSelect: return "Select All That Apply"
        case .trueFalse: return "True / False"
        case .fillBlank: return "Fill in the Blank"
        case .shortAnswer: return "Short Answer"
        case .ordering: return "Ordering"
        case .matching: return "Matching"
        case .wordBank: return "Word Bank"
        }
    }
    var systemImage: String {
        switch self {
        case .flashcard: return "rectangle.on.rectangle"
        case .multipleChoice: return "list.bullet.circle"
        case .multipleSelect: return "checklist"
        case .trueFalse: return "checkmark.circle"
        case .fillBlank: return "text.cursor"
        case .shortAnswer: return "pencil.line"
        case .ordering: return "arrow.up.arrow.down"
        case .matching: return "arrow.left.arrow.right"
        case .wordBank: return "character.book.closed"
        }
    }
}

/// SRS card, exact web shape (srs.ts SrsCard). Times are epoch milliseconds.
struct SrsCard: Codable, Equatable {
    var ease: Double
    var interval: Double
    var due: Double
    var reps: Int
    var lapses: Int
    var lastReviewed: Double
    var streak: Int
}

struct SrsConfig: Codable, Equatable {
    var learningStepMinutes: Double
    var easyBonus: Double
    var intervalModifier: Double
    var maxIntervalDays: Double
    var dailyNewCardCap: Int

    static let defaults = SrsConfig(
        learningStepMinutes: 10, easyBonus: 1.25, intervalModifier: 1,
        maxIntervalDays: 365, dailyNewCardCap: 20)

    /// Partial decode: imported backups may carry any subset / junk.
    init(from payload: JSONValue?) {
        self = SrsEngine.clampConfig(
            learningStepMinutes: payload?["learningStepMinutes"]?.numberValue,
            easyBonus: payload?["easyBonus"]?.numberValue,
            intervalModifier: payload?["intervalModifier"]?.numberValue,
            maxIntervalDays: payload?["maxIntervalDays"]?.numberValue,
            dailyNewCardCap: payload?["dailyNewCardCap"]?.numberValue)
    }

    init(learningStepMinutes: Double, easyBonus: Double, intervalModifier: Double,
         maxIntervalDays: Double, dailyNewCardCap: Int) {
        self.learningStepMinutes = learningStepMinutes
        self.easyBonus = easyBonus
        self.intervalModifier = intervalModifier
        self.maxIntervalDays = maxIntervalDays
        self.dailyNewCardCap = dailyNewCardCap
    }
}

struct DeckModel: Identifiable, Equatable {
    var payload: JSONValue
    var sortIndex: Int

    init(payload: JSONValue, sortIndex: Int = 0) {
        self.payload = payload
        self.sortIndex = sortIndex
    }

    static func new(title: String, subject: String, tags: [String], now: Double) -> DeckModel {
        DeckModel(payload: .object([
            "id": .string(UUID().uuidString), "title": .string(title),
            "subject": .string(subject), "color": .string("#C1282E"),
            "tags": .strings(tags), "createdAt": .number(now),
            "favorite": .bool(false), "questions": .array([]),
            "masteredIds": .array([]), "bookmarks": .array([]),
            "notes": .object([:]),
        ]))
    }

    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Untitled deck" }
    var subject: String { payload["subject"]?.stringValue ?? "" }
    var deckDescription: String? { payload["description"]?.stringValue }
    var color: String { payload["color"]?.stringValue ?? "#C1282E" }
    var tags: [String] { payload["tags"]?.stringArray ?? [] }
    var favorite: Bool { payload["favorite"]?.boolValue ?? false }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var lastStudiedAt: Double? { payload["lastStudiedAt"]?.numberValue }
    var questions: [QuestionModel] {
        (payload["questions"]?.arrayValue ?? []).map(QuestionModel.init(payload:))
    }
    var masteredIds: [String] { payload["masteredIds"]?.stringArray ?? [] }
    var bookmarks: [String] { payload["bookmarks"]?.stringArray ?? [] }
    var notes: [String: String] {
        (payload["notes"]?.objectValue ?? [:]).compactMapValues(\.stringValue)
    }
    var suspended: [String] { payload["suspended"]?.stringArray ?? [] }
    var srs: [String: SrsCard] {
        (payload["srs"]?.objectValue ?? [:]).compactMapValues { $0.decoding(SrsCard.self) }
    }
    var learningPath: LearningPathModel? {
        payload["learningPath"]?.decoding(LearningPathModel.self)
    }

    func question(id: String) -> QuestionModel? { questions.first { $0.id == id } }
    func isSuspended(_ questionID: String) -> Bool { suspended.contains(questionID) }
    func isBookmarked(_ questionID: String) -> Bool { bookmarks.contains(questionID) }

    mutating func set(_ key: String, _ value: JSONValue?) { payload.set(key, value) }
    mutating func setQuestions(_ questions: [QuestionModel]) {
        payload.set("questions", .array(questions.map(\.payload)))
    }
    mutating func setSrsCard(_ card: SrsCard, for questionID: String) {
        var map = payload["srs"] ?? .object([:])
        map.set(questionID, .encoding(card))
        payload.set("srs", map)
    }
    mutating func removeSrsCard(for questionID: String) {
        guard var map = payload["srs"] else { return }
        map.set(questionID, nil)
        payload.set("srs", map)
    }
}

// MARK: - Learning path (web types.ts LearningPath, verbatim field names)

struct LearningPathModel: Codable, Equatable, Identifiable {
    var id: String
    var deckId: String
    var title: String
    var description: String?
    var source: String
    var lengthPreset: String?
    var stages: [LearningStageModel]
    var createdAt: Double
    var updatedAt: Double
    var completedAt: Double?
    var totalMasteryPct: Double
    var conceptsCovered: [String]
    var estimatedMinutes: Double
    var reinforcementQuestionIds: [String]
}

struct LearningStageModel: Codable, Equatable, Identifiable {
    var id: String
    var index: Int
    var title: String
    var description: String?
    var purpose: String
    var objectives: [String]
    var concepts: [String]
    var prerequisiteConcepts: [String]?
    var difficultyTarget: String
    var progress: StageProgressModel
    var activities: [LearningActivityModel]
    var masteryPct: Double
    var estimatedMinutes: Double
}

struct StageProgressModel: Codable, Equatable {
    var status: String
    var completedAt: Double?
    var startedAt: Double?
    var totalQuestionsAnswered: Int
    var correctAnswers: Int
    var questionsRequiringReinforcement: [String]
}

struct LearningActivityModel: Codable, Equatable, Identifiable {
    var id: String
    var type: String
    var title: String
    var description: String?
    var objective: String?
    var questions: [ActivityQuestionRef]
    var estimatedMinutes: Double
    var masteryPct: Double
    var completed: Bool
    var completedAt: Double?
}

struct ActivityQuestionRef: Codable, Equatable {
    var questionId: String
    var isReinforcement: Bool?
    var mastered: Bool
    var attempts: Int
    var correctAttempts: Int
    var lastAnsweredAt: Double?
}

// MARK: - Quiz (web SavedQuizSession / AnswerRecord / QuizConfig shapes)

struct AnswerRecord: Codable, Equatable {
    var questionId: String
    var deckId: String
    var type: String
    var difficulty: String
    var concept: String?
    var correct: Bool
    var skipped: Bool
    var overridden: Bool?
    var timeMs: Double
    var given: String?
}

struct QuizConfigModel: Codable, Equatable {
    var deckIds: [String]
    var questionCount: Int
    var types: [String]
    var difficulties: [String]
    var shuffle: Bool
    var perQuestionSeconds: Double?
    var totalMinutes: Double?
    var unlimited: Bool
    var passingScore: Double
    var xpEnabled: Bool
    var instantFeedback: Bool
    var feedbackOnNextQuestion: Bool
    var bookmarkedOnly: Bool
    var roundPauses: Bool
    var questionsPerRound: Int
    var pauseAutoAdvanceSeconds: Double?
    var pauseAfterSubtopic: Bool

    static func make(deckIds: [String], questionCount: Int, types: [QuestionType],
                     totalMinutes: Double?) -> QuizConfigModel {
        QuizConfigModel(
            deckIds: deckIds, questionCount: questionCount,
            types: types.map(\.rawValue), difficulties: ["easy", "medium", "hard"],
            shuffle: true, perQuestionSeconds: nil, totalMinutes: totalMinutes,
            unlimited: totalMinutes == nil, passingScore: 70, xpEnabled: true,
            instantFeedback: false, feedbackOnNextQuestion: false,
            bookmarkedOnly: false, roundPauses: false, questionsPerRound: 10,
            pauseAutoAdvanceSeconds: nil, pauseAfterSubtopic: false)
    }
}

/// Pool entries keep their full question payload plus the web's injected
/// `deckId`, so a saved session resumes even if the deck later changes.
struct SavedQuizSession: Equatable, Identifiable {
    var id: String
    var savedAt: Double
    var pool: [QuestionModel]
    var poolDeckIds: [String]
    var config: QuizConfigModel
    var answers: [AnswerRecord]
    var currentIndex: Int
    var hearts: Int?
    var totalElapsedMs: Double
    var deckIds: [String]
    var deckTitles: [String]
    var combo: Int
    var bestCombo: Int
    var xp: Int
    /// Native-only resume extras (flagged + in-progress givens), stored
    /// under extra keys web ignores; disclosed in docs/phase3.
    var flaggedQuestionIds: [String] = []
    var givens: [String: String] = [:]
    var remainingMs: Double?

    var payload: JSONValue {
        var poolPayloads: [JSONValue] = []
        for (index, question) in pool.enumerated() {
            var entry = question.payload
            entry.set("deckId", .string(poolDeckIds.indices.contains(index)
                                        ? poolDeckIds[index] : ""))
            poolPayloads.append(entry)
        }
        var object: [String: JSONValue] = [
            "id": .string(id), "savedAt": .number(savedAt),
            "pool": .array(poolPayloads),
            "config": .encoding(config) ?? .object([:]),
            "answers": .encoding(answers) ?? .array([]),
            "currentIndex": .number(Double(currentIndex)),
            "totalElapsedMs": .number(totalElapsedMs),
            "deckIds": .strings(deckIds), "deckTitles": .strings(deckTitles),
            "combo": .number(Double(combo)), "bestCombo": .number(Double(bestCombo)),
            "xp": .number(Double(xp)),
            "flaggedQuestionIds": .strings(flaggedQuestionIds),
            "givens": .object(givens.mapValues(JSONValue.string)),
        ]
        if let hearts { object["hearts"] = .number(Double(hearts)) }
        if let remainingMs { object["remainingMs"] = .number(remainingMs) }
        return .object(object)
    }

    init?(payload: JSONValue) {
        guard let id = payload["id"]?.stringValue,
              let config = payload["config"]?.decoding(QuizConfigModel.self)
        else { return nil }
        self.id = id
        savedAt = payload["savedAt"]?.numberValue ?? 0
        let entries = payload["pool"]?.arrayValue ?? []
        pool = entries.map(QuestionModel.init(payload:))
        poolDeckIds = entries.map { $0["deckId"]?.stringValue ?? "" }
        self.config = config
        answers = payload["answers"]?.decoding([AnswerRecord].self) ?? []
        currentIndex = Int(payload["currentIndex"]?.numberValue ?? 0)
        hearts = payload["hearts"]?.numberValue.map(Int.init)
        totalElapsedMs = payload["totalElapsedMs"]?.numberValue ?? 0
        deckIds = payload["deckIds"]?.stringArray ?? []
        deckTitles = payload["deckTitles"]?.stringArray ?? []
        combo = Int(payload["combo"]?.numberValue ?? 0)
        bestCombo = Int(payload["bestCombo"]?.numberValue ?? 0)
        xp = Int(payload["xp"]?.numberValue ?? 0)
        flaggedQuestionIds = payload["flaggedQuestionIds"]?.stringArray ?? []
        givens = (payload["givens"]?.objectValue ?? [:]).compactMapValues(\.stringValue)
        remainingMs = payload["remainingMs"]?.numberValue
    }

    init(id: String, savedAt: Double, pool: [QuestionModel], poolDeckIds: [String],
         config: QuizConfigModel, answers: [AnswerRecord], currentIndex: Int,
         totalElapsedMs: Double, deckIds: [String], deckTitles: [String],
         combo: Int, bestCombo: Int, xp: Int) {
        self.id = id; self.savedAt = savedAt; self.pool = pool
        self.poolDeckIds = poolDeckIds; self.config = config; self.answers = answers
        self.currentIndex = currentIndex; self.totalElapsedMs = totalElapsedMs
        self.deckIds = deckIds; self.deckTitles = deckTitles
        self.combo = combo; self.bestCombo = bestCombo; self.xp = xp
    }
}

/// One card in any study surface queue.
struct StudyItem: Identifiable, Equatable {
    var deckId: String
    var deckTitle: String
    var question: QuestionModel
    var card: SrsCard?
    var id: String { "\(deckId)/\(question.id)" }
}
