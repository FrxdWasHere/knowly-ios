import Charts
import SwiftUI

/// Phase 6 Progress home + sub-screens (UI draft 2.15), wired to
/// real progress/history/journal/timetable/gradebook data.
/// Bound Edition + homepage accents; mono counts; no demo data.

struct ProgressHomeView: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var learning: LearningStore

    private var level: Gamification.LevelInfo {
        Gamification.levelFromXp(productivity.progress.xp)
    }

    var body: some View {
        LearningScreen("Progress") {
            HeroCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Level \(level.level)")
                        .font(DesignTokens.Typography.display(28,
                                                              relativeTo: .title))
                        .foregroundStyle(K.ink.color)
                    MonoCount(text: "\(level.intoLevel) / \(level.needed) XP"
                              + " · \(productivity.progress.xp) total"
                              + " · Streak \(productivity.progress.streak) "
                              + "day\(productivity.progress.streak == 1 ? "" : "s")")
                    ProgressRule(fraction: level.pct / 100)
                    Text("Today: \(productivity.todayCount) / "
                         + "\(productivity.settings.dailyGoal) questions · "
                         + "\(productivity.progress.totalAnswered) answered "
                         + "all time · "
                         + "\(Int(productivity.progress.accuracy.rounded()))% "
                         + "accuracy")
                        .font(.subheadline).foregroundStyle(K.mutedInk.color)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "Level \(level.level). \(level.intoLevel) of "
                + "\(level.needed) XP. Streak "
                + "\(productivity.progress.streak) days.")

            if productivity.backfilledPhase3 {
                ErrorBanner(message: "Your earlier quiz history was "
                            + "counted into XP and totals when Progress "
                            + "first opened — XP replayed from your "
                            + "stored answers, nothing invented.")
            }
            if let error = productivity.errorMessage {
                ErrorBanner(message: error)
            }

            SectionHead(title: "Your study")
            navRow("Analytics", detail: "Cards, accuracy, time",
                   image: "chart.bar") { AnalyticsView() }
            navRow("Achievements",
                   detail: "\(productivity.progress.unlockedAchievements.count)"
                       + " / \(Gamification.achievements.count) earned",
                   image: "trophy") { AchievementsView() }
            navRow("Study history",
                   detail: "\(productivity.history.count) sessions",
                   image: "clock.arrow.circlepath") { HistoryView() }
            navRow("Journal and mood",
                   detail: "\(productivity.journal.count) entries",
                   image: "book.closed") { JournalView() }
            navRow("Timetable",
                   detail: "\(productivity.timetable.count) blocks · "
                       + "\(Timetable.totalHours(productivity.timetable)) h/week",
                   image: "calendar") { TimetableView() }
            navRow("Goals",
                   detail: "Daily goal \(productivity.settings.dailyGoal)",
                   image: "target") { GoalsView() }
            navRow("Gradebook", detail: "Averages by subject and deck",
                   image: "graduationcap") { GradebookView() }
            navRow("Question bank",
                   detail: "\(learning.decks.reduce(0) { $0 + $1.questions.count }) questions",
                   image: "tray.full") { QuestionBankView() }
            navRow("Bookmarks and notes", detail: "Starred cards, notes",
                   image: "bookmark") { BookmarksHubView() }
            navRow("Focus timer", detail: "Pomodoro rounds",
                   image: "timer") { FocusTimerView() }
        }
        .task {
            await productivity.loadIfNeeded()
            await learning.loadIfNeeded()
            await productivity.seedDemoIfRequested(decks: learning.decks)
            await productivity.flushAchievements(decks: learning.decks)
        }
    }

    private func navRow<Destination: View>(
        _ title: String, detail: String, image: String,
        @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink { destination() } label: {
            DraftRow(title: title, detail: detail, systemImage: image)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("progress.\(title)")
    }
}

// MARK: Analytics

struct AnalyticsView: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @State private var rangeDays = 30
    @State private var showTable = false

    private var series: [AnalyticsDay] {
        Analytics.series(progress: productivity.progress,
                         history: productivity.history,
                         rangeDays: rangeDays)
    }
    private var hasData: Bool { series.contains { $0.cards > 0 } }

    var body: some View {
        LearningScreen("Analytics") {
            Picker("Range", selection: $rangeDays) {
                Text("7 days").tag(7)
                Text("30 days").tag(30)
                Text("90 days").tag(90)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Analytics range")

            if !hasData {
                EmptyStateView(
                    title: "Not enough data yet",
                    message: "Not enough data for a chart yet. Study "
                        + "for a few days to see trends.")
            } else {
                SectionHead(title: "Cards per day")
                Chart(series) { day in
                    BarMark(x: .value("Day", day.date, unit: .day),
                            y: .value("Cards", day.cards))
                        .foregroundStyle(K.coralInk.color)
                }
                .frame(height: 160)
                .accessibilityLabel("Cards per day chart. "
                                    + "Data table available below.")

                SectionHead(title: "Accuracy")
                Chart(series.filter { $0.accuracy != nil }) { day in
                    LineMark(x: .value("Day", day.date, unit: .day),
                             y: .value("Accuracy", day.accuracy ?? 0))
                        .foregroundStyle(K.grape.color)
                    PointMark(x: .value("Day", day.date, unit: .day),
                              y: .value("Accuracy", day.accuracy ?? 0))
                        .foregroundStyle(K.grape.color)
                }
                .chartYScale(domain: 0...100)
                .frame(height: 160)
                .accessibilityLabel("Accuracy percent chart. "
                                    + "Data table available below.")

                SectionHead(title: "Time studied (minutes)")
                Chart(series) { day in
                    BarMark(x: .value("Day", day.date, unit: .day),
                            y: .value("Minutes", day.minutes))
                        .foregroundStyle(K.grape.color)
                }
                .frame(height: 140)
                .accessibilityLabel("Minutes studied per day chart. "
                                    + "Data table available below.")

                let mix = Analytics.gradeMix(
                    results: productivity.results)
                if !mix.isEmpty {
                    SectionHead(title: "Quiz grade mix")
                    ForEach(mix, id: \.grade) { entry in
                        HStack {
                            Text(entry.grade)
                                .font(DesignTokens.Typography.mono())
                                .foregroundStyle(K.ink.color)
                            ProgressRule(
                                fraction: Double(entry.count)
                                    / Double(max(1, productivity
                                        .results.count)))
                            MonoCount(text: "\(entry.count)",
                                      size: .footnote)
                        }
                        .frame(minHeight: 32)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            "Grade \(entry.grade): \(entry.count) quizzes")
                    }
                }

                Toggle("Show data table", isOn: $showTable)
                    .frame(minHeight: 44)
                if showTable {
                    ForEach(series.reversed()) { day in
                        HStack {
                            MonoCount(text: day.dayKey, size: .footnote)
                            Spacer()
                            Text("\(day.cards) cards · "
                                 + (day.accuracy.map {
                                     "\(Int($0.rounded()))%"
                                 } ?? "—")
                                 + " · \(Int(day.minutes.rounded())) min")
                                .font(.footnote)
                                .foregroundStyle(K.ink.color)
                        }
                        .frame(minHeight: 32)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .task { await productivity.loadIfNeeded() }
    }
}

// MARK: Achievements

struct AchievementsView: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var learning: LearningStore

    var body: some View {
        LearningScreen("Achievements") {
            let unlocked = Set(
                productivity.progress.unlockedAchievements)
            LazyVGrid(columns: [GridItem(.flexible()),
                                GridItem(.flexible())],
                      spacing: 12) {
                ForEach(Gamification.achievements) { achievement in
                    let earned = unlocked.contains(achievement.id)
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: earned
                              ? achievement.systemImage + ".fill"
                              : achievement.systemImage)
                            .font(.title2)
                            .foregroundStyle(earned ? K.coralInk.color
                                             : K.mutedInk.color)
                            .accessibilityHidden(true)
                        Text(achievement.name)
                            .font(.headline).foregroundStyle(K.ink.color)
                        Text(earned ? "Earned" : "Locked")
                            .font(.caption.monospaced())
                            .foregroundStyle(K.mutedInk.color)
                        Text(achievement.description)
                            .font(.footnote)
                            .foregroundStyle(K.mutedInk.color)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(earned ? K.ink.color : K.hairline.color,
                                lineWidth: 1))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(
                        "\(achievement.name). "
                        + (earned ? "Earned. " : "Locked. ")
                        + achievement.description)
                }
            }
        }
        .task {
            await productivity.loadIfNeeded()
            await learning.loadIfNeeded()
            await productivity.flushAchievements(decks: learning.decks)
        }
    }
}

// MARK: Study history

struct HistoryView: View {
    @EnvironmentObject private var productivity: ProductivityStore

    private var grouped: [(day: String, entries: [SessionSummaryModel])] {
        Dictionary(grouping: productivity.history) { entry in
            DayKey.key(for: Date(
                timeIntervalSince1970: entry.date / 1000))
        }
        .sorted { $0.key > $1.key }
        .map { (day: $0.key, entries: $0.value) }
    }

    var body: some View {
        LearningScreen("Study history") {
            if productivity.history.isEmpty {
                EmptyStateView(
                    title: "No study history yet",
                    message: "No study history yet. Finish a session "
                        + "and it shows up here.")
            } else {
                ForEach(grouped, id: \.day) { group in
                    SectionHead(title: group.day)
                    ForEach(group.entries) { entry in
                        DraftRow(
                            title: entry.deckTitles.isEmpty
                                ? (entry.mode == "quiz" ? "Quiz"
                                   : "Study session")
                                : entry.deckTitles.joined(separator: ", "),
                            detail: "\(entry.answered) cards · "
                                + "\(entry.percentage)% · "
                                + "\(entry.durationMs / 60000) min · "
                                + "+\(entry.xpEarned) XP",
                            systemImage: entry.mode == "quiz"
                                ? "checkmark.circle" : "rectangle.stack")
                    }
                }
            }
        }
        .task { await productivity.loadIfNeeded() }
    }
}

// MARK: Journal and mood

struct JournalView: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @State private var title = ""
    @State private var bodyText = ""
    @State private var mood: JournalMood = .good
    @State private var tagText = ""
    @State private var search = ""
    @State private var moodFilter: JournalMood?
    @State private var editing: JournalEntryModel?

    private var shown: [JournalEntryModel] {
        productivity.journal.filter { entry in
            if let moodFilter, entry.mood != moodFilter { return false }
            if search.isEmpty { return true }
            let needle = search.lowercased()
            return entry.title.lowercased().contains(needle)
                || entry.body.lowercased().contains(needle)
                || entry.tags.contains {
                    $0.lowercased().contains(needle)
                }
        }
    }

    var body: some View {
        LearningScreen("Journal and mood") {
            SectionHead(title: editing == nil ? "New entry" : "Edit entry")
            TextField("Title", text: $title)
                .frame(minHeight: 44)
                .accessibilityLabel("Journal title")
            Picker("Mood", selection: $mood) {
                ForEach(JournalMood.allCases) { value in
                    Text(value.label).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Mood")
            TextEditor(text: $bodyText)
                .frame(height: 110)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.hairline.color))
                .accessibilityLabel("Journal entry text")
            TextField("Tags (comma separated)", text: $tagText)
                .frame(minHeight: 44)
                .accessibilityLabel("Journal tags")
            PrimaryButton(title: editing == nil ? "Add entry"
                          : "Save entry") {
                let tags = tagText.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                Task {
                    if let editing {
                        await productivity.updateJournalEntry(
                            id: editing.id, title: title,
                            body: bodyText, mood: mood, tags: tags)
                    } else {
                        await productivity.addJournalEntry(
                            title: title, body: bodyText, mood: mood,
                            tags: tags)
                    }
                    title = ""; bodyText = ""; tagText = ""
                    mood = .good; editing = nil
                }
            }
            if editing != nil {
                SecondaryButton(title: "Cancel editing") {
                    editing = nil; title = ""; bodyText = ""; tagText = ""
                }
            }

            if productivity.journal.count >= 2 {
                SectionHead(title: "Mood trend")
                Chart(Array(productivity.journal.reversed())) { entry in
                    LineMark(
                        x: .value("Date", Date(
                            timeIntervalSince1970:
                                entry.createdAt / 1000), unit: .day),
                        y: .value("Mood", entry.mood.score))
                        .foregroundStyle(K.grape.color)
                    PointMark(
                        x: .value("Date", Date(
                            timeIntervalSince1970:
                                entry.createdAt / 1000), unit: .day),
                        y: .value("Mood", entry.mood.score))
                        .foregroundStyle(K.grape.color)
                }
                .chartYScale(domain: 1...4)
                .frame(height: 120)
                .accessibilityLabel("Mood trend, Rough to Great")
            }

            SectionHead(title: "Entries")
            TextField("Search entries, tags or notes", text: $search)
                .frame(minHeight: 44)
                .accessibilityLabel("Search journal")
            Picker("Mood filter", selection: $moodFilter) {
                Text("All").tag(JournalMood?.none)
                ForEach(JournalMood.allCases) { value in
                    Text(value.label).tag(JournalMood?.some(value))
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Filter by mood")

            if shown.isEmpty {
                EmptyStateView(title: "No entries yet",
                               message: "No entries yet.")
            } else {
                ForEach(shown) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.title).font(.headline)
                                .foregroundStyle(K.ink.color)
                            Spacer()
                            MonoCount(text: entry.mood.label.uppercased(),
                                      size: .footnote)
                        }
                        if !entry.body.isEmpty {
                            Text(entry.body).font(.subheadline)
                                .foregroundStyle(K.ink.color)
                        }
                        Text(DayKey.key(for: Date(
                            timeIntervalSince1970:
                                entry.createdAt / 1000))
                             + (entry.tags.isEmpty ? ""
                                : " · " + entry.tags
                                    .joined(separator: ", ")))
                            .font(.footnote)
                            .foregroundStyle(K.mutedInk.color)
                        HStack(spacing: 16) {
                            Button("Edit") {
                                editing = entry
                                title = entry.title
                                bodyText = entry.body
                                mood = entry.mood
                                tagText = entry.tags
                                    .joined(separator: ", ")
                            }
                            .frame(minHeight: 44)
                            Button("Delete", role: .destructive) {
                                Task {
                                    await productivity
                                        .deleteJournalEntry(id: entry.id)
                                }
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .contain)
                }
            }
        }
        .task { await productivity.loadIfNeeded() }
    }
}

// MARK: Timetable

struct TimetableView: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @State private var day = Timetable.mondayIndex(for: Date())
    @State private var showingEditor = false
    @State private var editing: TimetableSlotModel?

    private var slots: [TimetableSlotModel] {
        Timetable.slotsForDay(productivity.timetable, day: day)
    }
    private var next: (slot: TimetableSlotModel, isNow: Bool)? {
        let calendar = Calendar.current
        let now = Date()
        let minutes = calendar.component(.hour, from: now) * 60
            + calendar.component(.minute, from: now)
        return Timetable.currentSlot(
            productivity.timetable,
            day: Timetable.mondayIndex(for: now), minutes: minutes)
    }

    var body: some View {
        LearningScreen("Timetable") {
            if let next {
                HeroCard {
                    VStack(alignment: .leading, spacing: 6) {
                        MonoCount(text: next.isNow ? "NOW" : "NEXT UP")
                        Text(next.slot.title)
                            .font(DesignTokens.Typography.title())
                            .foregroundStyle(K.ink.color)
                        Text("\(Timetable.dayNames[next.slot.day]) · "
                             + "\(Timetable.prettyTime(next.slot.start))–"
                             + "\(Timetable.prettyTime(next.slot.end))"
                             + (next.slot.room.map { " · \($0)" } ?? ""))
                            .font(.subheadline)
                            .foregroundStyle(K.mutedInk.color)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { index in
                    let count = Timetable.slotsForDay(
                        productivity.timetable, day: index).count
                    Button {
                        day = index
                    } label: {
                        VStack(spacing: 2) {
                            Text(Timetable.dayShort[index])
                                .font(.caption.weight(
                                    day == index ? .bold : .regular))
                            MonoCount(text: "\(count)", size: .caption)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(day == index ? K.onAccent.color
                                         : K.ink.color)
                        .background(day == index ? K.coralInk.color
                                    : K.surface2.color)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .accessibilityLabel(
                        "\(Timetable.dayNames[index]), \(count) blocks")
                    .accessibilityAddTraits(
                        day == index ? [.isSelected] : [])
                }
            }
            if slots.isEmpty {
                EmptyStateView(
                    title: "No blocks on \(Timetable.dayNames[day])",
                    message: "Add a class block and it repeats weekly. "
                        + "Stand-alone — no calendar integration.")
            } else {
                ForEach(slots) { slot in
                    Button {
                        editing = slot
                        showingEditor = true
                    } label: {
                        DraftRow(
                            title: slot.title,
                            detail: "\(Timetable.prettyTime(slot.start))–"
                                + "\(Timetable.prettyTime(slot.end))"
                                + (slot.room.map { " · \($0)" } ?? "")
                                + (slot.teacher.map { " · \($0)" }
                                   ?? ""),
                            systemImage: "calendar")
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edit block")
                }
            }
            PrimaryButton(title: "Add block") {
                editing = nil
                showingEditor = true
            }
            Text("\(Timetable.totalHours(productivity.timetable)) "
                 + "hours of class a week.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
        .sheet(isPresented: $showingEditor) {
            TimetableEditorSheet(slot: editing, defaultDay: day)
                .environmentObject(productivity)
        }
        .task { await productivity.loadIfNeeded() }
    }
}

struct TimetableEditorSheet: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @Environment(\.dismiss) private var dismiss
    let slot: TimetableSlotModel?
    let defaultDay: Int

    @State private var title = ""
    @State private var subject = ""
    @State private var room = ""
    @State private var teacher = ""
    @State private var day = 0
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var warning: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Block") {
                    TextField("Title", text: $title)
                    TextField("Subject", text: $subject)
                    TextField("Room", text: $room)
                    TextField("Teacher", text: $teacher)
                }
                Section("When (repeats weekly)") {
                    Picker("Day", selection: $day) {
                        ForEach(0..<7, id: \.self) { index in
                            Text(Timetable.dayNames[index]).tag(index)
                        }
                    }
                    DatePicker("Start", selection: $start,
                               displayedComponents: .hourAndMinute)
                    DatePicker("End", selection: $end,
                               displayedComponents: .hourAndMinute)
                }
                if let warning {
                    Section { ErrorBanner(message: warning) }
                }
                if slot != nil {
                    Section {
                        Button("Delete block", role: .destructive) {
                            Task {
                                await productivity.deleteSlot(
                                    id: slot!.id)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle(slot == nil ? "Add block" : "Edit block")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(
                            in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                day = slot?.day ?? defaultDay
                title = slot?.title ?? ""
                subject = slot?.subject ?? ""
                room = slot?.room ?? ""
                teacher = slot?.teacher ?? ""
                if let slot {
                    start = date(fromMinutes:
                        Timetable.toMinutes(slot.start))
                    end = date(fromMinutes:
                        Timetable.toMinutes(slot.end))
                }
            }
        }
    }

    private func date(fromMinutes minutes: Int) -> Date {
        Calendar.current.date(
            bySettingHour: minutes / 60, minute: minutes % 60,
            second: 0, of: Date()) ?? Date()
    }

    private func timeString(_ date: Date) -> String {
        let calendar = Calendar.current
        return Timetable.fromMinutes(
            calendar.component(.hour, from: date) * 60
            + calendar.component(.minute, from: date))
    }

    private func save() {
        var payload = slot?.payload ?? .object([:])
        if slot == nil {
            payload.set("id", .string(UUID().uuidString))
        }
        payload.set("day", .number(Double(day)))
        payload.set("start", .string(timeString(start)))
        payload.set("end", .string(timeString(end)))
        payload.set("title", .string(title))
        payload.set("subject", subject.isEmpty ? nil : .string(subject))
        payload.set("room", room.isEmpty ? nil : .string(room))
        payload.set("teacher", teacher.isEmpty ? nil : .string(teacher))
        Task {
            if let problem = await productivity.saveSlot(
                TimetableSlotModel(payload: payload)) {
                warning = problem
            } else {
                dismiss()
            }
        }
    }
}

// MARK: Goals (daily goal + streak calendar, web goals.tsx)

struct GoalsView: View {
    @EnvironmentObject private var productivity: ProductivityStore

    private var goal: Int { productivity.settings.dailyGoal }
    private var today: Int { productivity.todayCount }

    var body: some View {
        LearningScreen("Goals") {
            HeroCard {
                VStack(alignment: .leading, spacing: 8) {
                    MonoCount(text: "\(today) / \(goal) TODAY",
                              size: .largeTitle)
                    ProgressRule(fraction: goal > 0
                                 ? Double(today) / Double(goal) : 0)
                    Text(today >= goal
                         ? "Goal smashed. \(today - goal) beyond target — "
                            + "streak safe."
                         : "\(max(0, goal - today)) more to keep today "
                            + "on plan.")
                        .font(.subheadline)
                        .foregroundStyle(K.mutedInk.color)
                    Text("Streak \(productivity.progress.streak) days · "
                         + "longest \(productivity.progress.longestStreak)")
                        .font(.subheadline).foregroundStyle(K.ink.color)
                }
            }
            .accessibilityElement(children: .combine)

            SectionHead(title: "Daily goal (questions)")
            HStack(spacing: 8) {
                ForEach(Goals.presets, id: \.self) { preset in
                    Button("\(preset)") {
                        Task { await productivity.setDailyGoal(preset) }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(goal == preset ? K.onAccent.color
                                     : K.ink.color)
                    .background(goal == preset ? K.coralInk.color
                                : K.surface2.color)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityLabel("Daily goal \(preset) questions")
                    .accessibilityAddTraits(
                        goal == preset ? [.isSelected] : [])
                }
            }
            Stepper("Goal: \(goal)", value: Binding(
                get: { goal },
                set: { value in
                    Task { await productivity.setDailyGoal(value) }
                }), in: 1...500)
                .frame(minHeight: 44)

            SectionHead(title: "Activity")
            Text("Shades scale with your daily goal — the strongest "
                 + "square means at least one full target.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            heatCalendar
        }
        .task { await productivity.loadIfNeeded() }
    }

    private var heatCalendar: some View {
        // Last 12 weeks, Monday-first columns.
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let mondayOffset = Timetable.mondayIndex(for: today)
        let start = calendar.date(
            byAdding: .day, value: -(11 * 7 + mondayOffset),
            to: today) ?? today
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 3),
                           count: 12), spacing: 3) {
            ForEach(0..<(12 * 7), id: \.self) { offset in
                let week = offset % 12
                let weekday = offset / 12
                let date = calendar.date(
                    byAdding: .day, value: week * 7 + weekday,
                    to: start) ?? start
                let key = DayKey.key(for: date)
                let count = productivity.progress.studyDays[key] ?? 0
                let level = Goals.heatLevel(count: count, goal: goal)
                RoundedRectangle(cornerRadius: 2)
                    .fill(heatColor(level))
                    .aspectRatio(1, contentMode: .fit)
                    .accessibilityLabel("\(key): \(count) questions")
            }
        }
    }

    private func heatColor(_ level: Int) -> Color {
        switch level {
        case 0: return K.surface2.color
        case 1: return K.coralInk.color.opacity(0.25)
        case 2: return K.coralInk.color.opacity(0.5)
        case 3: return K.coralInk.color.opacity(0.8)
        default: return K.coralInk.color
        }
    }
}

// MARK: Gradebook

struct GradebookView: View {
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var courses: CourseStore

    private var data: GradebookData {
        Gradebook.build(
            decks: learning.decks, results: productivity.results,
            progress: productivity.progress,
            courseAssessmentAttempts: assessmentAttempts)
    }

    /// Course assessment attempts from courseProgress payloads
    /// (web: assessments{assessmentId: [{score,total,percentage}]}).
    private var assessmentAttempts:
        [(subject: String, score: Int, total: Int, percentage: Double)] {
        var attempts: [(subject: String, score: Int, total: Int,
                        percentage: Double)] = []
        for course in courses.courses {
            let progress = courses.progress(courseID: course.id)
            let assessments: [String: JSONValue] =
                progress?["assessments"]?.objectValue ?? [:]
            for value in assessments.values {
                for attempt in value.arrayValue ?? [] {
                    attempts.append((
                        subject: course.subject,
                        score: Int(attempt["score"]?.numberValue ?? 0),
                        total: Int(attempt["total"]?.numberValue ?? 0),
                        percentage:
                            attempt["percentage"]?.numberValue ?? 0))
                }
            }
        }
        return attempts
    }

    var body: some View {
        LearningScreen("Gradebook") {
            if data.attempts == 0 {
                EmptyStateView(
                    title: "No graded attempts yet",
                    message: "Finish a quiz and your averages, trends "
                        + "and weakest concepts land here. Everything "
                        + "is computed on this device from your own "
                        + "results.")
            } else {
                HeroCard {
                    VStack(alignment: .leading, spacing: 8) {
                        MonoCount(
                            text: data.average.map {
                                "\(Int($0.rounded()))% AVERAGE"
                            } ?? "—", size: .largeTitle)
                        Text("\(data.correct) / \(data.answered) correct "
                             + "over \(data.attempts) attempts"
                             + (data.best.map {
                                 " · best \(Int($0.rounded()))%"
                             } ?? ""))
                            .font(.subheadline)
                            .foregroundStyle(K.mutedInk.color)
                    }
                }
                .accessibilityElement(children: .combine)

                if !data.dragSummary.isEmpty {
                    SectionHead(title: "What's dragging you down")
                    ForEach(data.dragSummary, id: \.self) { line in
                        Text(line).font(.subheadline)
                            .foregroundStyle(K.ink.color)
                            .frame(minHeight: 32, alignment: .leading)
                    }
                }

                SectionHead(title: "By subject")
                ForEach(data.subjects) { row in
                    DraftRow(
                        title: row.subject,
                        detail: (row.average.map {
                            "\(Int($0.rounded()))% · "
                            + Gamification.gradeFor(pct: $0) + " · "
                        } ?? "no attempts · ")
                            + "\(row.attempts) attempts · "
                            + "\(row.deckCount) decks",
                        systemImage: "books.vertical")
                }

                SectionHead(title: "By deck")
                ForEach(data.decks) { row in
                    DraftRow(
                        title: row.deckTitle,
                        detail: "\(Int((row.mastery * 100).rounded()))% "
                            + "mastered"
                            + (row.average.map {
                                " · \(Int($0.rounded()))% average"
                            } ?? "")
                            + (row.trend.map {
                                " · trend \($0 >= 0 ? "+" : "")"
                                + "\(Int($0.rounded())) pts"
                            } ?? "")
                            + " · pass \(Int(row.passingScore))%",
                        systemImage: "rectangle.stack")
                }

                if !data.weakestConcepts.isEmpty {
                    SectionHead(title: "Weakest concepts")
                    ForEach(data.weakestConcepts) { concept in
                        HStack {
                            Text(concept.concept)
                                .foregroundStyle(K.ink.color)
                            Spacer()
                            MonoCount(
                                text: "\(concept.correct)/\(concept.total)"
                                    + " · \(Int(concept.accuracy.rounded()))%",
                                size: .footnote)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .task {
            await productivity.loadIfNeeded()
            await learning.loadIfNeeded()
            await courses.loadIfNeeded()
        }
    }
}

// MARK: Question bank + bookmarks hub

struct QuestionBankView: View {
    @EnvironmentObject private var learning: LearningStore
    @State private var search = ""
    @State private var typeFilter: String?
    @State private var stateFilter: String?
    @State private var editing: EditingTarget?

    struct EditingTarget: Identifiable {
        var deckID: String
        var question: QuestionModel
        var id: String { "\(deckID)/\(question.id)" }
    }

    private var entries: [BankEntry] {
        QuestionBank.filter(
            QuestionBank.build(decks: learning.decks),
            filters: .init(types: typeFilter.map { [$0] } ?? [],
                           search: search, state: stateFilter))
    }

    var body: some View {
        LearningScreen("Question bank") {
            TextField("Search questions, answers, concepts, tags",
                      text: $search)
                .frame(minHeight: 44)
                .accessibilityLabel("Search question bank")
            Picker("Type", selection: $typeFilter) {
                Text("All types").tag(String?.none)
                ForEach(QuestionType.allCases, id: \.rawValue) { type in
                    Text(type.label).tag(String?.some(type.rawValue))
                }
            }
            .frame(minHeight: 44)
            Picker("State", selection: $stateFilter) {
                Text("All").tag(String?.none)
                Text("Bookmarked").tag(String?.some("bookmarked"))
                Text("Suspended").tag(String?.some("suspended"))
                Text("Leech").tag(String?.some("leech"))
                Text("Has note").tag(String?.some("note"))
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Filter by state")
            MonoCount(text: "\(entries.count) QUESTIONS")
            if entries.isEmpty {
                EmptyStateView(
                    title: "Nothing matches",
                    message: "Suspended cards stay out of the bank "
                        + "unless you filter for them. Try a wider "
                        + "search.")
            } else {
                ForEach(entries) { entry in
                    Button {
                        editing = EditingTarget(
                            deckID: entry.deckId,
                            question: entry.question)
                    } label: {
                        DraftRow(
                            title: entry.question.prompt,
                            detail: "\(entry.deckTitle) · "
                                + "\(entry.question.type?.label ?? entry.question.typeRaw)"
                                + " · \(entry.question.difficulty)"
                                + (entry.bookmarked ? " · bookmarked" : "")
                                + (entry.suspended ? " · suspended" : "")
                                + (entry.isLeech ? " · leech" : ""),
                            systemImage: entry.question.type?
                                .systemImage ?? "questionmark.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Open in editor")
                }
            }
        }
        .sheet(item: $editing) { target in
            QuestionEditorSheet(deckID: target.deckID,
                                question: target.question)
        }
        .task { await learning.loadIfNeeded() }
    }
}

struct BookmarksHubView: View {
    @EnvironmentObject private var learning: LearningStore
    @State private var segment = 0
    @State private var editingNote: EditingTarget?
    @State private var noteDraft = ""

    struct EditingTarget: Identifiable {
        var deckID: String
        var questionID: String
        var prompt: String
        var id: String { "\(deckID)/\(questionID)" }
    }

    private struct HubEntry: Identifiable {
        var deck: DeckModel
        var question: QuestionModel
        var bookmarked: Bool
        var note: String
        var id: String { "\(deck.id)/\(question.id)" }
    }

    private var entries: [HubEntry] {
        learning.decks.flatMap { deck in
            deck.questions.compactMap { question in
                let bookmarked = deck.isBookmarked(question.id)
                let note = deck.notes[question.id] ?? ""
                guard bookmarked
                        || !note.trimmingCharacters(
                            in: .whitespacesAndNewlines).isEmpty
                else { return nil }
                return HubEntry(deck: deck, question: question,
                                bookmarked: bookmarked, note: note)
            }
        }
    }

    var body: some View {
        LearningScreen("Bookmarks and notes") {
            let starred = entries.filter(\.bookmarked)
            let noted = entries.filter {
                !$0.note.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty
            }
            Picker("Section", selection: $segment) {
                Text("Starred (\(starred.count))").tag(0)
                Text("Notes (\(noted.count))").tag(1)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Bookmarks section")
            let shown = segment == 0 ? starred : noted
            if shown.isEmpty {
                EmptyStateView(
                    title: segment == 0 ? "No starred cards"
                        : "No notes yet",
                    message: segment == 0
                        ? "Star a card while studying and it lands here."
                        : "Write a note on any card and it lands here.")
            } else {
                ForEach(shown) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.question.prompt).font(.headline)
                            .foregroundStyle(K.ink.color)
                        Text(entry.question.answer).font(.subheadline)
                            .foregroundStyle(K.mutedInk.color)
                        MonoCount(text: entry.deck.title.uppercased(),
                                  size: .footnote)
                        if !entry.note.isEmpty {
                            Text(entry.note).font(.subheadline)
                                .foregroundStyle(K.ink.color)
                        }
                        HStack(spacing: 16) {
                            if entry.bookmarked {
                                Button("Remove bookmark") {
                                    Task {
                                        await learning.toggleBookmark(
                                            deckID: entry.deck.id,
                                            questionID: entry.question.id)
                                    }
                                }
                                .frame(minHeight: 44)
                            }
                            Button(entry.note.isEmpty ? "Add note"
                                   : "Edit note") {
                                noteDraft = entry.note
                                editingNote = EditingTarget(
                                    deckID: entry.deck.id,
                                    questionID: entry.question.id,
                                    prompt: entry.question.prompt)
                            }
                            .frame(minHeight: 44)
                            if !entry.note.isEmpty {
                                Button("Delete note",
                                       role: .destructive) {
                                    Task {
                                        await learning.setNote(
                                            deckID: entry.deck.id,
                                            questionID: entry.question.id,
                                            note: "")
                                    }
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .contain)
                }
            }
        }
        .sheet(item: $editingNote) { target in
            NavigationStack {
                Form {
                    Section(target.prompt) {
                        TextEditor(text: $noteDraft)
                            .frame(height: 140)
                            .accessibilityLabel("Note text")
                    }
                }
                .navigationTitle("Note")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editingNote = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Task {
                                await learning.setNote(
                                    deckID: target.deckID,
                                    questionID: target.questionID,
                                    note: noteDraft)
                                editingNote = nil
                            }
                        }
                    }
                }
            }
        }
        .task { await learning.loadIfNeeded() }
    }
}
