import SwiftUI
import Charts

/// Daily Review / Weak Spots / Leeches (UI draft 2.8) and the Home
/// dashboard hero wired to real counts (2.3). Overdue first, new cards
/// capped; suspended excluded except in the leech list.
struct ReviewView: View {
    @EnvironmentObject private var learning: LearningStore
    @State private var segment = 0
    @State private var scopeDeckId: String?
    @State private var launch: StudyLaunch?
    @State private var showingCram = false
    @State private var editingQuestion: EditingTarget?

    struct EditingTarget: Identifiable {
        var deckID: String
        var question: QuestionModel
        var id: String { "\(deckID)/\(question.id)" }
    }

    private var scopedDecks: [DeckModel] {
        guard let scopeDeckId else { return learning.decks }
        return learning.decks.filter { $0.id == scopeDeckId }
    }
    private var queue: SrsEngine.DailyReviewQueue {
        SrsEngine.buildDailyReviewQueue(
            decks: scopedDecks, now: LearningStore.nowMs,
            cap: learning.srsConfig.dailyNewCardCap)
    }

    var body: some View {
        LearningScreen("Review") {
            if learning.decks.isEmpty && !learning.isLoading {
                EmptyStateView(title: "No decks to review yet",
                               message: "Create a deck in Library or import "
                                   + "a backup.")
            } else {
                hero
                scopeRow
                capRow
                Picker("Section", selection: $segment) {
                    Text("Queue").tag(0)
                    Text("Weak spots").tag(1)
                    Text("Leeches").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel("Review section")
                switch segment {
                case 1: weakList
                case 2: leechList
                default: queueList
                }
                HStack(spacing: 12) {
                    PrimaryButton(title: "Start review") {
                        launch = StudyLaunch(title: "Daily Review",
                                             items: queue.queue,
                                             mode: .study)
                    }
                    .disabled(queue.queue.isEmpty)
                    SecondaryButton(title: "Cram mode") {
                        showingCram = true
                    }
                }
            }
        }
        .task { await learning.loadIfNeeded() }
        .fullScreenCover(item: $launch) { item in
            StudySessionView(launch: item)
        }
        .sheet(isPresented: $showingCram) { CramSetupSheet() }
        .sheet(item: $editingQuestion) { target in
            QuestionEditorSheet(deckID: target.deckID,
                                question: target.question)
        }
    }

    private var hero: some View {
        HeroCard {
            VStack(alignment: .leading, spacing: 8) {
                MonoCount(text: "\(queue.queue.count) due", size: .largeTitle)
                Text(queue.queue.isEmpty
                     ? "All caught up. Nothing is due today."
                     : "\(queue.overdueReviews) overdue · "
                        + "\(queue.newIncluded) new. Overdue cards come "
                        + "first, then new cards.")
                    .foregroundStyle(K.ink.color)
                if queue.deferredNew > 0 {
                    Text("\(queue.deferredNew) new card"
                         + "\(queue.deferredNew == 1 ? "" : "s") held back "
                         + "by your daily cap — "
                         + "\(queue.deferredNew == 1 ? "it waits" : "they wait") "
                         + "for tomorrow's review.")
                        .font(.subheadline).foregroundStyle(K.mutedInk.color)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Daily Review. \(queue.queue.count) due, "
            + "\(queue.overdueReviews) overdue, \(queue.newIncluded) new.")
    }

    private var scopeRow: some View {
        Menu {
            Button("All decks") { scopeDeckId = nil }
            ForEach(learning.decks) { deck in
                Button(deck.title) { scopeDeckId = deck.id }
            }
        } label: {
            Label(scopeDeckId.flatMap { learning.deck(id: $0)?.title }
                  ?? "All decks", systemImage: "line.3.horizontal.decrease")
                .frame(minHeight: 44)
        }
        .accessibilityLabel("Review scope")
    }

    private var capRow: some View {
        HStack(spacing: 12) {
            Text("New cards today: \(queue.newIncluded) of your daily limit "
                 + "(\(learning.srsConfig.dailyNewCardCap))")
                .font(.subheadline).foregroundStyle(K.mutedInk.color)
            Spacer()
            Stepper("Daily new-card cap",
                    value: Binding(
                        get: { learning.srsConfig.dailyNewCardCap },
                        set: { value in
                            Task { await learning.setDailyNewCardCap(value) }
                        }),
                    in: SrsEngine.dailyNewCardCapMin...SrsEngine.dailyNewCardCapMax)
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityLabel("Daily new-card cap, "
                    + "\(learning.srsConfig.dailyNewCardCap)")
        }
    }

    @ViewBuilder
    private var queueList: some View {
        let now = LearningStore.nowMs
        ForEach(scopedDecks) { deck in
            let stats = SrsEngine.deckStats(deck: deck, now: now)
            DraftRow(title: deck.title,
                     detail: "overdue \(stats.dueReview) · new \(stats.fresh)",
                     systemImage: "rectangle.stack")
        }
        let forecast = SrsEngine.forecast(
            decks: scopedDecks, days: 7, now: now,
            newCardCap: learning.srsConfig.dailyNewCardCap)
        SectionHead(title: "Next 7 days")
        Chart(forecast) { day in
            BarMark(x: .value("Day", day.label),
                    y: .value("Cards", day.count))
                .foregroundStyle(day.isToday ? K.coralInk.color : K.grape.color)
        }
        .frame(height: 120)
        .accessibilityLabel("Forecast: " + forecast
            .map { "\($0.label) \($0.count)" }.joined(separator: ", "))
    }

    @ViewBuilder
    private var weakList: some View {
        let weak = SrsEngine.collectWeak(decks: scopedDecks, limit: 60)
        if weak.isEmpty {
            EmptyStateView(title: "No weak spots",
                           message: "Cards you lapse or barely recall "
                               + "show up here, weakest first.")
        } else {
            ForEach(weak) { item in
                DraftRow(title: item.question.prompt,
                         detail: "\(item.deckTitle) · "
                             + "\(item.card?.lapses ?? 0) lapses",
                         systemImage: "exclamationmark.triangle")
            }
            PrimaryButton(title: "Drill weakest \(min(5, weak.count))") {
                launch = StudyLaunch(
                    title: "Leech drill",
                    items: SrsEngine.leechDrill(decks: scopedDecks),
                    mode: .study)
            }
            SecondaryButton(title: "Study all weak spots") {
                launch = StudyLaunch(title: "Weak spots", items: weak,
                                     mode: .study)
            }
        }
    }

    @ViewBuilder
    private var leechList: some View {
        let leeches = SrsEngine.collectLeeches(decks: scopedDecks)
        let active = leeches.filter { !$0.suspended }
        let paused = leeches.filter(\.suspended)
        if leeches.isEmpty {
            EmptyStateView(title: "No leeches",
                           message: "Cards that you get wrong 3 times "
                               + "show up here.")
        }
        ForEach(active) { leech in
            leechRow(leech)
        }
        if !active.isEmpty {
            Button("Suspend all leeches", role: .destructive) {
                Task {
                    for deck in scopedDecks {
                        let ids = active.filter { $0.item.deckId == deck.id }
                            .map(\.item.question.id)
                        if !ids.isEmpty {
                            await learning.suspendAll(deckID: deck.id,
                                                      questionIDs: ids)
                        }
                    }
                }
            }
            .frame(minHeight: 44)
        }
        if !paused.isEmpty {
            SectionHead(title: "Suspended")
            ForEach(paused) { leech in
                leechRow(leech)
            }
        }
    }

    private func leechRow(_ leech: SrsEngine.LeechItem) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(leech.item.question.prompt)
                    .font(.body).foregroundStyle(K.ink.color)
                    .lineLimit(2)
                MonoCount(text: "\(leech.item.deckTitle) · "
                          + "\(leech.lapses) lapses"
                          + (leech.suspended ? " · suspended" : ""),
                          size: .caption)
            }
            Spacer()
            Button(leech.suspended ? "Unsuspend" : "Suspend") {
                Task {
                    await learning.setSuspended(
                        deckID: leech.item.deckId,
                        questionID: leech.item.question.id,
                        suspended: !leech.suspended)
                }
            }
            .frame(minHeight: 44)
            Button("Edit") {
                editingQuestion = EditingTarget(
                    deckID: leech.item.deckId,
                    question: leech.item.question)
            }
            .frame(minHeight: 44)
            .accessibilityLabel("Edit card \(leech.item.question.prompt)")
        }
        .frame(minHeight: 56)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Home dashboard (Phase 6: real progress/analytics)

struct DashboardView: View {
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var courses: CourseStore
    @State private var launch: StudyLaunch?
    @State private var showingCram = false

    private var queue: SrsEngine.DailyReviewQueue {
        SrsEngine.buildDailyReviewQueue(
            decks: learning.decks, now: LearningStore.nowMs,
            cap: learning.srsConfig.dailyNewCardCap)
    }
    private var level: Gamification.LevelInfo {
        Gamification.levelFromXp(productivity.progress.xp)
    }
    private var nextClass: (slot: TimetableSlotModel, isNow: Bool)? {
        let calendar = Calendar.current
        let now = Date()
        return Timetable.currentSlot(
            productivity.timetable,
            day: Timetable.mondayIndex(for: now),
            minutes: calendar.component(.hour, from: now) * 60
                + calendar.component(.minute, from: now))
    }

    var body: some View {
        LearningScreen("Home") {
            HeroCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Level \(level.level)")
                            .font(DesignTokens.Typography.display(
                                28, relativeTo: .title))
                            .foregroundStyle(K.ink.color)
                        Spacer()
                        MonoCount(text: "STREAK "
                                  + "\(productivity.progress.streak)")
                    }
                    MonoCount(text: "\(level.intoLevel) / "
                              + "\(level.needed) XP · today "
                              + "\(productivity.todayCount)/"
                              + "\(productivity.settings.dailyGoal)")
                    ProgressRule(fraction: level.pct / 100)
                    if learning.decks.isEmpty && !learning.isLoading {
                        Text("Nothing to review yet. Create a deck in "
                             + "Library, or import a backup.")
                            .foregroundStyle(K.ink.color)
                    } else if queue.queue.isEmpty {
                        Text("All caught up. Nothing is due today.")
                            .foregroundStyle(K.ink.color)
                        SecondaryButton(title: "Cram mode") {
                            showingCram = true
                        }
                    } else {
                        Text("\(queue.queue.count) due · "
                             + "\(queue.overdueReviews) overdue · "
                             + "\(queue.newIncluded) new")
                            .foregroundStyle(K.ink.color)
                        PrimaryButton(title: "Start review") {
                            launch = StudyLaunch(
                                title: "Daily Review",
                                items: queue.queue, mode: .study)
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)

            if let nextClass {
                NavigationLink { TimetableView() } label: {
                    DraftRow(
                        title: "\(nextClass.isNow ? "Now" : "Next"): "
                            + nextClass.slot.title,
                        detail: "\(Timetable.dayNames[nextClass.slot.day])"
                            + " · "
                            + "\(Timetable.prettyTime(nextClass.slot.start))"
                            + "–"
                            + "\(Timetable.prettyTime(nextClass.slot.end))",
                        systemImage: "calendar")
                }
                .buttonStyle(.plain)
            }

            let recent = learning.decks
                .sorted { ($0.lastStudiedAt ?? $0.createdAt)
                    > ($1.lastStudiedAt ?? $1.createdAt) }
                .prefix(3)
            if !recent.isEmpty {
                SectionHead(title: "Continue studying")
                ForEach(Array(recent)) { deck in
                    let stats = SrsEngine.deckStats(
                        deck: deck, now: LearningStore.nowMs)
                    NavigationLink {
                        DeckDetailView(deckID: deck.id)
                    } label: {
                        StickerCard(
                            title: deck.title,
                            detail: "\(deck.masteredIds.count) / "
                                + "\(deck.questions.count) MASTERED · "
                                + "\(stats.due) DUE")
                    }
                    .buttonStyle(.plain)
                }
            }

            if !courses.courses.isEmpty {
                SectionHead(title: "Courses")
                ForEach(Array(courses.courses.prefix(3))) { course in
                    NavigationLink { CourseListView() } label: {
                        DraftRow(
                            title: course.title,
                            detail: "\(course.allLessons.count) lessons"
                                + " · \(course.questionCount) questions",
                            systemImage: "graduationcap")
                    }
                    .buttonStyle(.plain)
                }
            }

            let weak = SrsEngine.collectWeak(decks: learning.decks,
                                             limit: 3)
            if !weak.isEmpty {
                SectionHead(title: "Weak spots")
                ForEach(weak) { item in
                    DraftRow(title: item.question.prompt,
                             detail: "\(item.card?.lapses ?? 0) lapses",
                             systemImage: "exclamationmark.triangle")
                }
            }

            SectionHead(title: "Today")
            NavigationLink { ProgressHomeView() } label: {
                DraftRow(title: "Progress",
                         detail: "Analytics · achievements · history",
                         systemImage: "chart.bar")
            }
            .buttonStyle(.plain)
            NavigationLink { FocusTimerView() } label: {
                DraftRow(title: "Focus timer", detail: "25 min rounds",
                         systemImage: "timer")
            }
            .buttonStyle(.plain)
            NavigationLink { JournalView() } label: {
                DraftRow(title: "Journal and mood",
                         detail: "\(productivity.journal.count) entries",
                         systemImage: "book.closed")
            }
            .buttonStyle(.plain)
            NavigationLink { PromptForgeView() } label: {
                DraftRow(title: "Prompt Forge",
                         detail: "Make decks with your own LLM",
                         systemImage: "sparkles")
            }
            .buttonStyle(.plain)
            NavigationLink { PrintStudioView() } label: {
                DraftRow(title: "Print studio",
                         detail: "Flashcards · exams · cheat sheets",
                         systemImage: "printer")
            }
            .buttonStyle(.plain)
        }
        .task {
            await learning.loadIfNeeded()
            await productivity.loadIfNeeded()
            await courses.loadIfNeeded()
            await productivity.seedDemoIfRequested(decks: learning.decks)
        }
        .fullScreenCover(item: $launch) { item in
            StudySessionView(launch: item)
        }
        .sheet(isPresented: $showingCram) { CramSetupSheet() }
    }
}
