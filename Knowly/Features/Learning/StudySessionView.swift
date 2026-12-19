import SwiftUI

enum StudyMode {
    case study
    /// Schedule-free blitz: never writes SRS dates (web cram.tsx).
    case cram
}

struct StudyLaunch: Identifiable {
    let id = UUID()
    var title: String
    var items: [StudyItem]
    var mode: StudyMode
}

/// Study session (UI draft 2.6): full-screen, shuffled answers, check /
/// flip, explanation, Again/Hard/Good/Easy grade bar with interval
/// previews. Again re-queues once; the retry is not re-graded
/// (capRetryGrade). Cram mode grades Got it / Missed it and touches
/// no schedule.
struct StudySessionView: View {
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var productivity: ProductivityStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let launch: StudyLaunch

    @State private var queue: [StudyItem] = []
    @State private var index = 0
    @State private var given = ""
    @State private var checked = false
    @State private var lastCorrect: Bool?
    @State private var flashcardRevealed = false
    @State private var gradedAgain: Set<String> = []
    @State private var requeued: Set<String> = []
    @State private var gradeCounts: [SRSGrade: Int] = [:]
    @State private var answered = 0
    @State private var correctCount = 0
    @State private var newLeeches = 0
    @State private var startedAt = Date()
    @State private var finished = false
    @State private var confirmingExit = false
    @State private var xpEarned = 0
    @State private var combo = 0
    @State private var bestCombo = 0
    @State private var recorded = false
    @State private var conceptStats: [String: (correct: Int, total: Int)] = [:]
    @State private var noteText = ""
    @State private var showingNote = false
    @FocusState private var answerFocused: Bool

    private var current: StudyItem? {
        queue.indices.contains(index) ? queue[index] : nil
    }
    private var sessionSeed: String { launch.id.uuidString }
    private var accuracyPercent: Int {
        answered == 0 ? 0
            : Int((Double(correctCount) / Double(answered) * 100).rounded())
    }
    private var elapsedSeconds: Int {
        Int(Date().timeIntervalSince(startedAt))
    }

    var body: some View {
        NavigationStack {
            Group {
                if finished || queue.isEmpty {
                    summary
                } else if let item = current {
                    session(item)
                }
            }
            .background(K.paper.color.ignoresSafeArea())
            .navigationTitle(launch.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(K.paper.color, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        if answered > 0, !finished {
                            confirmingExit = true
                        } else {
                            dismiss()
                        }
                    }
                    .frame(minHeight: 44)
                }
                if let item = current, !finished {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Bookmark", systemImage: "bookmark") {
                                Task {
                                    await learning.toggleBookmark(
                                        deckID: item.deckId,
                                        questionID: item.question.id)
                                }
                            }
                            Button("Add note", systemImage: "note.text") {
                                noteText = learning.deck(id: item.deckId)?
                                    .notes[item.question.id] ?? ""
                                showingNote = true
                            }
                            Button("Suspend card", systemImage: "pause.circle") {
                                Task {
                                    await learning.setSuspended(
                                        deckID: item.deckId,
                                        questionID: item.question.id,
                                        suspended: true)
                                    advance()
                                }
                            }
                        } label: {
                            Label("Card actions", systemImage: "ellipsis.circle")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                }
            }
            .confirmationDialog("End session?", isPresented: $confirmingExit,
                                titleVisibility: .visible) {
                Button("End session") { dismiss() }
                Button("Keep studying", role: .cancel) {}
            } message: {
                Text("Grades you've given so far are kept.")
            }
            .sheet(isPresented: $showingNote) {
                noteSheet
            }
            .onAppear {
                if queue.isEmpty, !finished {
                    queue = launch.items
                    startedAt = Date()
                    if queue.isEmpty { finished = true }
                }
            }
        }
    }

    private var noteSheet: some View {
        NavigationStack {
            Form {
                TextField("Private note", text: $noteText, axis: .vertical)
                    .frame(minHeight: 80)
            }
            .navigationTitle("Card note")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingNote = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let item = current {
                            Task {
                                await learning.setNote(
                                    deckID: item.deckId,
                                    questionID: item.question.id, note: noteText)
                            }
                        }
                        showingNote = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private func session(_ item: StudyItem) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        MonoCount(text: "\(index + 1) / \(queue.count)",
                                  size: .footnote)
                        Spacer()
                        MonoCount(text: item.deckTitle, size: .caption)
                    }
                    ProgressRule(fraction: queue.isEmpty ? 0
                                 : Double(index) / Double(queue.count))
                    QuestionAnswerView(
                        question: item.question,
                        presentation: .make(question: item.question,
                                            sessionSeed: sessionSeed),
                        given: $given,
                        revealed: checked,
                        correct: lastCorrect,
                        flashcardRevealed: $flashcardRevealed)
                    if let hint = item.question.hint, !hint.isEmpty, !checked {
                        DisclosureGroup("Hint") {
                            Text(hint).font(.subheadline)
                                .foregroundStyle(K.mutedInk.color)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(K.ink.color)
                    }
                }
                .padding(16)
            }
            bottomBar(item)
        }
    }

    @ViewBuilder
    private func bottomBar(_ item: StudyItem) -> some View {
        VStack(spacing: 10) {
            if item.question.type == .flashcard, !flashcardRevealed {
                PrimaryButton(title: "Show answer") {
                    flashcardRevealed = true
                }
            } else if !checked, item.question.type != .flashcard {
                PrimaryButton(title: "Check") { check(item) }
                    .disabled(given.trimmingCharacters(
                        in: .whitespaces).isEmpty)
            } else {
                gradeBar(item)
            }
        }
        .padding(16)
        .background(K.paper.color)
        .overlay(alignment: .top) {
            Rectangle().fill(K.hairline.color).frame(height: 1)
        }
    }

    @ViewBuilder
    private func gradeBar(_ item: StudyItem) -> some View {
        if launch.mode == .cram {
            HStack(spacing: 10) {
                SecondaryButton(title: "Missed it") { cramGrade(correct: false) }
                PrimaryButton(title: "Got it") { cramGrade(correct: true) }
            }
            Text("Cram mode does not change your review schedule.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        } else {
            let grades: [(SRSGrade, String)] = [
                (.again, "Again"), (.hard, "Hard"),
                (.good, "Good"), (.easy, "Easy"),
            ]
            if dynamicTypeSize >= .xxxLarge {
                LazyVGrid(columns: [GridItem(.flexible()),
                                    GridItem(.flexible())], spacing: 10) {
                    ForEach(grades, id: \.0) { grade, label in
                        gradeButton(item, grade: grade, label: label)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ForEach(grades, id: \.0) { grade, label in
                        gradeButton(item, grade: grade, label: label)
                    }
                }
            }
        }
    }

    private func gradeButton(_ item: StudyItem, grade: SRSGrade,
                             label: String) -> some View {
        let card = learning.deck(id: item.deckId)?.srs[item.question.id]
            ?? item.card
        let interval = SrsEngine.previewInterval(
            card: card, grade: grade, config: learning.srsConfig)
        return Button {
            applyGrade(item, grade: grade)
        } label: {
            VStack(spacing: 2) {
                Text(label).font(.headline)
                Text(SrsEngine.formatInterval(days: interval))
                    .font(DesignTokens.Typography.mono(12))
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(
                grade == .again ? K.coralInk.color : K.hairlineStrong.color,
                lineWidth: grade == .again ? 2 : 1))
            .foregroundStyle(grade == .again ? K.coralInk.color : K.ink.color)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Grade \(label)")
        .accessibilityHint("Next review in "
                           + SrsEngine.formatInterval(days: interval))
    }

    private func check(_ item: StudyItem) {
        lastCorrect = Grading.check(item.question, given: given)
        checked = true
        answerFocused = true
    }

    private func applyGrade(_ item: StudyItem, grade: SRSGrade) {
        let correct = grade != .again
        answered += 1
        if correct { correctCount += 1 }
        // Phase 6 XP: web xpForReviewGrade by recall strength.
        if productivity.settings.xpEnabled {
            xpEarned += Gamification.xpForReviewGrade(
                grade, difficulty: item.question.difficulty)
        }
        combo = correct ? combo + 1 : 0
        bestCombo = max(bestCombo, combo)
        if let concept = item.question.concept, !concept.isEmpty {
            let previous = conceptStats[concept] ?? (0, 0)
            conceptStats[concept] = (
                previous.correct + (correct ? 1 : 0),
                previous.total + 1)
        }
        gradeCounts[grade, default: 0] += 1
        let key = item.id
        let capped = SrsEngine.capRetryGrade(
            grade, gradedAgainThisRound: gradedAgain.contains(key)
                && requeued.contains(key))
        if grade == .again {
            gradedAgain.insert(key)
            if !requeued.contains(key) {
                requeued.insert(key)
                queue.append(item)
            }
        }
        if let capped {
            Task {
                let before = learning.deck(id: item.deckId)?
                    .srs[item.question.id]?.lapses ?? 0
                let card = await learning.grade(
                    deckID: item.deckId, questionID: item.question.id,
                    grade: capped)
                if before < SrsEngine.leechThreshold,
                   (card?.lapses ?? 0) >= SrsEngine.leechThreshold {
                    newLeeches += 1
                }
            }
        }
        advance()
    }

    private func cramGrade(correct: Bool) {
        answered += 1
        if let item = current {
            if productivity.settings.xpEnabled, correct {
                xpEarned += Gamification.xpForAnswer(
                    correct: true, skipped: false,
                    difficulty: item.question.difficulty, combo: combo)
            }
            combo = correct ? combo + 1 : 0
            bestCombo = max(bestCombo, combo)
            if let concept = item.question.concept, !concept.isEmpty {
                let previous = conceptStats[concept] ?? (0, 0)
                conceptStats[concept] = (
                    previous.correct + (correct ? 1 : 0),
                    previous.total + 1)
            }
        }
        if correct {
            correctCount += 1
        } else if let item = current, !requeued.contains(item.id) {
            requeued.insert(item.id)
            queue.append(item)
        }
        advance()
    }

    private func advance() {
        given = ""
        checked = false
        lastCorrect = nil
        flashcardRevealed = false
        if index + 1 >= queue.count {
            finished = true
            recordFinishedSession()
        } else {
            index += 1
        }
    }

    /// Fold the finished session into progress/history exactly
    /// once (web recordSession). Cram counts as study; its SRS
    /// schedule stays untouched.
    private func recordFinishedSession() {
        guard !recorded, answered > 0 else { return }
        recorded = true
        let input = SessionRecordInput(
            mode: "study", deckTitles: [launch.title],
            answered: answered, correct: correctCount, skipped: 0,
            durationMs: elapsedSeconds * 1000, xpEarned: xpEarned,
            bestCombo: bestCombo, conceptStats: conceptStats)
        Task {
            await productivity.loadIfNeeded()
            await productivity.recordSession(
                input, decks: learning.decks)
        }
    }

    private var summary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ZStack(alignment: .leading) {
                    DotGridBackground().frame(height: 64)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(queue.isEmpty ? "Nothing to study"
                             : "Session summary")
                            .font(DesignTokens.Typography.display(30))
                            .accessibilityAddTraits(.isHeader)
                        Rectangle().fill(K.coralInk.color)
                            .frame(width: 64, height: 3)
                    }
                    .foregroundStyle(K.ink.color)
                }
                if queue.isEmpty {
                    EmptyStateView(
                        title: "Nothing to study here",
                        message: "Cards show up when they're due or new.")
                } else {
                    HeroCard {
                        VStack(alignment: .leading, spacing: 10) {
                            MonoCount(text: "\(correctCount) / \(answered) correct",
                                      size: .largeTitle)
                            Text(answered == 0 ? "No cards graded."
                                 : "\(accuracyPercent)% accuracy · "
                                   + "\(elapsedSeconds)s · "
                                     + "+\(xpEarned) XP")
                                .foregroundStyle(K.ink.color)
                            if launch.mode == .study {
                                Text("Again \(gradeCounts[.again] ?? 0) · "
                                     + "Hard \(gradeCounts[.hard] ?? 0) · "
                                     + "Good \(gradeCounts[.good] ?? 0) · "
                                     + "Easy \(gradeCounts[.easy] ?? 0)")
                                    .font(.subheadline)
                                    .foregroundStyle(K.mutedInk.color)
                            }
                            if newLeeches > 0 {
                                Text("\(newLeeches) card\(newLeeches == 1 ? "" : "s") "
                                     + "reached 3 lapses and "
                                     + "\(newLeeches == 1 ? "was" : "were") "
                                     + "flagged as leeches.")
                                    .font(.subheadline)
                                    .foregroundStyle(K.coralInk.color)
                            }
                            if launch.mode == .cram {
                                Text("Schedule untouched.")
                                    .font(.subheadline)
                                    .foregroundStyle(K.mutedInk.color)
                            }
                        }
                    }
                }
                PrimaryButton(title: "Done") { dismiss() }
            }
            .padding(16)
        }
    }
}

/// Cram setup sheet (UI draft 2.8): deck scope, count, order.
struct CramSetupSheet: View {
    @EnvironmentObject private var learning: LearningStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDeckIds: Set<String> = []
    @State private var count = 20
    @State private var order: CramEngine.Order = .random
    @State private var launch: StudyLaunch?

    var body: some View {
        NavigationStack {
            Form {
                Section("Decks") {
                    ForEach(learning.decks) { deck in
                        Toggle(deck.title, isOn: Binding(
                            get: { selectedDeckIds.contains(deck.id) },
                            set: { on in
                                if on { selectedDeckIds.insert(deck.id) }
                                else { selectedDeckIds.remove(deck.id) }
                            }))
                        .frame(minHeight: 44)
                    }
                }
                Section("Cards") {
                    Picker("Count", selection: $count) {
                        ForEach(CramEngine.counts, id: \.self) { value in
                            Text(value == 0 ? "All" : "\(value)").tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    Picker("Order", selection: $order) {
                        ForEach(CramEngine.Order.allCases, id: \.rawValue) {
                            Text($0.label).tag($0)
                        }
                    }
                    .frame(minHeight: 44)
                }
                Text("Cram mode does not change your review schedule.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
                PrimaryButton(title: "Start cram") {
                    launch = StudyLaunch(
                        title: "Cram",
                        items: CramEngine.buildQueue(
                            decks: learning.decks,
                            deckIds: Array(selectedDeckIds),
                            order: order, count: count),
                        mode: .cram)
                }
                .disabled(selectedDeckIds.isEmpty)
                .listRowBackground(Color.clear)
            }
            .font(DesignTokens.Typography.body())
            .navigationTitle("Cram mode")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                if selectedDeckIds.isEmpty {
                    selectedDeckIds = Set(learning.decks.map(\.id))
                }
            }
            .fullScreenCover(item: $launch) { item in
                StudySessionView(launch: item)
            }
        }
    }
}
