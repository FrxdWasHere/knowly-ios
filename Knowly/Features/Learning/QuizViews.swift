import SwiftUI
import Combine
import UIKit

/// Quiz setup / session / results (UI draft 2.7). Every answer change is
/// written to the saved-session record, so a force-quit loses nothing;
/// resume restores remaining time as of the last save. Grading applies
/// SRS at submit (skips untouched); retry-incorrect amends the original
/// again instead of stacking (feature 125).
struct QuizSetupSheet: View {
    @EnvironmentObject private var learning: LearningStore
    @Environment(\.dismiss) private var dismiss
    let deckIDs: [String]
    @State private var count = 10
    @State private var minutes = 0
    @State private var selectedTypes: Set<QuestionType> = Set(QuestionType.allCases)
    @State private var launch: QuizLaunch?

    private var decks: [DeckModel] {
        learning.decks.filter { deckIDs.contains($0.id) }
    }
    private var pool: [(deck: DeckModel, question: QuestionModel)] {
        decks.flatMap { deck in
            deck.questions
                .filter { SrsEngine.isCardActive(deck: deck, questionID: $0.id)
                    && ($0.type.map { selectedTypes.contains($0) } ?? false) }
                .map { (deck, $0) }
        }
    }
    private var resumable: [SavedQuizSession] {
        learning.savedQuizzes.filter {
            !Set($0.deckIds).isDisjoint(with: deckIDs)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !resumable.isEmpty {
                    Section("Unfinished") {
                        ForEach(resumable) { session in
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Resume quiz · \(session.givens.count) of "
                                     + "\(session.pool.count) answered"
                                     + (session.remainingMs.map {
                                         " · \(Self.clock($0 / 1000)) left"
                                       } ?? ""))
                                    .font(.subheadline.weight(.semibold))
                                HStack(spacing: 12) {
                                    Button("Resume") {
                                        launch = QuizLaunch(session: session)
                                    }
                                    .frame(minHeight: 44)
                                    Button("Discard", role: .destructive) {
                                        Task {
                                            await learning.discardSavedQuiz(
                                                id: session.id)
                                        }
                                    }
                                    .frame(minHeight: 44)
                                }
                            }
                        }
                    }
                }
                Section("Quiz") {
                    Stepper("Questions: \(count)", value: $count,
                            in: 1...max(1, pool.count))
                        .frame(minHeight: 44)
                    Picker("Time limit", selection: $minutes) {
                        Text("No limit").tag(0)
                        Text("5 minutes").tag(5)
                        Text("10 minutes").tag(10)
                        Text("20 minutes").tag(20)
                        Text("30 minutes").tag(30)
                    }
                    .frame(minHeight: 44)
                    MonoCount(text: "\(pool.count) questions available",
                              size: .caption)
                }
                Section("Types") {
                    ForEach(QuestionType.allCases, id: \.rawValue) { type in
                        Toggle(type.label, isOn: Binding(
                            get: { selectedTypes.contains(type) },
                            set: { on in
                                if on { selectedTypes.insert(type) }
                                else { selectedTypes.remove(type) }
                            }))
                        .frame(minHeight: 44)
                    }
                }
                if pool.isEmpty {
                    EmptyStateView(title: "No questions",
                                   message: "Add questions to this deck to "
                                       + "take a quiz.")
                }
                PrimaryButton(title: "Start quiz") { start() }
                    .disabled(pool.isEmpty || selectedTypes.isEmpty)
                    .listRowBackground(Color.clear)
            }
            .font(DesignTokens.Typography.body())
            .navigationTitle("Quiz")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .fullScreenCover(item: $launch) { item in
                QuizSessionView(launch: item)
            }
        }
    }

    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func start() {
        let shuffled = Shuffling.shuffled(pool)
        let chosen = Array(shuffled.prefix(min(count, shuffled.count)))
        let config = QuizConfigModel.make(
            deckIds: deckIDs, questionCount: chosen.count,
            types: Array(selectedTypes),
            totalMinutes: minutes == 0 ? nil : Double(minutes))
        var session = SavedQuizSession(
            id: UUID().uuidString, savedAt: LearningStore.nowMs,
            pool: chosen.map(\.question), poolDeckIds: chosen.map(\.deck.id),
            config: config, answers: [], currentIndex: 0, totalElapsedMs: 0,
            deckIds: deckIDs, deckTitles: decks.map(\.title),
            combo: 0, bestCombo: 0, xp: 0)
        session.remainingMs = minutes == 0 ? nil : Double(minutes) * 60_000
        launch = QuizLaunch(session: session)
    }
}

struct QuizLaunch: Identifiable {
    let id = UUID()
    var session: SavedQuizSession
    /// Retry-incorrect: questionId -> previous grade to amend.
    var retryGrades: [String: SRSGrade] = [:]
}

struct QuizResultData: Identifiable {
    let id = UUID()
    var records: [AnswerRecord]
    var pool: [QuestionModel]
    var poolDeckIds: [String]
    var durationMs: Double
    var timedOut: Bool
    var score: Int { records.filter(\.correct).count }
    var total: Int { records.count }
    var percentage: Double {
        total == 0 ? 0 : Double(score) / Double(total) * 100
    }
}

struct QuizSessionView: View {
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var productivity: ProductivityStore
    @Environment(\.dismiss) private var dismiss
    let launch: QuizLaunch

    @State private var session: SavedQuizSession?
    @State private var index = 0
    @State private var givens: [String: String] = [:]
    @State private var flagged: Set<String> = []
    @State private var remainingSeconds: Double?
    @State private var elapsedSeconds: Double = 0
    @State private var questionStartedAt = Date()
    @State private var questionTimes: [String: Double] = [:]
    @State private var flashcardRevealed = false
    @State private var flashcardSelfGrade: Bool?
    @State private var showingGrid = false
    @State private var reviewing = false
    @State private var confirmingSubmit = false
    @State private var confirmingExit = false
    @State private var result: QuizResultData?
    @State private var retryLaunch: QuizLaunch?

    private let ticker = Timer.publish(every: 1, on: .main, in: .common)
        .autoconnect()

    private var current: QuestionModel? {
        guard let session, session.pool.indices.contains(index) else { return nil }
        return session.pool[index]
    }
    private var givenBinding: Binding<String> {
        Binding(
            get: { current.map { givens[$0.id] ?? "" } ?? "" },
            set: { value in
                guard let current else { return }
                givens[current.id] = value
                persist()
            })
    }

    var body: some View {
        NavigationStack {
            Group {
                if let result {
                    QuizResultsView(result: result,
                                    retry: { retryIncorrect(result) },
                                    done: { dismiss() })
                } else if reviewing {
                    reviewList
                } else if let session, let question = current {
                    quizBody(session: session, question: question)
                } else {
                    EmptyStateView(title: "Quiz unavailable",
                                   message: "This quiz couldn't be restored. "
                                       + "Start a new one.")
                }
            }
            .background(K.paper.color.ignoresSafeArea())
            .navigationTitle("Quiz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(K.paper.color, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        if result == nil { confirmingExit = true }
                        else { dismiss() }
                    }
                    .frame(minHeight: 44)
                }
            }
            .confirmationDialog("Leave quiz?", isPresented: $confirmingExit,
                                titleVisibility: .visible) {
                Button("Save and leave") {
                    persist()
                    dismiss()
                }
                Button("Discard quiz", role: .destructive) {
                    if let session {
                        Task { await learning.discardSavedQuiz(id: session.id) }
                    }
                    dismiss()
                }
                Button("Keep going", role: .cancel) {}
            } message: {
                Text("Your answers are saved and can be resumed.")
            }
            .onAppear(perform: restore)
            .onReceive(ticker) { _ in tick() }
            .sheet(isPresented: $showingGrid) { gridSheet }
            .fullScreenCover(item: $retryLaunch) { item in
                QuizSessionView(launch: item)
            }
        }
    }

    @ViewBuilder
    private func quizBody(session: SavedQuizSession,
                          question: QuestionModel) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        if let remainingSeconds {
                            Button {
                                // Timer reads on demand for VoiceOver.
                            } label: {
                                MonoCount(text: QuizSetupSheet.clock(
                                    remainingSeconds), size: .body)
                            }
                            .accessibilityLabel("Time remaining "
                                + QuizSetupSheet.clock(remainingSeconds))
                            .frame(minHeight: 44)
                        }
                        Spacer()
                        MonoCount(text: "\(index + 1) / \(session.pool.count)",
                                  size: .footnote)
                        Button("Questions") { showingGrid = true }
                            .frame(minHeight: 44)
                    }
                    ProgressRule(fraction: session.pool.isEmpty ? 0
                                 : Double(index) / Double(session.pool.count))
                    QuestionAnswerView(
                        question: question,
                        presentation: .make(
                            question: question,
                            sessionSeed: session.id),
                        given: givenBinding,
                        revealed: false,
                        correct: nil,
                        flashcardRevealed: $flashcardRevealed)
                    if question.type == .flashcard, flashcardRevealed {
                        HStack(spacing: 10) {
                            SecondaryButton(title: "Missed it") {
                                flashcardSelfGrade = false
                                givens[question.id] = "__missed__"
                                persist()
                            }
                            PrimaryButton(title: "Got it") {
                                flashcardSelfGrade = true
                                givens[question.id] = "__got__"
                                persist()
                            }
                        }
                    }
                }
                .padding(16)
            }
            HStack(spacing: 10) {
                SecondaryButton(title: "Previous") { move(by: -1) }
                    .disabled(index == 0)
                Button {
                    if flagged.contains(question.id) {
                        flagged.remove(question.id)
                    } else {
                        flagged.insert(question.id)
                    }
                    persist()
                } label: {
                    Label(flagged.contains(question.id) ? "Flagged" : "Flag",
                          systemImage: flagged.contains(question.id)
                            ? "flag.fill" : "flag")
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(K.ink.color)
                }
                .accessibilityLabel(flagged.contains(question.id)
                                    ? "Unflag question" : "Flag question")
                if index == session.pool.count - 1 {
                    PrimaryButton(title: "Review answers") {
                        recordQuestionTime()
                        reviewing = true
                        persist()
                    }
                } else {
                    PrimaryButton(title: "Next") { move(by: 1) }
                }
            }
            .padding(16)
            .background(K.paper.color)
            .overlay(alignment: .top) {
                Rectangle().fill(K.hairline.color).frame(height: 1)
            }
        }
    }

    private var reviewList: some View {
        let unanswered = (session?.pool ?? []).filter {
            (givens[$0.id] ?? "").isEmpty
        }.count
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionHead(title: "Review answers")
                MonoCount(text: "\(unanswered) unanswered · "
                          + "\(flagged.count) flagged", size: .footnote)
                ForEach(Array((session?.pool ?? []).enumerated()),
                        id: \.element.id) { offset, question in
                    Button {
                        index = offset
                        reviewing = false
                        questionStartedAt = Date()
                    } label: {
                        DraftRow(
                            title: "Question \(offset + 1): \(question.prompt)",
                            detail: ((givens[question.id] ?? "").isEmpty
                                     ? "UNANSWERED" : "ANSWERED")
                                + (flagged.contains(question.id)
                                   ? " · FLAGGED" : ""),
                            systemImage: flagged.contains(question.id)
                                ? "flag.fill" : "questionmark.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Question \(offset + 1), "
                        + ((givens[question.id] ?? "").isEmpty
                           ? "unanswered" : "answered")
                        + (flagged.contains(question.id) ? ", flagged" : ""))
                }
                PrimaryButton(title: "Submit quiz") {
                    if unanswered > 0 {
                        confirmingSubmit = true
                    } else {
                        submit(timedOut: false)
                    }
                }
                SecondaryButton(title: "Back to questions") {
                    reviewing = false
                }
            }
            .padding(16)
        }
        .confirmationDialog("Submit with unanswered questions?",
                            isPresented: $confirmingSubmit,
                            titleVisibility: .visible) {
            Button("Submit quiz") { submit(timedOut: false) }
            Button("Keep answering", role: .cancel) {}
        }
    }

    private var gridSheet: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()),
                                         count: 5), spacing: 10) {
                    ForEach(Array((session?.pool ?? []).enumerated()),
                            id: \.element.id) { offset, question in
                        let answered = !(givens[question.id] ?? "").isEmpty
                        Button("\(offset + 1)") {
                            index = offset
                            showingGrid = false
                            questionStartedAt = Date()
                        }
                        .frame(minWidth: 52, minHeight: 52)
                        .background(answered ? K.grape.color : K.surface2.color)
                        .foregroundStyle(answered ? K.onAccent.color
                                         : K.ink.color)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(alignment: .topTrailing) {
                            if flagged.contains(question.id) {
                                Image(systemName: "flag.fill")
                                    .font(.caption2)
                                    .foregroundStyle(K.coralInk.color)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityLabel("Question \(offset + 1), "
                            + (answered ? "answered" : "unanswered")
                            + (flagged.contains(question.id) ? ", flagged" : ""))
                    }
                }
                .padding(16)
            }
            .navigationTitle("Questions")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { showingGrid = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: State

    private func restore() {
        guard session == nil else { return }
        var restored = launch.session
        session = restored
        index = min(max(0, restored.currentIndex),
                    max(0, restored.pool.count - 1))
        givens = restored.givens
        flagged = Set(restored.flaggedQuestionIds)
        remainingSeconds = restored.remainingMs.map { $0 / 1000 }
        elapsedSeconds = restored.totalElapsedMs / 1000
        questionStartedAt = Date()
        restored.savedAt = LearningStore.nowMs
        session = restored
        persist()
    }

    private func persist() {
        guard var session else { return }
        session.currentIndex = index
        session.givens = givens
        session.flaggedQuestionIds = Array(flagged)
        session.remainingMs = remainingSeconds.map { $0 * 1000 }
        session.totalElapsedMs = elapsedSeconds * 1000
        session.savedAt = LearningStore.nowMs
        self.session = session
        Task { await learning.saveSavedQuiz(session) }
    }

    private func recordQuestionTime() {
        guard let current else { return }
        questionTimes[current.id, default: 0] +=
            Date().timeIntervalSince(questionStartedAt) * 1000
        questionStartedAt = Date()
    }

    private func move(by delta: Int) {
        recordQuestionTime()
        flashcardRevealed = false
        flashcardSelfGrade = nil
        index = min(max(0, index + delta),
                    max(0, (session?.pool.count ?? 1) - 1))
        persist()
    }

    private func tick() {
        guard result == nil, session != nil else { return }
        elapsedSeconds += 1
        guard var remaining = remainingSeconds else { return }
        remaining -= 1
        remainingSeconds = remaining
        if [600, 300, 60, 30].contains(Int(remaining)) {
            UIAccessibility.post(
                notification: .announcement,
                argument: "\(QuizSetupSheet.clock(remaining)) remaining")
        }
        if remaining <= 0 {
            submit(timedOut: true)
        } else if Int(remaining) % 10 == 0 {
            persist()
        }
    }

    private func submit(timedOut: Bool) {
        guard let session, result == nil else { return }
        recordQuestionTime()
        var records: [AnswerRecord] = []
        for (offset, question) in session.pool.enumerated() {
            let given = givens[question.id] ?? ""
            let skipped = given.isEmpty
            let correct: Bool
            if question.type == .flashcard {
                correct = given == "__got__"
            } else {
                correct = !skipped && Grading.check(question, given: given)
            }
            records.append(AnswerRecord(
                questionId: question.id,
                deckId: session.poolDeckIds.indices.contains(offset)
                    ? session.poolDeckIds[offset] : "",
                type: question.typeRaw, difficulty: question.difficulty,
                concept: question.concept, correct: correct,
                skipped: skipped, overridden: nil,
                timeMs: questionTimes[question.id] ?? 0,
                given: skipped ? nil : given))
        }
        let data = QuizResultData(
            records: records, pool: session.pool,
            poolDeckIds: session.poolDeckIds,
            durationMs: elapsedSeconds * 1000, timedOut: timedOut)
        result = data
        reviewing = false
        Task {
            for record in records where !record.skipped {
                guard let question = session.pool.first(
                    where: { $0.id == record.questionId }) else { continue }
                await learning.recordQuizOutcome(
                    deckID: record.deckId, question: question,
                    correct: record.correct, timeMs: record.timeMs,
                    hintUsed: false,
                    retryPreviousGrade: launch.retryGrades[record.questionId])
            }
            // Phase 6: real XP via web combo replay (was xpEarned 0
            // in Phase 3), honoring settings.xpEnabled + config.
            let xpEarned = Gamification.xpForAnswers(
                records,
                xpEnabled: session.config.xpEnabled
                    && productivity.settings.xpEnabled)
            let resultPayload: JSONValue = .object([
                "id": .string(UUID().uuidString),
                "createdAt": .number(LearningStore.nowMs),
                "deckIds": .strings(session.deckIds),
                "deckTitles": .strings(session.deckTitles),
                "config": .encoding(session.config) ?? .object([:]),
                "answers": .encoding(records) ?? .array([]),
                "durationMs": .number(data.durationMs),
                "xpEarned": .number(Double(xpEarned)),
                "score": .number(Double(data.score)),
                "total": .number(Double(data.total)),
                "percentage": .number(data.percentage),
                "passed": .bool(data.percentage
                                >= session.config.passingScore),
            ])
            await learning.finishQuiz(sessionID: session.id,
                                      result: resultPayload)
            await productivity.loadIfNeeded()
            await productivity.addResult(
                QuizResultModel(payload: resultPayload))
            var conceptStats: [String: (correct: Int, total: Int)] = [:]
            for record in records where !record.skipped {
                guard let concept = record.concept,
                      !concept.isEmpty else { continue }
                let previous = conceptStats[concept] ?? (0, 0)
                conceptStats[concept] = (
                    previous.correct + (record.correct ? 1 : 0),
                    previous.total + 1)
            }
            await productivity.recordSession(
                SessionRecordInput(
                    mode: "quiz", deckTitles: session.deckTitles,
                    answered: records.filter { !$0.skipped }.count,
                    correct: records.filter {
                        $0.correct && !$0.skipped
                    }.count,
                    skipped: records.filter(\.skipped).count,
                    durationMs: Int(data.durationMs),
                    xpEarned: xpEarned,
                    bestCombo: Gamification.bestCombo(of: records),
                    conceptStats: conceptStats),
                decks: learning.decks)
        }
    }

    private func retryIncorrect(_ data: QuizResultData) {
        let incorrect = data.records.filter { !$0.correct && !$0.skipped }
        let pool = incorrect.compactMap { record in
            data.pool.first { $0.id == record.questionId }
        }
        guard !pool.isEmpty, let session else { return }
        var retry = SavedQuizSession(
            id: UUID().uuidString, savedAt: LearningStore.nowMs,
            pool: pool,
            poolDeckIds: incorrect.map(\.deckId),
            config: session.config, answers: [], currentIndex: 0,
            totalElapsedMs: 0, deckIds: session.deckIds,
            deckTitles: session.deckTitles, combo: 0, bestCombo: 0, xp: 0)
        retry.remainingMs = nil
        retryLaunch = QuizLaunch(
            session: retry,
            retryGrades: Dictionary(
                uniqueKeysWithValues: incorrect.map { ($0.questionId, .again) }))
    }
}

// MARK: - Results

struct QuizResultsView: View {
    let result: QuizResultData
    var retry: () -> Void
    var done: () -> Void
    @State private var filter = "all"
    @State private var expanded: Set<String> = []

    private var shown: [AnswerRecord] {
        switch filter {
        case "incorrect": return result.records.filter { !$0.correct }
        default: return result.records
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if result.timedOut {
                    ErrorBanner(message: "Time's up. Your answers were submitted.")
                }
                HeroCard {
                    VStack(alignment: .leading, spacing: 10) {
                        MonoCount(text: "\(result.score) / \(result.total)",
                                  size: .largeTitle)
                        Text("\(Int(result.percentage.rounded()))% · "
                             + "\(Int(result.durationMs / 1000))s")
                            .foregroundStyle(K.ink.color)
                    }
                }
                SectionHead(title: "By type")
                ForEach(perType, id: \.0) { type, correct, total in
                    HStack {
                        Text(QuestionType(rawValue: type)?.label ?? type)
                            .foregroundStyle(K.ink.color)
                        Spacer()
                        MonoCount(text: "\(correct)/\(total)", size: .footnote)
                    }
                    .frame(minHeight: 44)
                }
                Picker("Review filter", selection: $filter) {
                    Text("All").tag("all")
                    Text("Incorrect").tag("incorrect")
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                ForEach(shown, id: \.questionId) { record in
                    reviewRow(record)
                }
                if result.records.contains(where: { !$0.correct && !$0.skipped }) {
                    SecondaryButton(title: "Retry incorrect") { retry() }
                }
                PrimaryButton(title: "Done") { done() }
            }
            .padding(16)
        }
    }

    private var perType: [(String, Int, Int)] {
        var totals: [String: (Int, Int)] = [:]
        for record in result.records {
            var entry = totals[record.type] ?? (0, 0)
            entry.1 += 1
            if record.correct { entry.0 += 1 }
            totals[record.type] = entry
        }
        return totals.keys.sorted().map { ($0, totals[$0]!.0, totals[$0]!.1) }
    }

    @ViewBuilder
    private func reviewRow(_ record: AnswerRecord) -> some View {
        let question = result.pool.first { $0.id == record.questionId }
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if expanded.contains(record.questionId) {
                    expanded.remove(record.questionId)
                } else {
                    expanded.insert(record.questionId)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: record.skipped ? "minus.circle"
                          : record.correct ? "checkmark.circle.fill"
                          : "xmark.circle.fill")
                        .foregroundStyle(record.correct ? K.grape.color
                                         : K.coralInk.color)
                    Text(question?.prompt ?? record.questionId)
                        .font(.body).foregroundStyle(K.ink.color)
                        .multilineTextAlignment(.leading)
                    Spacer()
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(question?.prompt ?? "Question"), "
                + (record.skipped ? "skipped"
                   : record.correct ? "correct" : "incorrect"))
            if expanded.contains(record.questionId), let question {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your answer: \(record.given ?? "—")")
                    Text("Correct answer: \(Grading.displayAnswer(question))")
                    if let explanation = Grading.feedbackExplanation(
                        question, given: record.given,
                        correct: record.correct) {
                        Text(explanation).foregroundStyle(K.mutedInk.color)
                    }
                }
                .font(.subheadline).foregroundStyle(K.ink.color)
                .padding(.leading, 34)
            }
        }
    }
}
