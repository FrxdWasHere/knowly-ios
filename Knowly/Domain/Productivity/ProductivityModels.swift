import Foundation

// MARK: - Journal (web JournalEntry / JournalMood, types.ts)

/// Web mood raw values are exactly four: great/good/okay/rough.
/// The UI draft's five-step scale (with "Low") is NOT the web shape;
/// web wins so backups round-trip. Labels are words, never emoji-only.
enum JournalMood: String, CaseIterable, Identifiable {
    case rough, okay, good, great
    var id: String { rawValue }
    var label: String {
        switch self {
        case .rough: return "Rough"
        case .okay: return "Okay"
        case .good: return "Good"
        case .great: return "Great"
        }
    }
    /// 1...4 for the trend line.
    var score: Int {
        switch self {
        case .rough: return 1
        case .okay: return 2
        case .good: return 3
        case .great: return 4
        }
    }
}

struct JournalEntryModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var updatedAt: Double { payload["updatedAt"]?.numberValue ?? 0 }
    var title: String { payload["title"]?.stringValue ?? "Untitled entry" }
    var body: String { payload["body"]?.stringValue ?? "" }
    var mood: JournalMood {
        JournalMood(rawValue: payload["mood"]?.stringValue ?? "") ?? .okay
    }
    var tags: [String] { payload["tags"]?.stringArray ?? [] }
    var sessionId: String? { payload["sessionId"]?.stringValue }

    static func new(title: String, body: String, mood: JournalMood,
                    tags: [String], now: Double) -> JournalEntryModel {
        JournalEntryModel(payload: .object([
            "id": .string(UUID().uuidString),
            "createdAt": .number(now), "updatedAt": .number(now),
            "title": .string(title), "body": .string(body),
            "mood": .string(mood.rawValue), "tags": .strings(tags),
        ]))
    }

    mutating func update(title: String, body: String, mood: JournalMood,
                         tags: [String], now: Double) {
        payload.set("title", .string(title))
        payload.set("body", .string(body))
        payload.set("mood", .string(mood.rawValue))
        payload.set("tags", .strings(tags))
        payload.set("updatedAt", .number(now))
    }
}

// MARK: - Timetable (web timetable.ts, ported)

struct TimetableSlotModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    /// 0 = Monday ... 6 = Sunday.
    var day: Int { Int(payload["day"]?.numberValue ?? 0) }
    var start: String { payload["start"]?.stringValue ?? "09:00" }
    var end: String { payload["end"]?.stringValue ?? "10:00" }
    var title: String { payload["title"]?.stringValue ?? "Class" }
    var subject: String? { payload["subject"]?.stringValue }
    var room: String? { payload["room"]?.stringValue }
    var teacher: String? { payload["teacher"]?.stringValue }
    var deckId: String? { payload["deckId"]?.stringValue }
    var courseId: String? { payload["courseId"]?.stringValue }

    static func new(day: Int, start: String, end: String, title: String,
                    subject: String?, room: String?,
                    teacher: String?) -> TimetableSlotModel {
        var object: [String: JSONValue] = [
            "id": .string(UUID().uuidString),
            "day": .number(Double(day)),
            "start": .string(start), "end": .string(end),
            "title": .string(title),
        ]
        if let subject, !subject.isEmpty {
            object["subject"] = .string(subject)
        }
        if let room, !room.isEmpty { object["room"] = .string(room) }
        if let teacher, !teacher.isEmpty {
            object["teacher"] = .string(teacher)
        }
        return TimetableSlotModel(payload: .object(object))
    }
}

enum Timetable {
    static let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday",
                           "Friday", "Saturday", "Sunday"]
    static let dayShort = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    /// JS getDay() (0 = Sunday) -> Monday-first index.
    static func mondayIndex(for date: Date,
                            calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    static func isValidTime(_ value: String) -> Bool {
        let parts = value.split(separator: ":")
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1])
        else { return false }
        return (0...23).contains(hour) && (0...59).contains(minute)
    }

    static func toMinutes(_ value: String) -> Int {
        guard isValidTime(value) else { return 0 }
        let parts = value.split(separator: ":").compactMap { Int($0) }
        return parts[0] * 60 + parts[1]
    }

    static func fromMinutes(_ total: Int) -> String {
        let clamped = max(0, min(24 * 60 - 1, total))
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    static func prettyTime(_ value: String) -> String {
        let minutes = toMinutes(value)
        if minutes == 0, value != "00:00" { return value }
        let hour24 = minutes / 60
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        return "\(hour12):\(String(format: "%02d", minutes % 60)) "
            + (hour24 < 12 ? "am" : "pm")
    }

    static func slotMinutes(_ slot: TimetableSlotModel) -> Int {
        max(0, toMinutes(slot.end) - toMinutes(slot.start))
    }

    static func sortSlots(
        _ slots: [TimetableSlotModel]) -> [TimetableSlotModel] {
        slots.sorted {
            $0.day != $1.day ? $0.day < $1.day
                : toMinutes($0.start) < toMinutes($1.start)
        }
    }

    /// First same-day overlap; back-to-back classes are fine.
    static func overlappingSlot(
        in slots: [TimetableSlotModel], day: Int, start: String,
        end: String, excludeId: String? = nil) -> TimetableSlotModel? {
        guard isValidTime(start), isValidTime(end) else { return nil }
        let startMinutes = toMinutes(start)
        let endMinutes = toMinutes(end)
        return slots.first {
            $0.id != excludeId && $0.day == day
                && startMinutes < toMinutes($0.end)
                && toMinutes($0.start) < endMinutes
        }
    }

    static func slotsForDay(_ slots: [TimetableSlotModel],
                            day: Int) -> [TimetableSlotModel] {
        sortSlots(slots.filter { $0.day == day })
    }

    /// The class happening now, or the next one (wraps the week).
    static func currentSlot(
        _ slots: [TimetableSlotModel], day: Int, minutes: Int)
        -> (slot: TimetableSlotModel, isNow: Bool)? {
        let today = slotsForDay(slots, day: day)
        if let now = today.first(where: {
            toMinutes($0.start) <= minutes && toMinutes($0.end) > minutes
        }) { return (now, true) }
        if let upcoming = today.first(where: {
            toMinutes($0.start) > minutes
        }) { return (upcoming, false) }
        for offset in 1...7 {
            if let first = slotsForDay(
                slots, day: (day + offset) % 7).first {
                return (first, false)
            }
        }
        return nil
    }

    static func totalHours(_ slots: [TimetableSlotModel]) -> Double {
        let minutes = slots.reduce(0) { $0 + slotMinutes($1) }
        return (Double(minutes) / 60 * 10).rounded() / 10
    }
}

// MARK: - Settings (web Settings subset, payload-preserving)

/// Account settings live in the AppState residual `settings` object.
/// Unknown web fields (themes, sidebar groups, quiz widgets...) are
/// preserved verbatim; Phase 6 edits the fields it surfaces.
/// Potato Mode and the device theme override are NEVER here:
/// DeviceLocalSettings owns them (Fred rule).
struct SettingsModel: Equatable {
    var payload: JSONValue
    init(payload: JSONValue = .object([:])) { self.payload = payload }

    private func string(_ key: String, _ fallback: String) -> String {
        payload[key]?.stringValue ?? fallback
    }
    private func bool(_ key: String, _ fallback: Bool) -> Bool {
        payload[key]?.boolValue ?? fallback
    }
    private func number(_ key: String, _ fallback: Double) -> Double {
        payload[key]?.numberValue ?? fallback
    }

    var displayName: String {
        get { string("displayName", "Scholar") }
        set { payload.set("displayName", .string(newValue)) }
    }
    var gradeLevel: String {
        get { string("gradeLevel", "") }
        set { payload.set("gradeLevel", .string(newValue)) }
    }
    var school: String {
        get { string("school", "") }
        set { payload.set("school", .string(newValue)) }
    }
    var dailyGoal: Int {
        get { max(1, Int(number("dailyGoal", 20))) }
        set { payload.set("dailyGoal", .number(Double(max(1, newValue)))) }
    }
    /// Account theme: "light" | "dark" | "system" (web ThemeMode).
    var theme: String {
        get { string("theme", "light") }
        set { payload.set("theme", .string(newValue)) }
    }
    var fontScale: Double {
        get { number("fontScale", 1) }
        set { payload.set("fontScale", .number(newValue)) }
    }
    var density: String {
        get { string("density", "cozy") }
        set { payload.set("density", .string(newValue)) }
    }
    var reducedMotion: Bool {
        get { bool("reducedMotion", false) }
        set { payload.set("reducedMotion", .bool(newValue)) }
    }
    var highContrast: Bool {
        get { bool("highContrast", false) }
        set { payload.set("highContrast", .bool(newValue)) }
    }
    var colorblindPalette: Bool {
        get { bool("colorblindPalette", false) }
        set { payload.set("colorblindPalette", .bool(newValue)) }
    }
    var focusIndicators: Bool {
        get { bool("focusIndicators", true) }
        set { payload.set("focusIndicators", .bool(newValue)) }
    }
    var timerMultiplier: Double {
        get { number("timerMultiplier", 1) }
        set { payload.set("timerMultiplier", .number(newValue)) }
    }
    var confirmBeforeExit: Bool {
        get { bool("confirmBeforeExit", true) }
        set { payload.set("confirmBeforeExit", .bool(newValue)) }
    }
    var autoReveal: Bool {
        get { bool("autoReveal", false) }
        set { payload.set("autoReveal", .bool(newValue)) }
    }
    var shuffleStudy: Bool {
        get { bool("shuffleStudy", false) }
        set { payload.set("shuffleStudy", .bool(newValue)) }
    }
    var showHints: Bool {
        get { bool("showHints", true) }
        set { payload.set("showHints", .bool(newValue)) }
    }
    var showExplanations: Bool {
        get { bool("showExplanations", true) }
        set { payload.set("showExplanations", .bool(newValue)) }
    }
    var showProgressBars: Bool {
        get { bool("showProgressBars", true) }
        set { payload.set("showProgressBars", .bool(newValue)) }
    }
    var xpEnabled: Bool {
        get { bool("xpEnabled", true) }
        set { payload.set("xpEnabled", .bool(newValue)) }
    }
    var achievementPopups: Bool {
        get { bool("achievementPopups", true) }
        set { payload.set("achievementPopups", .bool(newValue)) }
    }
}

// MARK: - Quiz result (web QuizResult, read model for gradebook)

struct QuizResultModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var deckIds: [String] { payload["deckIds"]?.stringArray ?? [] }
    var deckTitles: [String] { payload["deckTitles"]?.stringArray ?? [] }
    var answers: [AnswerRecord] {
        payload["answers"]?.decoding([AnswerRecord].self) ?? []
    }
    var durationMs: Double { payload["durationMs"]?.numberValue ?? 0 }
    var xpEarned: Int { Int(payload["xpEarned"]?.numberValue ?? 0) }
    var score: Int { Int(payload["score"]?.numberValue ?? 0) }
    var total: Int { Int(payload["total"]?.numberValue ?? 0) }
    var percentage: Double { payload["percentage"]?.numberValue ?? 0 }
    var passed: Bool { payload["passed"]?.boolValue ?? false }
    var passingScore: Double {
        payload["config"]?["passingScore"]?.numberValue ?? 70
    }
}

// MARK: - Analytics aggregation (from history + studyDays + results)

struct AnalyticsDay: Identifiable, Equatable {
    var dayKey: String
    var date: Date
    var cards: Int
    var correct: Int
    var answered: Int
    var minutes: Double
    var id: String { dayKey }
    var accuracy: Double? {
        answered > 0 ? Double(correct) / Double(answered) * 100 : nil
    }
}

enum Analytics {
    /// Per-day series for the last `rangeDays` days ending today.
    /// Cards come from progress.studyDays (web's per-day count);
    /// accuracy/time from history summaries on that local day.
    /// Capped at 90 points (UI draft 2.15).
    static func series(progress: ProgressModel,
                       history: [SessionSummaryModel],
                       rangeDays: Int,
                       now: Date = Date(),
                       calendar: Calendar = .current) -> [AnalyticsDay] {
        let range = min(max(rangeDays, 1), 90)
        var byDay: [String: (correct: Int, answered: Int, ms: Int)] = [:]
        for entry in history {
            let key = DayKey.key(
                for: Date(timeIntervalSince1970: entry.date / 1000),
                calendar: calendar)
            var bucket = byDay[key] ?? (0, 0, 0)
            bucket.correct += entry.correct
            bucket.answered += entry.answered
            bucket.ms += entry.durationMs
            byDay[key] = bucket
        }
        let today = calendar.startOfDay(for: now)
        return (0..<range).reversed().compactMap { offset in
            guard let date = calendar.date(
                byAdding: .day, value: -offset, to: today) else {
                return nil
            }
            let key = DayKey.key(for: date, calendar: calendar)
            let bucket = byDay[key] ?? (0, 0, 0)
            return AnalyticsDay(
                dayKey: key, date: date,
                cards: progress.studyDays[key] ?? bucket.answered,
                correct: bucket.correct, answered: bucket.answered,
                minutes: Double(bucket.ms) / 60_000)
        }
    }

    /// Grade mix: share of quiz results per letter-grade band.
    static func gradeMix(results: [QuizResultModel])
        -> [(grade: String, count: Int)] {
        var counts: [String: Int] = [:]
        for result in results {
            counts[Gamification.gradeFor(pct: result.percentage),
                   default: 0] += 1
        }
        return ["A+", "A", "A-", "B+", "B", "B-", "C+", "C", "D", "F"]
            .compactMap { grade in
                counts[grade].map { (grade, $0) }
            }
    }
}

// MARK: - Goals (web goals.tsx: daily goal + heat calendar)

enum Goals {
    static let presets = [5, 10, 20, 30, 50, 100]

    /// Web heatLevel: 0 none, then goal fractions.
    static func heatLevel(count: Int, goal: Int) -> Int {
        if count <= 0 { return 0 }
        if count >= goal * 2 { return 4 }
        if count >= goal { return 3 }
        if Double(count) >= Double(goal) * 0.5 { return 2 }
        return 1
    }
}

// MARK: - Gradebook (web gradebook.ts buildGradebook, ported)

struct DeckGradeRow: Identifiable, Equatable {
    var deckId: String
    var deckTitle: String
    var subject: String
    var questionCount: Int
    var masteredCount: Int
    var mastery: Double
    var attempts: Int
    var average: Double?
    var best: Double?
    var lastAttemptAt: Double?
    var lastPercentage: Double?
    var trend: Double?
    var passingScore: Double
    var id: String { deckId }
}

struct SubjectGradeRow: Identifiable, Equatable {
    var subject: String
    var deckCount: Int
    var attempts: Int
    var answered: Int
    var correct: Int
    var average: Double?
    var best: Double?
    var id: String { subject }
}

struct ConceptWeakness: Identifiable, Equatable {
    var concept: String
    var correct: Int
    var total: Int
    var accuracy: Double
    var id: String { concept }
}

struct GradebookData: Equatable {
    var attempts: Int
    var answered: Int
    var correct: Int
    var average: Double?
    var best: Double?
    var subjects: [SubjectGradeRow]
    var decks: [DeckGradeRow]
    var weakestConcepts: [ConceptWeakness]
    var dragSummary: [String]
}

enum Gradebook {
    static let defaultPassingScore = 70.0
    static let weakConceptMinAttempts = 3
    static let weakConceptLimit = 8
    static let dragSummaryLimit = 4
    static let trendRecentAttempts = 3

    private static func pct(_ correct: Int, _ total: Int) -> Double? {
        total > 0 ? (Double(correct) / Double(total) * 1000).rounded() / 10
            : nil
    }

    /// Question-weighted per-deck accuracy from answer records;
    /// trend = recent-3 attempts minus earlier; mastery =
    /// masteredIds / questions; weakest concepts need >= 3 attempts.
    /// Course assessment rollups join subject rows when course
    /// progress carries attempts (web parity); lesson checkpoint
    /// practice is excluded, exactly as web.
    static func build(decks: [DeckModel],
                      results: [QuizResultModel],
                      progress: ProgressModel,
                      courseAssessmentAttempts:
                        [(subject: String, score: Int, total: Int,
                          percentage: Double)] = []) -> GradebookData {
        let deckRows: [DeckGradeRow] = decks.map { deck in
            let mine = results.filter { $0.deckIds.contains(deck.id) }
                .sorted { $0.createdAt < $1.createdAt }
            let recentIds = Set(mine.suffix(trendRecentAttempts).map(\.id))
            var correct = 0, answered = 0
            var recentCorrect = 0, recentAnswered = 0
            var earlierCorrect = 0, earlierAnswered = 0
            for result in mine {
                for answer in result.answers
                where answer.deckId == deck.id && !answer.skipped {
                    correct += answer.correct ? 1 : 0
                    answered += 1
                    if recentIds.contains(result.id) {
                        recentCorrect += answer.correct ? 1 : 0
                        recentAnswered += 1
                    } else {
                        earlierCorrect += answer.correct ? 1 : 0
                        earlierAnswered += 1
                    }
                }
            }
            let recentAvg = pct(recentCorrect, recentAnswered)
            let earlierAvg = pct(earlierCorrect, earlierAnswered)
            return DeckGradeRow(
                deckId: deck.id, deckTitle: deck.title,
                subject: deck.subject,
                questionCount: deck.questions.count,
                masteredCount: deck.masteredIds.count,
                mastery: deck.questions.isEmpty ? 0
                    : Double(deck.masteredIds.count)
                        / Double(deck.questions.count),
                attempts: mine.count,
                average: pct(correct, answered),
                best: mine.map(\.percentage).max(),
                lastAttemptAt: mine.last?.createdAt,
                lastPercentage: mine.last?.percentage,
                trend: (recentAvg != nil && earlierAvg != nil)
                    ? ((recentAvg! - earlierAvg!) * 10).rounded() / 10 : nil,
                passingScore: mine.last?.passingScore
                    ?? defaultPassingScore)
        }

        var subjectMap: [String: SubjectGradeRow] = [:]
        func subjectRow(_ subject: String) -> SubjectGradeRow {
            subjectMap[subject] ?? SubjectGradeRow(
                subject: subject.isEmpty ? "General" : subject,
                deckCount: 0, attempts: 0, answered: 0, correct: 0,
                average: nil, best: nil)
        }
        for deck in decks {
            var row = subjectRow(deck.subject)
            row.deckCount += 1
            subjectMap[row.subject] = row
        }
        let decksById = Dictionary(
            uniqueKeysWithValues: decks.map { ($0.id, $0) })
        for result in results {
            var subjectsTouched = Set<String>()
            for answer in result.answers where !answer.skipped {
                let subject = decksById[answer.deckId]?.subject ?? ""
                var row = subjectRow(subject)
                row.answered += 1
                row.correct += answer.correct ? 1 : 0
                row.best = max(row.best ?? 0, result.percentage)
                subjectMap[row.subject] = row
                subjectsTouched.insert(row.subject)
            }
            for subject in subjectsTouched {
                subjectMap[subject]?.attempts += 1
            }
        }
        for attempt in courseAssessmentAttempts {
            var row = subjectRow(attempt.subject)
            row.attempts += 1
            row.answered += attempt.total
            row.correct += attempt.score
            row.best = max(row.best ?? 0, attempt.percentage)
            subjectMap[row.subject] = row
        }
        var subjects = Array(subjectMap.values)
        for index in subjects.indices {
            subjects[index].average = pct(subjects[index].correct,
                                          subjects[index].answered)
        }
        subjects.sort {
            ($0.average ?? -1) != ($1.average ?? -1)
                ? ($0.average ?? -1) > ($1.average ?? -1)
                : $0.subject < $1.subject
        }

        let weakest = progress.conceptStats
            .filter { $0.value.total >= weakConceptMinAttempts }
            .map { ConceptWeakness(
                concept: $0.key, correct: $0.value.correct,
                total: $0.value.total,
                accuracy: pct($0.value.correct, $0.value.total) ?? 0) }
            .sorted {
                $0.accuracy != $1.accuracy
                    ? $0.accuracy < $1.accuracy : $0.total > $1.total
            }
            .prefix(weakConceptLimit)

        let drag = deckRows
            .filter { $0.questionCount > 0 }
            .sorted { $0.mastery < $1.mastery }
            .prefix(dragSummaryLimit)
            .map { row -> String in
                let masteryPct = Int((row.mastery * 100).rounded())
                if let average = row.average {
                    return "\(row.deckTitle): \(masteryPct)% mastered, "
                        + "\(Int(average.rounded()))% average over "
                        + "\(row.attempts) attempt"
                        + (row.attempts == 1 ? "" : "s") + "."
                }
                return "\(row.deckTitle): \(masteryPct)% mastered, "
                    + "no graded attempts yet."
            }

        let totalCorrect = results.reduce(0) {
            $0 + $1.answers.filter { $0.correct && !$0.skipped }.count
        }
        let totalAnswered = results.reduce(0) {
            $0 + $1.answers.filter { !$0.skipped }.count
        }
        return GradebookData(
            attempts: results.count
                + courseAssessmentAttempts.count,
            answered: totalAnswered
                + courseAssessmentAttempts.reduce(0) { $0 + $1.total },
            correct: totalCorrect
                + courseAssessmentAttempts.reduce(0) { $0 + $1.score },
            average: pct(
                totalCorrect
                    + courseAssessmentAttempts.reduce(0) { $0 + $1.score },
                totalAnswered
                    + courseAssessmentAttempts.reduce(0) { $0 + $1.total }),
            best: (results.map(\.percentage)
                   + courseAssessmentAttempts.map(\.percentage)).max(),
            subjects: subjects, decks: deckRows,
            weakestConcepts: Array(weakest),
            dragSummary: Array(drag))
    }
}

// MARK: - Question bank (web question-bank.ts, ported)

struct BankEntry: Identifiable, Equatable {
    var question: QuestionModel
    var deckId: String
    var deckTitle: String
    var subject: String
    var suspended: Bool
    var bookmarked: Bool
    var hasNote: Bool
    var isLeech: Bool
    var id: String { "\(deckId)/\(question.id)" }
}

enum QuestionBank {
    static func build(decks: [DeckModel]) -> [BankEntry] {
        decks.flatMap { deck in
            deck.questions.map { question in
                BankEntry(
                    question: question, deckId: deck.id,
                    deckTitle: deck.title, subject: deck.subject,
                    suspended: deck.isSuspended(question.id),
                    bookmarked: deck.isBookmarked(question.id),
                    hasNote: !(deck.notes[question.id] ?? "")
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines).isEmpty,
                    isLeech: (deck.srs[question.id]?.lapses ?? 0)
                        >= SrsEngine.leechThreshold)
            }
        }
    }

    struct Filters {
        var subjects: [String] = []
        var deckIds: [String] = []
        var types: [String] = []
        var difficulties: [String] = []
        var search: String = ""
        /// Native hub states (UI draft 2.15): bookmarked / suspended /
        /// leech / has note. Web filterBank drops suspended entirely;
        /// the native bank keeps them visible ONLY when the suspended
        /// state filter is explicitly on, so a paused card is never
        /// silently drawn (disclosed deviation, docs/phase6).
        var state: String? = nil
    }

    static func filter(_ entries: [BankEntry],
                       filters: Filters) -> [BankEntry] {
        let needle = filters.search
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return entries.filter { entry in
            if entry.suspended, filters.state != "suspended" {
                return false
            }
            if !filters.subjects.isEmpty,
               !filters.subjects.contains(entry.subject) { return false }
            if !filters.deckIds.isEmpty,
               !filters.deckIds.contains(entry.deckId) { return false }
            if !filters.types.isEmpty,
               !filters.types.contains(entry.question.typeRaw) {
                return false
            }
            if !filters.difficulties.isEmpty,
               !filters.difficulties.contains(entry.question.difficulty) {
                return false
            }
            switch filters.state {
            case "bookmarked": if !entry.bookmarked { return false }
            case "suspended": if !entry.suspended { return false }
            case "leech": if !entry.isLeech { return false }
            case "note": if !entry.hasNote { return false }
            default: break
            }
            if !needle.isEmpty {
                let haystack = ([entry.question.prompt,
                                 entry.question.answer,
                                 entry.question.concept ?? ""]
                                + entry.question.tags)
                    .joined(separator: " ").lowercased()
                if !haystack.contains(needle) { return false }
            }
            return true
        }
    }
}
