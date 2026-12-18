import XCTest
@testable import Knowly

/// Phase 3 golden tests: expected values captured from the web
/// implementation (srs.ts / answers.ts / interactive.ts / cram.tsx),
/// not re-derived from the Swift port.
final class Phase3GoldenTests: XCTestCase {
    private let now: Double = 1_700_000_000_000
    private var day: Double { SrsEngine.dayMs }

    private func deck(id: String = "d1", questions: [QuestionModel],
                      srs: [String: SrsCard] = [:],
                      suspended: [String] = []) -> DeckModel {
        var deck = DeckModel.new(title: "Deck \(id)", subject: "Bio",
                                 tags: [], now: now)
        deck.set("id", .string(id))
        deck.setQuestions(questions)
        for (questionID, card) in srs { deck.setSrsCard(card, for: questionID) }
        if !suspended.isEmpty { deck.set("suspended", .strings(suspended)) }
        return deck
    }

    private func question(_ id: String, _ type: QuestionType,
                          answer: String = "a",
                          extra: [String: JSONValue] = [:]) -> QuestionModel {
        var payload: [String: JSONValue] = [
            "id": .string(id), "type": .string(type.rawValue),
            "question": .string("Q \(id)"), "answer": .string(answer),
            "difficulty": .string("medium"),
        ]
        for (key, value) in extra { payload[key] = value }
        return QuestionModel(payload: .object(payload))
    }

    // MARK: SRS scheduling

    func testNewCardAndStages() {
        let card = SrsEngine.newCard(now: now)
        XCTAssertEqual(card.ease, 2.5)
        XCTAssertEqual(card.interval, 0)
        XCTAssertEqual(card.due, now)
        XCTAssertEqual(SrsEngine.stage(card: nil), .new)
        XCTAssertEqual(SrsEngine.stage(card: card), .new)
        var learning = card; learning.reps = 1
        XCTAssertEqual(SrsEngine.stage(card: learning), .learning)
        learning.interval = 5
        XCTAssertEqual(SrsEngine.stage(card: learning), .young)
        learning.interval = 21
        XCTAssertEqual(SrsEngine.stage(card: learning), .mature)
        XCTAssertTrue(SrsEngine.isDue(card: nil, now: now))
    }

    func testFirstGrades() {
        let good = SrsEngine.schedule(card: nil, grade: .good, now: now)
        XCTAssertEqual(good.interval, 1)
        XCTAssertEqual(good.due, now + day)
        XCTAssertEqual(good.ease, 2.5)
        XCTAssertEqual(good.reps, 1)
        XCTAssertEqual(good.streak, 1)

        let easy = SrsEngine.schedule(card: nil, grade: .easy, now: now)
        XCTAssertEqual(easy.interval, 3)
        XCTAssertEqual(easy.ease, 2.62, accuracy: 0.001)

        let hard = SrsEngine.schedule(card: nil, grade: .hard, now: now)
        XCTAssertEqual(hard.interval, 1)
        XCTAssertEqual(hard.ease, 2.35, accuracy: 0.001)

        let again = SrsEngine.schedule(card: nil, grade: .again, now: now)
        XCTAssertEqual(again.interval, 0)
        XCTAssertEqual(again.due, now + 10 * 60_000)
        XCTAssertEqual(again.ease, 2.3, accuracy: 0.001)
        XCTAssertEqual(again.lapses, 1)
        XCTAssertEqual(again.streak, 0)
    }

    func testIntervalGrowthAndEaseClamp() {
        let card = SrsCard(ease: 2.5, interval: 10, due: now, reps: 3,
                           lapses: 0, lastReviewed: now - day, streak: 3)
        XCTAssertEqual(SrsEngine.previewInterval(card: card, grade: .hard), 12)
        XCTAssertEqual(SrsEngine.previewInterval(card: card, grade: .good), 25)
        XCTAssertEqual(SrsEngine.previewInterval(card: card, grade: .easy), 31)
        XCTAssertEqual(SrsEngine.previewInterval(card: card, grade: .again), 0)

        var low = card; low.ease = 1.35
        XCTAssertEqual(SrsEngine.schedule(card: low, grade: .again,
                                          now: now).ease, 1.3, accuracy: 0.001)
        var high = card; high.ease = 2.95
        XCTAssertEqual(SrsEngine.schedule(card: high, grade: .easy,
                                          now: now).ease, 3.0, accuracy: 0.001)
        // Interval <= 1 steps: good -> 3, easy -> 5.
        var young = card; young.interval = 1
        XCTAssertEqual(SrsEngine.previewInterval(card: young, grade: .good), 3)
        XCTAssertEqual(SrsEngine.previewInterval(card: young, grade: .easy), 5)
    }

    func testConfigClampingAndKnobs() {
        let clamped = SrsEngine.clampConfig(
            learningStepMinutes: 0, easyBonus: 9, intervalModifier: 0,
            maxIntervalDays: 0, dailyNewCardCap: 500)
        XCTAssertEqual(clamped.learningStepMinutes, 1)
        XCTAssertEqual(clamped.easyBonus, 1.6, accuracy: 0.001)
        XCTAssertEqual(clamped.intervalModifier, 0.5, accuracy: 0.001)
        XCTAssertEqual(clamped.maxIntervalDays, 30)
        XCTAssertEqual(clamped.dailyNewCardCap, 100)
        XCTAssertEqual(SrsEngine.clampDailyNewCardCap(nil), 20)
        XCTAssertEqual(SrsEngine.clampDailyNewCardCap(-4), 0)
        XCTAssertEqual(SrsEngine.clampDailyNewCardCap(7.9), 7)

        var config = SrsConfig.defaults
        config.learningStepMinutes = 30
        XCTAssertEqual(SrsEngine.schedule(card: nil, grade: .again, now: now,
                                          config: config).due,
                       now + 30 * 60_000)
        config = .defaults; config.maxIntervalDays = 30
        let huge = SrsCard(ease: 3, interval: 300, due: now, reps: 9,
                           lapses: 0, lastReviewed: now, streak: 9)
        XCTAssertEqual(SrsEngine.previewInterval(card: huge, grade: .good,
                                                 config: config), 30)
    }

    func testDailyReviewOverdueBeforeNewWithCap() {
        let overdue = SrsCard(ease: 2.5, interval: 3, due: now - 2 * day,
                              reps: 2, lapses: 0, lastReviewed: now - 5 * day,
                              streak: 2)
        let questions = [question("new1", .flashcard),
                         question("old1", .flashcard),
                         question("new2", .flashcard),
                         question("new3", .flashcard)]
        let queue = SrsEngine.buildDailyReviewQueue(
            decks: [deck(questions: questions, srs: ["old1": overdue])],
            now: now, cap: 2)
        XCTAssertEqual(queue.queue.map(\.question.id), ["old1", "new1", "new2"])
        XCTAssertEqual(queue.overdueReviews, 1)
        XCTAssertEqual(queue.newIncluded, 2)
        XCTAssertEqual(queue.deferredNew, 1)
        // Zero cap never caps overdue reviews.
        let reviewsOnly = SrsEngine.buildDailyReviewQueue(
            decks: [deck(questions: questions, srs: ["old1": overdue])],
            now: now, cap: 0)
        XCTAssertEqual(reviewsOnly.queue.map(\.question.id), ["old1"])
    }

    func testSuspendedExcludedWeakAndLeech() {
        let leech = SrsCard(ease: 1.9, interval: 0, due: now - day, reps: 6,
                            lapses: 3, lastReviewed: now - day, streak: 0)
        let weak = SrsCard(ease: 2.3, interval: 2, due: now - day, reps: 2,
                           lapses: 1, lastReviewed: now - day, streak: 0)
        let questions = [question("leech", .flashcard),
                         question("weak", .flashcard),
                         question("paused", .flashcard),
                         question("pausedLeech", .flashcard)]
        let deck = deck(questions: questions,
                        srs: ["leech": leech, "weak": weak,
                              "pausedLeech": leech],
                        suspended: ["paused", "pausedLeech"])
        XCTAssertEqual(SrsEngine.collectDue(decks: [deck], now: now)
            .map(\.question.id).sorted(), ["leech", "weak"])
        XCTAssertEqual(SrsEngine.collectWeak(decks: [deck])
            .map(\.question.id), ["leech", "weak"])
        let leeches = SrsEngine.collectLeeches(decks: [deck])
        XCTAssertEqual(leeches.count, 2)
        XCTAssertTrue(leeches.contains { $0.item.question.id == "pausedLeech"
            && $0.suspended })
        XCTAssertFalse(leeches.contains { $0.item.question.id == "paused" })
        XCTAssertEqual(SrsEngine.leechDrill(decks: [deck]).count, 2)
        let stats = SrsEngine.deckStats(deck: deck, now: now)
        XCTAssertEqual(stats.total, 2)
        XCTAssertEqual(stats.due, 2)
    }

    func testForecastWithCap() {
        let questions = (0..<5).map { question("q\($0)", .flashcard) }
        let forecast = SrsEngine.forecast(
            decks: [deck(questions: questions)], days: 7, now: now,
            newCardCap: 2)
        XCTAssertEqual(forecast.count, 7)
        XCTAssertEqual(forecast[0].count, 2)
        XCTAssertEqual(forecast[1].count, 3)
        let uncapped = SrsEngine.forecast(
            decks: [deck(questions: questions)], days: 7, now: now)
        XCTAssertEqual(uncapped[0].count, 5)
    }

    func testGradeFromOutcomeRetryCapAndAmend() {
        XCTAssertNil(SrsEngine.gradeFromOutcome(correct: nil, timeMs: 1,
                                                type: .flashcard))
        XCTAssertEqual(SrsEngine.gradeFromOutcome(correct: false, timeMs: 1,
                                                  type: .flashcard), .again)
        XCTAssertEqual(SrsEngine.gradeFromOutcome(correct: true, timeMs: 1000,
                                                  type: .flashcard), .easy)
        XCTAssertEqual(SrsEngine.gradeFromOutcome(correct: true, timeMs: 1000,
                                                  type: .multipleChoice), .good)
        XCTAssertEqual(SrsEngine.gradeFromOutcome(correct: true, timeMs: 1000,
                                                  type: .shortAnswer,
                                                  hintUsed: true), .good)
        XCTAssertNil(SrsEngine.capRetryGrade(.good, gradedAgainThisRound: true))
        XCTAssertEqual(SrsEngine.capRetryGrade(.good,
                                               gradedAgainThisRound: false), .good)

        let missed = SrsEngine.schedule(card: nil, grade: .again, now: now)
        let amended = SrsEngine.amendGrade(card: missed, previousGrade: .again,
                                           newGrade: .good, now: now + day)
        XCTAssertEqual(amended.lapses, 0)
        XCTAssertEqual(amended.reps, 1)
        XCTAssertEqual(amended.ease, 2.5, accuracy: 0.001)
    }

    // MARK: Grading all nine types

    func testGradingNineTypes() {
        XCTAssertFalse(Grading.check(question("f", .flashcard, answer: "x"),
                                     given: "x"))
        let mc = question("mc", .multipleChoice, answer: "Cell membrane",
                          extra: ["options": .strings(["Cell membrane", "Nucleus"])])
        XCTAssertTrue(Grading.check(mc, given: " cell membrane "))
        XCTAssertFalse(Grading.check(mc, given: "Nucleus"))
        let ms = question("ms", .multipleSelect, answer: "[\"A\",\"B\"]",
                          extra: ["options": .strings(["A", "B", "C"]),
                                  "correctOptions": .strings(["A", "B"])])
        XCTAssertTrue(Grading.check(ms, given: "[\"b\",\"a\"]"))
        XCTAssertFalse(Grading.check(ms, given: "[\"A\"]"))
        XCTAssertFalse(Grading.check(ms, given: "[\"A\",\"A\"]"))
        XCTAssertTrue(Grading.check(question("tf", .trueFalse, answer: "True"),
                                    given: "true"))
        XCTAssertTrue(Grading.check(
            question("fb", .fillBlank, answer: "mitochondrion"),
            given: "Mitochondrion."))
        XCTAssertTrue(Grading.check(
            question("sa", .shortAnswer, answer: "photosynthesis in leaves"),
            given: "photosynthesis leaves"))
        XCTAssertFalse(Grading.check(
            question("sa2", .shortAnswer, answer: "photosynthesis"),
            given: "respiration"))
        let ordering = question("o", .ordering, answer: "A | B | C",
                                extra: ["items": .strings(["A", "B", "C"])])
        XCTAssertTrue(Grading.check(ordering, given: "a | b | c"))
        XCTAssertFalse(Grading.check(ordering, given: "B | A | C"))
        let matching = question("m", .matching,
                                answer: "Nucleus => Controls | Ribosome => Builds",
                                extra: ["pairs": .array([
                                    .object(["left": .string("Nucleus"),
                                             "right": .string("Controls")]),
                                    .object(["left": .string("Ribosome"),
                                             "right": .string("Builds")]),
                                ])])
        XCTAssertTrue(Grading.check(
            matching, given: "Ribosome => Builds | Nucleus => Controls"))
        XCTAssertFalse(Grading.check(
            matching, given: "Nucleus => Builds | Ribosome => Controls"))
        let bank = question("w", .wordBank, answer: "carbon dioxide | oxygen",
                            extra: ["blanks": .strings(["carbon dioxide", "oxygen"]),
                                    "wordBank": .strings(["oxygen", "carbon dioxide", "nitrogen"])])
        XCTAssertTrue(Grading.check(bank, given: "Carbon Dioxide | Oxygen"))
        XCTAssertFalse(Grading.check(bank, given: "oxygen | carbon dioxide"))
        XCTAssertEqual(Grading.displayAnswer(ordering), "1. A  2. B  3. C")
        XCTAssertEqual(Set(Grading.wordBankPool(bank)),
                       ["carbon dioxide", "oxygen", "nitrogen"])
    }

    func testShuffleEverywhereStablePermutations() {
        let options = (0..<8).map { "opt\($0)" }
        let mc = question("mc", .multipleChoice, answer: "opt0",
                          extra: ["options": .strings(options)])
        let first = QuestionPresentation.make(question: mc, sessionSeed: "s1")
        let again = QuestionPresentation.make(question: mc, sessionSeed: "s1")
        XCTAssertEqual(first, again)
        XCTAssertEqual(first.options.sorted(), options.sorted())
        XCTAssertNotEqual(first.options, options)

        let pairs = (0..<6).map {
            MatchPair(left: "L\($0)", right: "R\($0)")
        }
        let matching = question("m", .matching, answer: "",
                                extra: ["pairs": .encoding(pairs) ?? .array([])])
        let presentation = QuestionPresentation.make(question: matching,
                                                     sessionSeed: "s1")
        XCTAssertEqual(presentation.matchingLeft.sorted(), pairs.map(\.left).sorted())
        XCTAssertEqual(presentation.matchingRight.sorted(), pairs.map(\.right).sorted())
        // Independent shuffles: left and right orders are not locked together.
        let leftOrder = presentation.matchingLeft.map { Int($0.dropFirst())! }
        let rightOrder = presentation.matchingRight.map { Int($0.dropFirst())! }
        XCTAssertNotEqual(leftOrder, rightOrder)

        let tf = QuestionPresentation.make(
            question: question("tf", .trueFalse, answer: "True"),
            sessionSeed: "s1")
        XCTAssertEqual(tf.trueFalseOptions.sorted(), ["False", "True"])
    }

    func testCramQueue() {
        let weak = SrsCard(ease: 1.8, interval: 0, due: now, reps: 5,
                           lapses: 4, lastReviewed: now, streak: 0)
        let strong = SrsCard(ease: 2.8, interval: 30, due: now + day, reps: 5,
                             lapses: 0, lastReviewed: now, streak: 5)
        let deck = deck(questions: [question("strong", .flashcard),
                                    question("weak", .flashcard),
                                    question("paused", .flashcard)],
                        srs: ["strong": strong, "weak": weak],
                        suspended: ["paused"])
        let weakest = CramEngine.buildQueue(decks: [deck], deckIds: ["d1"],
                                            order: .weakest, count: 20)
        XCTAssertEqual(weakest.map(\.question.id), ["weak", "strong"])
        let capped = CramEngine.buildQueue(decks: [deck], deckIds: ["d1"],
                                           order: .random, count: 1, seed: 42)
        XCTAssertEqual(capped.count, 1)
    }

    func testLearningPathBuildProgressAudit() {
        var q1 = question("q1", .flashcard)
        q1.set("concept", .string("Cells"))
        var q2 = question("q2", .flashcard)
        q2.set("concept", .string("Energy"))
        let deck = deck(questions: [q1, q2])
        var path = LearningPaths.buildAutoPath(deck: deck, now: now)
        XCTAssertEqual(path.stages.map(\.title), ["Cells", "Energy"])
        XCTAssertTrue(LearningPaths.isStageUnlocked(
            path: path, stageId: path.stages[0].id))
        XCTAssertFalse(LearningPaths.isStageUnlocked(
            path: path, stageId: path.stages[1].id))
        path = LearningPaths.applyAnswer(path: path, questionID: "q1",
                                         correct: false, now: now)
        XCTAssertEqual(path.reinforcementQuestionIds, ["q1"])
        path = LearningPaths.applyAnswer(path: path, questionID: "q1",
                                         correct: true, now: now)
        XCTAssertTrue(path.reinforcementQuestionIds.isEmpty)
        XCTAssertEqual(path.stages[0].progress.status, "completed")
        XCTAssertTrue(LearningPaths.isStageUnlocked(
            path: path, stageId: path.stages[1].id))
        XCTAssertTrue(LearningPaths.audit(path: path, deck: deck).isClean)
        // Round-trips through the web payload shape.
        let encoded = JSONValue.encoding(path)
        XCTAssertEqual(encoded?.decoding(LearningPathModel.self), path)
    }

    // MARK: Real persistence

    @MainActor
    func testLearningStorePersistenceRoundTrip() async throws {
        let persistence = PersistenceController(inMemory: true)
        let store = CoreDataLibraryStore(persistence: persistence)
        let learning = LearningStore(store: store)
        await learning.load()
        var created = await learning.createDeck(title: "Bio", subject: "Science",
                                                tags: ["Cells"])
        created.set("unknownWebField", .string("keep me"))
        // Persist unknown field via a question upsert on the same payload.
        let question = question("q1", .multipleChoice, answer: "A",
                                extra: ["options": .strings(["A", "B"])])
        await learning.upsertQuestion(deckID: created.id, question: question,
                                      bookmarked: true, note: "note",
                                      suspended: false)
        await learning.grade(deckID: created.id, questionID: "q1", grade: .good)
        await learning.setDailyNewCardCap(7)

        var session = SavedQuizSession(
            id: "quiz1", savedAt: now, pool: [question], poolDeckIds: [created.id],
            config: .make(deckIds: [created.id], questionCount: 1,
                          types: [.multipleChoice], totalMinutes: 10),
            answers: [], currentIndex: 0, totalElapsedMs: 5000,
            deckIds: [created.id], deckTitles: ["Bio"],
            combo: 0, bestCombo: 0, xp: 0)
        session.givens = ["q1": "A"]
        session.flaggedQuestionIds = ["q1"]
        session.remainingMs = 540_000
        await learning.saveSavedQuiz(session)

        let reloaded = LearningStore(store: store)
        await reloaded.load()
        let deck = try XCTUnwrap(reloaded.deck(id: created.id))
        XCTAssertEqual(deck.questions.count, 1)
        XCTAssertEqual(deck.bookmarks, ["q1"])
        XCTAssertEqual(deck.notes["q1"], "note")
        XCTAssertEqual(deck.srs["q1"]?.reps, 1)
        XCTAssertEqual(deck.masteredIds, ["q1"])
        XCTAssertEqual(reloaded.srsConfig.dailyNewCardCap, 7)
        XCTAssertEqual(reloaded.savedQuizzes.first?.givens["q1"], "A")
        XCTAssertEqual(reloaded.savedQuizzes.first?.remainingMs, 540_000)
        // Snapshot (backup export) carries the graded deck + saved quiz.
        let snapshot = try await store.snapshot()
        XCTAssertEqual(snapshot.state["decks"]?.arrayValue?.count, 1)
        XCTAssertEqual(snapshot.state["savedQuizSessions"]?.arrayValue?.count, 1)
    }
}
