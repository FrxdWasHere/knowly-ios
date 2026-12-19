import Foundation

/// Phase 6 gamification: direct port of web `src/lib/gamification.ts`
/// plus the `recordSession` progress fold in `src/store/knowly.tsx`.
/// Formulas are golden-tested against the web suite's expectations
/// (Phase6GoldenTests). Do not "improve" constants here: XP parity
/// across web/iOS is the contract.
enum Gamification {
    static let xpPerAnswer = 2
    static let xpPerCorrect = 8
    static let historyLimit = 200
    static let resultsLimit = 50

    struct LevelInfo: Equatable {
        var level: Int
        var intoLevel: Int
        var needed: Int
        var pct: Double
    }

    /// Web levelFromXp: level n requires round(100 * n^1.35) XP,
    /// consumed level by level from the total.
    static func levelFromXp(_ xp: Int) -> LevelInfo {
        var level = 1
        var required = 100
        var remaining = max(0, xp)
        while remaining >= required {
            remaining -= required
            level += 1
            required = Int((100 * pow(Double(level), 1.35)).rounded())
        }
        return LevelInfo(level: level, intoLevel: remaining,
                         needed: required,
                         pct: required > 0
                            ? Double(remaining) / Double(required) * 100 : 0)
    }

    static func comboMultiplier(_ combo: Int) -> Double {
        if combo >= 15 { return 3 }
        if combo >= 10 { return 2.5 }
        if combo >= 5 { return 2 }
        if combo >= 3 { return 1.5 }
        return 1
    }

    /// Web xpForAnswer: skipped and wrong answers earn nothing (a miss
    /// is never paid at the pre-answer combo multiplier).
    static func xpForAnswer(correct: Bool, skipped: Bool,
                            difficulty: String, combo: Int) -> Int {
        if skipped || !correct { return 0 }
        let base = xpPerAnswer + xpPerCorrect
        let diffBonus = difficulty == "hard" ? 4
            : difficulty == "medium" ? 2 : 0
        return Int((Double(base + diffBonus)
                    * comboMultiplier(combo)).rounded())
    }

    static func xpForAnswer(_ record: AnswerRecord, combo: Int) -> Int {
        xpForAnswer(correct: record.correct, skipped: record.skipped,
                    difficulty: record.difficulty, combo: combo)
    }

    /// Web xpForReviewGrade (#29): again 0, hard half base (rounded),
    /// good base, easy base + 2. Record is the correct-answer record
    /// for the card (combo 0).
    static func xpForReviewGrade(_ grade: SRSGrade,
                                 difficulty: String) -> Int {
        if grade == .again { return 0 }
        let base = xpForAnswer(correct: true, skipped: false,
                               difficulty: difficulty, combo: 0)
        if grade == .hard { return Int((Double(base) / 2).rounded()) }
        return base + (grade == .easy ? 2 : 0)
    }

    /// Combo-replay XP for a whole answer list (web overrideQuizAnswer /
    /// mergeRetryAnswers replay, and the quiz submit path).
    static func xpForAnswers(_ answers: [AnswerRecord],
                             xpEnabled: Bool = true) -> Int {
        guard xpEnabled else { return 0 }
        var xp = 0
        var combo = 0
        for answer in answers {
            xp += xpForAnswer(answer, combo: combo)
            combo = answer.correct && !answer.skipped ? combo + 1 : 0
        }
        return xp
    }

    static func bestCombo(of answers: [AnswerRecord]) -> Int {
        var best = 0
        var combo = 0
        for answer in answers {
            combo = answer.correct && !answer.skipped ? combo + 1 : 0
            best = max(best, combo)
        }
        return best
    }

    /// Web firstAttemptPerQuestion: one record per question, decided
    /// by the FIRST attempt (study retries append a second record).
    static func firstAttemptPerQuestion(
        _ answers: [AnswerRecord]) -> [AnswerRecord] {
        var seen = Set<String>()
        return answers.filter { seen.insert($0.questionId).inserted }
    }

    static func gradeFor(pct: Double) -> String {
        if pct >= 97 { return "A+" }
        if pct >= 93 { return "A" }
        if pct >= 90 { return "A-" }
        if pct >= 87 { return "B+" }
        if pct >= 83 { return "B" }
        if pct >= 80 { return "B-" }
        if pct >= 75 { return "C+" }
        if pct >= 70 { return "C" }
        if pct >= 60 { return "D" }
        return "F"
    }

    // MARK: Achievements (web ACHIEVEMENTS, verbatim ids/names/copy)

    struct Achievement: Identifiable, Equatable {
        var id: String
        var name: String
        var description: String
        var systemImage: String
    }

    static let achievements: [Achievement] = [
        .init(id: "first-deck", name: "First Deck",
              description: "Import your first deck into Knowly.",
              systemImage: "square.stack.3d.up"),
        .init(id: "hundred", name: "100 Questions",
              description: "Answer 100 questions.",
              systemImage: "target"),
        .init(id: "thousand", name: "1000 Questions",
              description: "Answer 1,000 questions.",
              systemImage: "scope"),
        .init(id: "perfect", name: "Perfect Quiz",
              description: "Finish a quiz with 100% accuracy.",
              systemImage: "diamond"),
        .init(id: "streak-7", name: "7 Day Streak",
              description: "Study seven days in a row.",
              systemImage: "flame"),
        .init(id: "streak-30", name: "30 Day Streak",
              description: "Study thirty days in a row.",
              systemImage: "trophy"),
        .init(id: "night-owl", name: "Night Owl",
              description: "Study between midnight and 4am.",
              systemImage: "moon"),
        .init(id: "early-bird", name: "Early Bird",
              description: "Study between 4am and 7am.",
              systemImage: "sunrise"),
        .init(id: "deck-master", name: "Deck Master",
              description: "Master every question in a deck.",
              systemImage: "award"),
        .init(id: "quiz-master", name: "Quiz Master",
              description: "Complete 25 quizzes.",
              systemImage: "medal"),
        .init(id: "recall-expert", name: "Active Recall Expert",
              description: "Reach a 90% lifetime accuracy over 200+ answers.",
              systemImage: "brain"),
        .init(id: "combo-10", name: "On Fire",
              description: "Hit a 10-answer correct combo.",
              systemImage: "bolt"),
    ]

    static func achievementEarned(_ id: String, progress: ProgressModel,
                                  decks: [DeckModel]) -> Bool {
        switch id {
        case "first-deck": return decks.count >= 1
        case "hundred": return progress.totalAnswered >= 100
        case "thousand": return progress.totalAnswered >= 1000
        case "perfect": return progress.perfectQuizzes >= 1
        case "streak-7": return progress.longestStreak >= 7
        case "streak-30": return progress.longestStreak >= 30
        case "night-owl": return progress.nightOwl
        case "early-bird": return progress.earlyBird
        case "deck-master":
            return decks.contains {
                !$0.questions.isEmpty
                    && $0.masteredIds.count >= $0.questions.count
            }
        case "quiz-master": return progress.quizzesCompleted >= 25
        case "recall-expert":
            return progress.totalAnswered >= 200
                && Double(progress.totalCorrect)
                    / Double(progress.totalAnswered) >= 0.9
        case "combo-10": return progress.bestCombo >= 10
        default: return false
        }
    }

    /// Web evaluateAchievements + flushAchievements: append newly
    /// earned ids in catalogue order, never re-unlock.
    static func flushAchievements(_ progress: ProgressModel,
                                  decks: [DeckModel]) -> ProgressModel {
        var next = progress
        for achievement in achievements
        where !next.unlockedAchievements.contains(achievement.id)
            && achievementEarned(achievement.id, progress: next,
                                 decks: decks) {
            next.unlockedAchievements.append(achievement.id)
        }
        return next
    }
}

/// Web `Progress` (types.ts, 19 fields). Payload-preserving: unknown
/// fields in an imported progress object survive a native save.
struct ProgressModel: Equatable {
    var payload: JSONValue

    init(payload: JSONValue = .object([:])) { self.payload = payload }

    private func int(_ key: String) -> Int {
        Int(payload[key]?.numberValue ?? 0)
    }
    private mutating func setInt(_ key: String, _ value: Int) {
        payload.set(key, .number(Double(value)))
    }

    var xp: Int { get { int("xp") } set { setInt("xp", newValue) } }
    var lifetimeXp: Int {
        get { int("lifetimeXp") } set { setInt("lifetimeXp", newValue) }
    }
    var totalAnswered: Int {
        get { int("totalAnswered") } set { setInt("totalAnswered", newValue) }
    }
    var totalCorrect: Int {
        get { int("totalCorrect") } set { setInt("totalCorrect", newValue) }
    }
    var totalIncorrect: Int {
        get { int("totalIncorrect") }
        set { setInt("totalIncorrect", newValue) }
    }
    var totalSkipped: Int {
        get { int("totalSkipped") } set { setInt("totalSkipped", newValue) }
    }
    var studyTimeMs: Int {
        get { int("studyTimeMs") } set { setInt("studyTimeMs", newValue) }
    }
    var streak: Int {
        get { int("streak") } set { setInt("streak", newValue) }
    }
    var longestStreak: Int {
        get { int("longestStreak") } set { setInt("longestStreak", newValue) }
    }
    var lastStudyDay: String? {
        get { payload["lastStudyDay"]?.stringValue }
        set {
            payload.set("lastStudyDay",
                        newValue.map(JSONValue.string) ?? .null)
        }
    }
    var studyDays: [String: Int] {
        get {
            (payload["studyDays"]?.objectValue ?? [:])
                .compactMapValues { $0.numberValue.map(Int.init) }
        }
        set {
            payload.set("studyDays", .object(
                newValue.mapValues { .number(Double($0)) }))
        }
    }
    var nightOwl: Bool {
        get { payload["nightOwl"]?.boolValue ?? false }
        set { payload.set("nightOwl", .bool(newValue)) }
    }
    var earlyBird: Bool {
        get { payload["earlyBird"]?.boolValue ?? false }
        set { payload.set("earlyBird", .bool(newValue)) }
    }
    var unlockedAchievements: [String] {
        get { payload["unlockedAchievements"]?.stringArray ?? [] }
        set { payload.set("unlockedAchievements", .strings(newValue)) }
    }
    var perfectQuizzes: Int {
        get { int("perfectQuizzes") }
        set { setInt("perfectQuizzes", newValue) }
    }
    var quizzesCompleted: Int {
        get { int("quizzesCompleted") }
        set { setInt("quizzesCompleted", newValue) }
    }
    var bestAccuracy: Double {
        get { payload["bestAccuracy"]?.numberValue ?? 0 }
        set { payload.set("bestAccuracy", .number(newValue)) }
    }
    var bestCombo: Int {
        get { int("bestCombo") } set { setInt("bestCombo", newValue) }
    }
    var conceptStats: [String: (correct: Int, total: Int)] {
        get {
            (payload["conceptStats"]?.objectValue ?? [:]).mapValues {
                (Int($0["correct"]?.numberValue ?? 0),
                 Int($0["total"]?.numberValue ?? 0))
            }
        }
        set {
            payload.set("conceptStats", .object(newValue.mapValues {
                .object(["correct": .number(Double($0.correct)),
                         "total": .number(Double($0.total))])
            }))
        }
    }

    var accuracy: Double {
        totalAnswered > 0
            ? Double(totalCorrect) / Double(totalAnswered) * 100 : 0
    }
    var isEmpty: Bool { xp == 0 && totalAnswered == 0 }
}

/// Local day key, web `dayKey()` shape: YYYY-MM-DD in the device
/// timezone. Streaks are timezone-sensitive by design (web parity).
enum DayKey {
    static func key(for date: Date,
                    calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day],
                                            from: date)
        return String(format: "%04d-%02d-%02d",
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(fromKey key: String,
                     calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Consecutive-day run ending at `key` (inclusive) within `days`.
    static func runEnding(at key: String, in days: Set<String>,
                          calendar: Calendar = .current) -> Int {
        guard days.contains(key),
              var date = date(fromKey: key, calendar: calendar)
        else { return 0 }
        var run = 0
        while days.contains(self.key(for: date, calendar: calendar)) {
            run += 1
            guard let previous = calendar.date(
                byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return run
    }

    static func longestRun(in days: Set<String>,
                           calendar: Calendar = .current) -> Int {
        days.map { runEnding(at: $0, in: days, calendar: calendar) }
            .max() ?? 0
    }
}

/// One recorded session fold (web recordSession). Pure: the store
/// supplies `now`, the current decks (achievement checks), and
/// persists the returned progress + summary.
struct SessionRecordInput {
    var mode: String  // "study" | "quiz"
    var deckTitles: [String]
    var answered: Int  // excludes skipped (web contract)
    var correct: Int
    var skipped: Int
    var durationMs: Int
    var xpEarned: Int
    var bestCombo: Int
    var conceptStats: [String: (correct: Int, total: Int)] = [:]
}

struct SessionSummaryModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var date: Double { payload["date"]?.numberValue ?? 0 }
    var mode: String { payload["mode"]?.stringValue ?? "study" }
    var deckTitles: [String] { payload["deckTitles"]?.stringArray ?? [] }
    var answered: Int { Int(payload["answered"]?.numberValue ?? 0) }
    var correct: Int { Int(payload["correct"]?.numberValue ?? 0) }
    var skipped: Int { Int(payload["skipped"]?.numberValue ?? 0) }
    var durationMs: Int { Int(payload["durationMs"]?.numberValue ?? 0) }
    var xpEarned: Int { Int(payload["xpEarned"]?.numberValue ?? 0) }
    var percentage: Int { Int(payload["percentage"]?.numberValue ?? 0) }
}

enum SessionRecorder {
    /// Returns the folded progress and the history summary. Mirrors
    /// web exactly: streak same-day keeps, yesterday +1, else 1;
    /// nightOwl hour < 4, earlyBird 4..<7; perfect/best accuracy;
    /// studyDays[today] += answered.
    static func record(progress: ProgressModel,
                       input: SessionRecordInput,
                       decks: [DeckModel],
                       now: Date = Date(),
                       calendar: Calendar = .current)
        -> (progress: ProgressModel, summary: SessionSummaryModel) {
        let today = DayKey.key(for: now, calendar: calendar)
        let yesterday = DayKey.key(
            for: calendar.date(byAdding: .day, value: -1, to: now)
                ?? now, calendar: calendar)
        let hour = calendar.component(.hour, from: now)
        let accuracy = input.answered > 0
            ? Double(input.correct) / Double(input.answered) * 100 : 0
        var next = progress
        let streak = next.lastStudyDay == today ? next.streak
            : next.lastStudyDay == yesterday ? next.streak + 1 : 1
        next.xp += input.xpEarned
        next.lifetimeXp += input.xpEarned
        next.totalAnswered += input.answered
        next.totalCorrect += input.correct
        next.totalIncorrect += input.answered - input.correct
        next.totalSkipped += input.skipped
        next.studyTimeMs += input.durationMs
        next.streak = streak
        next.longestStreak = max(next.longestStreak, streak)
        next.lastStudyDay = today
        var days = next.studyDays
        days[today, default: 0] += input.answered
        next.studyDays = days
        next.nightOwl = next.nightOwl || hour < 4
        next.earlyBird = next.earlyBird || (hour >= 4 && hour < 7)
        if input.mode == "quiz" {
            next.quizzesCompleted += 1
            if input.answered > 0, input.correct == input.answered {
                next.perfectQuizzes += 1
            }
        }
        next.bestAccuracy = max(next.bestAccuracy, accuracy)
        next.bestCombo = max(next.bestCombo, input.bestCombo)
        var concepts = next.conceptStats
        for (key, value) in input.conceptStats {
            let previous = concepts[key] ?? (0, 0)
            concepts[key] = (previous.correct + value.correct,
                             previous.total + value.total)
        }
        next.conceptStats = concepts
        next = Gamification.flushAchievements(next, decks: decks)

        let summary = SessionSummaryModel(payload: .object([
            "id": .string(UUID().uuidString),
            "date": .number(now.timeIntervalSince1970 * 1000),
            "mode": .string(input.mode),
            "deckTitles": .strings(input.deckTitles),
            "answered": .number(Double(input.answered)),
            "correct": .number(Double(input.correct)),
            "skipped": .number(Double(input.skipped)),
            "durationMs": .number(Double(input.durationMs)),
            "xpEarned": .number(Double(input.xpEarned)),
            "percentage": .number(accuracy.rounded()),
        ]))
        return (next, summary)
    }

    /// XP-only award (web xpOnly: module/lesson completion). No
    /// history entry, no totals, no streak — achievements still flush.
    static func awardXpOnly(progress: ProgressModel, xp: Int,
                            decks: [DeckModel]) -> ProgressModel {
        var next = progress
        next.xp += xp
        next.lifetimeXp += xp
        return Gamification.flushAchievements(next, decks: decks)
    }
}
