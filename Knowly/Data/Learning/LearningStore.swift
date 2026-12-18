import Combine
import Foundation

/// Phase 3 store: real deck persistence over the Phase 2 payload
/// repositories. Every mutation edits the deck payload and saves it back
/// (unknown fields preserved); SRS/bookmarks/notes/suspended live inside
/// the deck payload exactly as on web. Saved quiz sessions + SRS config
/// live in the AppState residual (LibraryStateEntity), web key names.
@MainActor
final class LearningStore: ObservableObject {
    @Published private(set) var decks: [DeckModel] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published var errorMessage: String?
    @Published private(set) var srsConfig = SrsConfig.defaults
    @Published private(set) var savedQuizzes: [SavedQuizSession] = []

    private let store: CoreDataLibraryStore
    private var libraryState: JSONValue = .object([:])

    init(store: CoreDataLibraryStore) {
        self.store = store
    }

    nonisolated static var nowMs: Double { Date().timeIntervalSince1970 * 1000 }

    func deck(id: String) -> DeckModel? { decks.first { $0.id == id } }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await load()
    }

    func load() async {
        isLoading = true
        defer { isLoading = false; hasLoaded = true }
        do {
            let records = try await store.decks()
            decks = records.map { DeckModel(payload: $0.payload, sortIndex: $0.sortIndex) }
            libraryState = try await store.libraryState()
            srsConfig = SrsConfig(from: libraryState["settings"]?["srs"])
            savedQuizzes = (libraryState["savedQuizSessions"]?.arrayValue ?? [])
                .compactMap(SavedQuizSession.init(payload:))
            if decks.isEmpty,
               ProcessInfo.processInfo.arguments.contains("-knowly-seed-phase3") {
                try await seedDemoDeck()
            }
        } catch {
            errorMessage = "Your study data couldn't be read. Nothing was changed."
        }
    }

    // MARK: Deck CRUD

    private func persist(_ deck: DeckModel) async {
        if let index = decks.firstIndex(where: { $0.id == deck.id }) {
            decks[index] = deck
        } else {
            decks.append(deck)
        }
        do {
            try await store.saveDeck(EntityRecord(
                id: deck.id, title: deck.title, sortIndex: deck.sortIndex,
                payload: deck.payload))
        } catch {
            errorMessage = "This deck couldn't be saved. Your edits are still here. Try again."
        }
    }

    @discardableResult
    func createDeck(title: String, subject: String, tags: [String]) async -> DeckModel {
        var deck = DeckModel.new(title: title, subject: subject, tags: tags,
                                 now: Self.nowMs)
        deck.sortIndex = (decks.map(\.sortIndex).max() ?? -1) + 1
        await persist(deck)
        return deck
    }

    func updateDeck(id: String, title: String, subject: String,
                    description: String?, tags: [String]) async {
        guard var deck = deck(id: id) else { return }
        deck.set("title", .string(title))
        deck.set("subject", .string(subject))
        deck.set("description",
                 (description?.isEmpty == false) ? .string(description!) : nil)
        deck.set("tags", .strings(tags))
        await persist(deck)
    }

    func duplicateDeck(id: String) async {
        guard var copy = deck(id: id) else { return }
        copy.set("id", .string(UUID().uuidString))
        copy.set("title", .string("\(copy.title) copy"))
        copy.set("createdAt", .number(Self.nowMs))
        copy.sortIndex = (decks.map(\.sortIndex).max() ?? -1) + 1
        await persist(copy)
    }

    func deleteDeck(id: String) async {
        decks.removeAll { $0.id == id }
        savedQuizzes.removeAll { $0.deckIds.contains(id) }
        do {
            try await store.deleteDeck(id: id)
            try await persistLibraryState()
        } catch {
            errorMessage = "This deck couldn't be deleted. Try again."
        }
    }

    func toggleFavorite(deckID: String) async {
        guard var deck = deck(id: deckID) else { return }
        deck.set("favorite", .bool(!deck.favorite))
        await persist(deck)
    }

    // MARK: Question CRUD + per-card state

    func upsertQuestion(deckID: String, question: QuestionModel,
                        bookmarked: Bool, note: String, suspended: Bool) async {
        guard var deck = deck(id: deckID) else { return }
        var questions = deck.questions
        if let index = questions.firstIndex(where: { $0.id == question.id }) {
            questions[index] = question
        } else {
            questions.append(question)
        }
        deck.setQuestions(questions)
        var bookmarks = deck.bookmarks
        if bookmarked, !bookmarks.contains(question.id) { bookmarks.append(question.id) }
        if !bookmarked { bookmarks.removeAll { $0 == question.id } }
        deck.set("bookmarks", .strings(bookmarks))
        var notes = deck.notes
        if note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            notes[question.id] = nil
        } else {
            notes[question.id] = note
        }
        deck.set("notes", .object(notes.mapValues(JSONValue.string)))
        var suspendedIds = deck.suspended
        if suspended, !suspendedIds.contains(question.id) {
            suspendedIds.append(question.id)
        }
        if !suspended { suspendedIds.removeAll { $0 == question.id } }
        deck.set("suspended", suspendedIds.isEmpty ? nil : .strings(suspendedIds))
        await persist(deck)
    }

    func deleteQuestion(deckID: String, questionID: String) async {
        guard var deck = deck(id: deckID) else { return }
        deck.setQuestions(deck.questions.filter { $0.id != questionID })
        deck.set("bookmarks", .strings(deck.bookmarks.filter { $0 != questionID }))
        var notes = deck.notes
        notes[questionID] = nil
        deck.set("notes", .object(notes.mapValues(JSONValue.string)))
        let suspended = deck.suspended.filter { $0 != questionID }
        deck.set("suspended", suspended.isEmpty ? nil : .strings(suspended))
        deck.set("masteredIds",
                 .strings(deck.masteredIds.filter { $0 != questionID }))
        deck.removeSrsCard(for: questionID)
        await persist(deck)
    }

    func toggleBookmark(deckID: String, questionID: String) async {
        guard var deck = deck(id: deckID) else { return }
        var bookmarks = deck.bookmarks
        if bookmarks.contains(questionID) {
            bookmarks.removeAll { $0 == questionID }
        } else {
            bookmarks.append(questionID)
        }
        deck.set("bookmarks", .strings(bookmarks))
        await persist(deck)
    }

    func setNote(deckID: String, questionID: String, note: String) async {
        guard var deck = deck(id: deckID) else { return }
        var notes = deck.notes
        if note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            notes[questionID] = nil
        } else {
            notes[questionID] = note
        }
        deck.set("notes", .object(notes.mapValues(JSONValue.string)))
        await persist(deck)
    }

    func setSuspended(deckID: String, questionID: String, suspended: Bool) async {
        guard var deck = deck(id: deckID) else { return }
        var ids = deck.suspended
        if suspended, !ids.contains(questionID) { ids.append(questionID) }
        if !suspended { ids.removeAll { $0 == questionID } }
        deck.set("suspended", ids.isEmpty ? nil : .strings(ids))
        await persist(deck)
    }

    func suspendAll(deckID: String, questionIDs: [String]) async {
        guard var deck = deck(id: deckID) else { return }
        deck.set("suspended",
                 .strings(Array(Set(deck.suspended + questionIDs)).sorted()))
        await persist(deck)
    }

    // MARK: SRS grading

    @discardableResult
    func grade(deckID: String, questionID: String, grade: SRSGrade,
               now: Double = LearningStore.nowMs) async -> SrsCard? {
        guard var deck = deck(id: deckID) else { return nil }
        let card = SrsEngine.schedule(card: deck.srs[questionID], grade: grade,
                                      now: now, config: srsConfig)
        deck.setSrsCard(card, for: questionID)
        if grade == .good || grade == .easy,
           !deck.masteredIds.contains(questionID) {
            deck.set("masteredIds", .strings(deck.masteredIds + [questionID]))
        }
        deck.set("lastStudiedAt", .number(now))
        if var path = deck.learningPath {
            path = LearningPaths.applyAnswer(
                path: path, questionID: questionID,
                correct: grade != .again, now: now)
            deck.set("learningPath", .encoding(path))
        }
        await persist(deck)
        return card
    }

    @discardableResult
    func amendGrade(deckID: String, questionID: String, previous: SRSGrade,
                    new: SRSGrade, now: Double = LearningStore.nowMs) async -> SrsCard? {
        guard var deck = deck(id: deckID), let existing = deck.srs[questionID]
        else { return nil }
        let card = SrsEngine.amendGrade(card: existing, previousGrade: previous,
                                        newGrade: new, now: now, config: srsConfig)
        deck.setSrsCard(card, for: questionID)
        if new != .again, !deck.masteredIds.contains(questionID) {
            deck.set("masteredIds", .strings(deck.masteredIds + [questionID]))
        }
        deck.set("lastStudiedAt", .number(now))
        await persist(deck)
        return card
    }

    /// Quiz/exam outcome -> SRS (web quiz-engine: skips leave card untouched).
    func recordQuizOutcome(deckID: String, question: QuestionModel,
                           correct: Bool?, timeMs: Double, hintUsed: Bool,
                           retryPreviousGrade: SRSGrade? = nil) async {
        guard let grade = SrsEngine.gradeFromOutcome(
            correct: correct, timeMs: timeMs, type: question.type,
            hintUsed: hintUsed) else { return }
        if let retryPreviousGrade, grade != .again {
            await amendGrade(deckID: deckID, questionID: question.id,
                             previous: retryPreviousGrade, new: grade)
        } else {
            await self.grade(deckID: deckID, questionID: question.id, grade: grade)
        }
    }

    // MARK: Learning path

    func generateLearningPath(deckID: String) async {
        guard var deck = deck(id: deckID) else { return }
        let path = LearningPaths.buildAutoPath(deck: deck, now: Self.nowMs)
        deck.set("learningPath", .encoding(path))
        await persist(deck)
    }

    func removeLearningPath(deckID: String) async {
        guard var deck = deck(id: deckID) else { return }
        deck.set("learningPath", nil)
        await persist(deck)
    }

    func markStageStarted(deckID: String, stageID: String) async {
        guard var deck = deck(id: deckID), let path = deck.learningPath else { return }
        deck.set("learningPath", .encoding(LearningPaths.markStageStarted(
            path: path, stageId: stageID, now: Self.nowMs)))
        await persist(deck)
    }

    // MARK: Library state (saved quizzes, results, SRS config)

    private func persistLibraryState() async throws {
        // Overlay only Phase 3 keys on the fresh residual so Phase 4
        // course/module progress + highlights are never clobbered by a
        // stale in-memory copy (and vice versa in CourseStore).
        var residual = try await store.libraryState()
        residual.set("savedQuizSessions",
                     .array(savedQuizzes.map(\.payload)))
        // Phase 6: settings/results/progress belong to
        // ProductivityStore; only the SRS config inside settings is
        // ours, merged into the FRESH settings object so a stale
        // copy can never clobber Phase 6 edits.
        var settings = residual["settings"] ?? .object([:])
        settings.set("srs", .encoding(srsConfig))
        residual.set("settings", settings)
        libraryState = residual
        try await store.saveLibraryState(residual)
    }

    func saveSavedQuiz(_ session: SavedQuizSession) async {
        if let index = savedQuizzes.firstIndex(where: { $0.id == session.id }) {
            savedQuizzes[index] = session
        } else {
            savedQuizzes.append(session)
        }
        do { try await persistLibraryState() } catch {
            errorMessage = "This quiz couldn't be saved for resume. Keep studying; answers so far are on screen."
        }
    }

    func discardSavedQuiz(id: String) async {
        savedQuizzes.removeAll { $0.id == id }
        try? await persistLibraryState()
    }

    func finishQuiz(sessionID: String, result: JSONValue) async {
        savedQuizzes.removeAll { $0.id == sessionID }
        do {
            // Web key is `results` (newest first, cap 50); Phase 3
            // wrote `quizResults`. Write both, deduped by id.
            var residual = try await store.libraryState()
            var seen = Set<String>()
            var results = ([result]
                           + (residual["results"]?.arrayValue ?? [])
                           + (residual["quizResults"]?.arrayValue ?? []))
                .filter {
                    seen.insert($0["id"]?.stringValue ?? "").inserted
                }
            results = Array(results.prefix(Gamification.resultsLimit))
            residual.set("results", .array(results))
            residual.set("quizResults", .array(results))
            residual.set("savedQuizSessions",
                         .array(savedQuizzes.map(\.payload)))
            libraryState = residual
            try await store.saveLibraryState(residual)
        } catch {
            errorMessage = "Your quiz result couldn't be saved to history."
        }
    }

    // MARK: Deck import (Prompt Forge / bulk, Phase 6)

    struct DeckImportOutcome {
        var errors: [String] = []
        var warnings: [String] = []
        var deck: DeckModel?
        var ok: Bool { errors.isEmpty }
    }

    /// Validate + import a deck (or bare question pack) from pasted
    /// or file JSON. Fresh deck/question ids on every import, so
    /// re-importing never overwrites the original (web bulk rule).
    /// A learning path is generated when the JSON carries none.
    func importDeck(json: String) async -> DeckImportOutcome {
        var outcome = DeckImportOutcome()
        let validation = SchemaValidation.validateDeckJSON(json)
        outcome.errors = validation.errors
        outcome.warnings = validation.warnings
        guard validation.ok,
              let parsed = try? JSONValue.parse(Data(json.utf8))
        else { return outcome }
        var data = parsed["deck"] ?? parsed
        if let array = data.arrayValue {
            data = .object(["title": .string("Imported Deck"),
                            "subject": .string("General"),
                            "questions": .array(array)])
        }
        var buildOutcome = CourseStore.ImportOutcome()
        guard let questions = CourseStore.buildQuestions(
            data["questions"]?.arrayValue ?? [], label: "questions",
            outcome: &buildOutcome) else {
            outcome.errors = buildOutcome.errors
            outcome.warnings += buildOutcome.warnings
            return outcome
        }
        outcome.warnings += buildOutcome.warnings
        let now = Self.nowMs
        var deck = DeckModel.new(
            title: data["title"]?.stringValue ?? "Imported Deck",
            subject: data["subject"]?.stringValue ?? "General",
            tags: data["tags"]?.stringArray ?? [], now: now)
        if let description = data["description"]?.stringValue {
            deck.set("description", .string(description))
        }
        if let color = CourseStore.safeColor(
            data["color"]?.stringValue) {
            deck.set("color", .string(color))
        }
        // Fresh question ids: imported copies never collide with
        // the source deck's SRS/bookmarks.
        let freshQuestions = questions.map { question -> JSONValue in
            var copy = question
            copy.set("id", .string(UUID().uuidString))
            return copy
        }
        deck.set("questions", .array(freshQuestions))
        deck.sortIndex = (decks.map(\.sortIndex).max() ?? -1) + 1
        await persist(deck)
        if data["learningPath"] == nil {
            await generateLearningPath(deckID: deck.id)
        }
        outcome.deck = self.deck(id: deck.id)
        return outcome
    }

    func setDailyNewCardCap(_ cap: Int) async {
        srsConfig.dailyNewCardCap = SrsEngine.clampDailyNewCardCap(Double(cap))
        var settings = libraryState["settings"] ?? .object([:])
        settings.set("srs", .encoding(srsConfig))
        libraryState.set("settings", settings)
        do { try await persistLibraryState() } catch {
            errorMessage = "That setting couldn't be saved."
        }
    }

    // MARK: Demo seed (UI-test launch argument only; labelled demo data)

    private func seedDemoDeck() async throws {
        let now = Self.nowMs
        var deck = DeckModel.new(title: "Biology 101 (demo seed)",
                                 subject: "Biology", tags: ["Biology", "Cells"],
                                 now: now - 86_400_000)
        deck.set("favorite", .bool(true))
        deck.set("description",
                 .string("Demo seed for screenshots: all nine question types."))
        func question(_ id: String, _ type: QuestionType, _ prompt: String,
                      _ answer: String, concept: String,
                      extra: [String: JSONValue] = [:]) -> QuestionModel {
            var payload: [String: JSONValue] = [
                "id": .string(id), "type": .string(type.rawValue),
                "question": .string(prompt), "answer": .string(answer),
                "difficulty": .string("medium"), "concept": .string(concept),
                "explanation": .string("Demo explanation for \(concept)."),
            ]
            for (key, value) in extra { payload[key] = value }
            return QuestionModel(payload: .object(payload))
        }
        let questions = [
            question("seed-flash", .flashcard,
                     "What organelle produces most of a cell's ATP?",
                     "Mitochondrion", concept: "Cells"),
            question("seed-mc", .multipleChoice,
                     "Which organelle controls what enters and leaves the cell?",
                     "Cell membrane", concept: "Cells",
                     extra: ["options": .strings(
                        ["Cell membrane", "Nucleus", "Ribosome", "Vacuole"])]),
            question("seed-ms", .multipleSelect,
                     "Select every organelle found in plant cells.",
                     "[\"Chloroplast\",\"Cell wall\"]", concept: "Cells",
                     extra: ["options": .strings(
                                ["Chloroplast", "Cell wall", "Centriole"]),
                             "correctOptions": .strings(
                                ["Chloroplast", "Cell wall"])]),
            question("seed-tf", .trueFalse,
                     "Mitochondria have their own DNA.", "True",
                     concept: "Cells"),
            question("seed-fill", .fillBlank,
                     "The powerhouse of the cell is the ___.",
                     "mitochondrion", concept: "Cells"),
            question("seed-short", .shortAnswer,
                     "Name the process plants use to make glucose.",
                     "photosynthesis", concept: "Energy"),
            question("seed-order", .ordering,
                     "Order the phases of mitosis.",
                     "Prophase | Metaphase | Anaphase | Telophase",
                     concept: "Division",
                     extra: ["items": .strings(
                        ["Prophase", "Metaphase", "Anaphase", "Telophase"])]),
            question("seed-match", .matching,
                     "Match each organelle to its job.",
                     "Nucleus => Controls the cell | Ribosome => Builds proteins",
                     concept: "Cells",
                     extra: ["pairs": .array([
                        .object(["left": .string("Nucleus"),
                                 "right": .string("Controls the cell")]),
                        .object(["left": .string("Ribosome"),
                                 "right": .string("Builds proteins")]),
                     ])]),
            question("seed-bank", .wordBank,
                     "Plants take in ___ and release ___.",
                     "carbon dioxide | oxygen", concept: "Energy",
                     extra: ["blanks": .strings(["carbon dioxide", "oxygen"]),
                             "wordBank": .strings(
                                ["carbon dioxide", "oxygen", "nitrogen"])]),
        ]
        deck.setQuestions(questions)
        deck.set("bookmarks", .strings(["seed-flash"]))
        deck.set("notes", .object(["seed-flash": .string("Demo note: draw it.")]))
        // One overdue review, one leech, rest new: Review tab has real counts.
        deck.setSrsCard(SrsCard(ease: 2.5, interval: 3, due: now - 86_400_000,
                                reps: 2, lapses: 0, lastReviewed: now - 4 * 86_400_000,
                                streak: 2), for: "seed-mc")
        deck.setSrsCard(SrsCard(ease: 1.9, interval: 0, due: now - 3_600_000,
                                reps: 6, lapses: 3, lastReviewed: now - 86_400_000,
                                streak: 0), for: "seed-order")
        deck.sortIndex = 0
        await persist(deck)
        await generateLearningPath(deckID: deck.id)
    }
}
