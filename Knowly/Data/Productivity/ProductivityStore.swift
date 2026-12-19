import Combine
import Foundation

/// Phase 6 store: progress/history/journal/timetable/settings over
/// the AppState residual (LibraryStateEntity), web key names
/// (`progress`, `history`, `results`, `journal`, `timetable`,
/// `settings`, `templates`). Every persist overlays ONLY Phase 6
/// keys on the fresh residual, so Phase 3 saved quizzes and Phase 4
/// course/module progress are never clobbered by a stale copy
/// (same discipline as LearningStore/CourseStore).
///
/// Phase 3 wrote quiz results with `xpEarned: 0` and never touched
/// `progress` (docs/phase3). On first Phase 6 load, if progress is
/// empty but results/history exist, totals are backfilled ONCE from
/// those records: XP is replayed from the stored answer records
/// with the web combo formula (not invented), studyDays/streak are
/// rebuilt from history dates. `backfilledPhase3` tells the UI to
/// say so plainly. If progress already has data, nothing is touched.
@MainActor
final class ProductivityStore: ObservableObject {
    @Published private(set) var progress = ProgressModel()
    @Published private(set) var history: [SessionSummaryModel] = []
    @Published private(set) var results: [QuizResultModel] = []
    @Published private(set) var journal: [JournalEntryModel] = []
    @Published private(set) var timetable: [TimetableSlotModel] = []
    @Published private(set) var settings = SettingsModel()
    @Published private(set) var templates: [JSONValue] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var backfilledPhase3 = false
    @Published var errorMessage: String?

    private let store: CoreDataLibraryStore

    init(store: CoreDataLibraryStore) { self.store = store }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await load()
    }

    func load() async {
        isLoading = true
        defer { isLoading = false; hasLoaded = true }
        do {
            let residual = try await store.libraryState()
            progress = ProgressModel(
                payload: residual["progress"] ?? .object([:]))
            history = (residual["history"]?.arrayValue ?? [])
                .map(SessionSummaryModel.init(payload:))
            // Web key is `results`; Phase 3 wrote `quizResults`.
            // Read both, dedupe by id, newest first.
            var seen = Set<String>()
            results = ((residual["results"]?.arrayValue ?? [])
                       + (residual["quizResults"]?.arrayValue ?? []))
                .map(QuizResultModel.init(payload:))
                .filter { seen.insert($0.id).inserted }
                .sorted { $0.createdAt > $1.createdAt }
            journal = (residual["journal"]?.arrayValue ?? [])
                .map(JournalEntryModel.init(payload:))
                .sorted { $0.createdAt > $1.createdAt }
            timetable = Timetable.sortSlots(
                (residual["timetable"]?.arrayValue ?? [])
                    .map(TimetableSlotModel.init(payload:)))
            settings = SettingsModel(
                payload: residual["settings"] ?? .object([:]))
            templates = residual["templates"]?.arrayValue ?? []
            if progress.isEmpty, !results.isEmpty || !history.isEmpty {
                backfillFromPhase3()
                if backfilledPhase3 { await persist() }
            }
        } catch {
            errorMessage = "Your progress couldn't be read. "
                + "Nothing was changed."
        }
    }

    /// One-time honest backfill (see type doc). Pure derivation from
    /// stored records; results keep their stored xpEarned untouched
    /// in the residual — only the progress totals are rebuilt.
    private func backfillFromPhase3() {
        var next = ProgressModel()
        var days: [String: Int] = [:]
        for result in results {
            let answers = result.answers
            let answered = answers.filter { !$0.skipped }
            let xp = result.xpEarned > 0 ? result.xpEarned
                : Gamification.xpForAnswers(answers)
            next.xp += xp
            next.lifetimeXp += xp
            next.totalAnswered += answered.count
            next.totalCorrect += answered.filter(\.correct).count
            next.totalSkipped += answers.filter(\.skipped).count
            next.studyTimeMs += Int(result.durationMs)
            next.quizzesCompleted += 1
            if !answered.isEmpty,
               answered.allSatisfy(\.correct) {
                next.perfectQuizzes += 1
            }
            next.bestAccuracy = max(next.bestAccuracy, result.percentage)
            next.bestCombo = max(
                next.bestCombo, Gamification.bestCombo(of: answers))
            var concepts = next.conceptStats
            for answer in answered {
                guard let concept = answer.concept, !concept.isEmpty
                else { continue }
                let previous = concepts[concept] ?? (0, 0)
                concepts[concept] = (
                    previous.correct + (answer.correct ? 1 : 0),
                    previous.total + 1)
            }
            next.conceptStats = concepts
            let key = DayKey.key(for: Date(
                timeIntervalSince1970: result.createdAt / 1000))
            days[key, default: 0] += answered.count
        }
        // History entries with no matching result (study sessions)
        // still count toward studyDays/time; quiz history would
        // double-count results, so only study-mode entries add.
        for entry in history where entry.mode == "study" {
            next.studyTimeMs += entry.durationMs
            let key = DayKey.key(for: Date(
                timeIntervalSince1970: entry.date / 1000))
            days[key, default: 0] += entry.answered
        }
        next.totalIncorrect = next.totalAnswered - next.totalCorrect
        next.studyDays = days
        let daySet = Set(days.keys)
        next.longestStreak = DayKey.longestRun(in: daySet)
        if let last = days.keys.max() {
            next.lastStudyDay = last
            // Current streak only if the last study day is today or
            // yesterday; an old run is longestStreak, not current.
            let today = DayKey.key(for: Date())
            let yesterday = DayKey.key(for: Date()
                .addingTimeInterval(-86_400))
            next.streak = (last == today || last == yesterday)
                ? DayKey.runEnding(at: last, in: daySet) : 0
        }
        guard !next.isEmpty else { return }
        progress = next
        backfilledPhase3 = true
    }

    private func persist() async {
        do {
            var residual = try await store.libraryState()
            residual.set("progress", progress.payload)
            residual.set("history",
                         .array(history.map(\.payload)))
            residual.set("results",
                         .array(results.map(\.payload)))
            // Keep the Phase 3 key in step so older builds and the
            // Phase 3 reader see the same results.
            residual.set("quizResults",
                         .array(results.map(\.payload)))
            residual.set("journal",
                         .array(journal.map(\.payload)))
            residual.set("timetable",
                         .array(Timetable.sortSlots(timetable)
                            .map(\.payload)))
            var settingsPayload = settings.payload
            // Potato is device-local: never persist it in AppState
            // (the repository also strips it; belt and braces).
            settingsPayload.set("potatoMode", nil)
            residual.set("settings", settingsPayload)
            residual.set("templates", .array(templates))
            try await store.saveLibraryState(residual)
        } catch {
            errorMessage = "That couldn't be saved. "
                + "Your library is unchanged; try again."
        }
    }

    // MARK: Session recording (web recordSession)

    func recordSession(_ input: SessionRecordInput,
                       decks: [DeckModel]) async {
        let recorded = SessionRecorder.record(
            progress: progress, input: input, decks: decks)
        progress = recorded.progress
        history = Array(([recorded.summary] + history)
            .prefix(Gamification.historyLimit))
        await persist()
    }

    func awardXpOnly(_ xp: Int, decks: [DeckModel]) async {
        progress = SessionRecorder.awardXpOnly(
            progress: progress, xp: xp, decks: decks)
        await persist()
    }

    /// Flush achievements after deck changes (web flush on addDeck /
    /// addQuestions: first-deck, deck-master).
    func flushAchievements(decks: [DeckModel]) async {
        let flushed = Gamification.flushAchievements(progress,
                                                     decks: decks)
        guard flushed != progress else { return }
        progress = flushed
        await persist()
    }

    func addResult(_ result: QuizResultModel) async {
        results = Array(([result] + results.filter { $0.id != result.id })
            .prefix(Gamification.resultsLimit))
        await persist()
    }

    // MARK: Journal

    func addJournalEntry(title: String, body: String,
                         mood: JournalMood, tags: [String]) async {
        let entry = JournalEntryModel.new(
            title: title.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
                ? "Untitled entry" : title,
            body: body, mood: mood, tags: tags,
            now: LearningStore.nowMs)
        journal.insert(entry, at: 0)
        await persist()
    }

    func updateJournalEntry(id: String, title: String, body: String,
                            mood: JournalMood,
                            tags: [String]) async {
        guard let index = journal.firstIndex(where: { $0.id == id })
        else { return }
        journal[index].update(
            title: title.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
                ? "Untitled entry" : title,
            body: body, mood: mood, tags: tags,
            now: LearningStore.nowMs)
        await persist()
    }

    func deleteJournalEntry(id: String) async {
        journal.removeAll { $0.id == id }
        await persist()
    }

    // MARK: Timetable

    /// Returns an overlap warning instead of saving when the slot
    /// clashes (web findOverlappingSlot guard).
    @discardableResult
    func saveSlot(_ slot: TimetableSlotModel) async -> String? {
        if let clash = Timetable.overlappingSlot(
            in: timetable, day: slot.day, start: slot.start,
            end: slot.end, excludeId: slot.id) {
            return "That overlaps \(clash.title) "
                + "(\(Timetable.prettyTime(clash.start))–"
                + "\(Timetable.prettyTime(clash.end)))."
        }
        if !Timetable.isValidTime(slot.start)
            || !Timetable.isValidTime(slot.end)
            || Timetable.toMinutes(slot.end)
                <= Timetable.toMinutes(slot.start) {
            return "End time must be after start time."
        }
        if let index = timetable.firstIndex(where: { $0.id == slot.id }) {
            timetable[index] = slot
        } else {
            timetable.append(slot)
        }
        timetable = Timetable.sortSlots(timetable)
        await persist()
        return nil
    }

    func deleteSlot(id: String) async {
        timetable.removeAll { $0.id == id }
        await persist()
    }

    // MARK: Settings / goals

    func updateSettings(_ mutate: (inout SettingsModel) -> Void) async {
        mutate(&settings)
        await persist()
    }

    func setDailyGoal(_ goal: Int) async {
        settings.dailyGoal = goal
        await persist()
    }

    var todayCount: Int {
        progress.studyDays[DayKey.key(for: Date())] ?? 0
    }

    // MARK: Prompt templates (web PromptTemplate {id,name,body})

    func saveTemplate(name: String, body: String) async {
        templates.append(.object([
            "id": .string(UUID().uuidString),
            "name": .string(name), "body": .string(body),
        ]))
        await persist()
    }

    func deleteTemplate(id: String) async {
        templates.removeAll { $0["id"]?.stringValue == id }
        await persist()
    }

    // MARK: Demo seed (UI-test launch argument only; labelled)

    func seedDemoIfRequested(decks: [DeckModel]) async {
        guard ProcessInfo.processInfo.arguments
                .contains("-knowly-seed-phase6"),
              journal.isEmpty, timetable.isEmpty else { return }
        let now = LearningStore.nowMs
        var demo = ProgressModel()
        demo.xp = 340
        demo.lifetimeXp = 340
        demo.totalAnswered = 128
        demo.totalCorrect = 109
        demo.totalIncorrect = 19
        demo.studyTimeMs = 3_600_000
        demo.streak = 4
        demo.longestStreak = 7
        demo.lastStudyDay = DayKey.key(for: Date())
        var days: [String: Int] = [:]
        for offset in 0..<14 {
            let date = Date().addingTimeInterval(
                -Double(offset) * 86_400)
            days[DayKey.key(for: date)] = [24, 18, 30, 12, 0, 22, 26,
                                           16, 20, 0, 14, 28, 10, 18][offset]
        }
        demo.studyDays = days
        demo.quizzesCompleted = 6
        demo.perfectQuizzes = 1
        demo.bestAccuracy = 100
        demo.bestCombo = 11
        demo.conceptStats = [
            "Cells": (42, 48), "Energy": (18, 30), "Division": (9, 20),
        ]
        progress = Gamification.flushAchievements(demo, decks: decks)
        history = [
            SessionSummaryModel(payload: .object([
                "id": .string("seed-history-1"),
                "date": .number(now - 3_600_000),
                "mode": .string("quiz"),
                "deckTitles": .strings(["Biology 101 (demo seed)"]),
                "answered": .number(20), "correct": .number(17),
                "skipped": .number(0), "durationMs": .number(600_000),
                "xpEarned": .number(148), "percentage": .number(85),
            ])),
            SessionSummaryModel(payload: .object([
                "id": .string("seed-history-2"),
                "date": .number(now - 86_400_000),
                "mode": .string("study"),
                "deckTitles": .strings(["Biology 101 (demo seed)"]),
                "answered": .number(24), "correct": .number(20),
                "skipped": .number(1), "durationMs": .number(900_000),
                "xpEarned": .number(120), "percentage": .number(83),
            ])),
        ]
        journal = [JournalEntryModel.new(
            title: "Cells review (demo seed)",
            body: "Demo journal entry for screenshots. "
                + "Mitochondria finally clicked.",
            mood: .good, tags: ["Biology"], now: now - 3_600_000)]
        timetable = [
            TimetableSlotModel.new(
                day: Timetable.mondayIndex(for: Date()),
                start: "09:00", end: "10:00",
                title: "Biology (demo seed)", subject: "Biology",
                room: "Lab 2", teacher: nil),
            TimetableSlotModel.new(
                day: (Timetable.mondayIndex(for: Date()) + 1) % 7,
                start: "13:00", end: "14:30",
                title: "Chemistry (demo seed)", subject: "Chemistry",
                room: nil, teacher: nil),
        ]
        await persist()
    }
}
