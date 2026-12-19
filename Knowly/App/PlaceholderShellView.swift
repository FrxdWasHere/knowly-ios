import SwiftUI

/// Navigation Option C — APPROVED by Fred, 18 Dec 2026.
/// Retain approved web destinations, native iOS presentation:
/// native tab navigation, More as a searchable logically grouped native
/// sheet, course contents via native toolbar/sheet (never a second
/// persistent bar), native tab badges.
/// Feature screens behind these destinations are later phases; the shell
/// structure itself is now the approved decision, not a placeholder.
struct ShellTab: Identifiable, Hashable {
    let id: String
    let title: String
    let systemImage: String
    var badge: Int = 0
}

struct MoreDestination: Identifiable, Hashable {
    let id: String
    let title: String
    let systemImage: String
}

struct MoreGroup: Identifiable {
    let id: String
    let title: String
    let destinations: [MoreDestination]
}

enum ShellConfiguration {
    static let tabs: [ShellTab] = [
        ShellTab(id: "dashboard", title: "Home", systemImage: "house"),
        ShellTab(id: "daily-review", title: "Review", systemImage: "rectangle.stack"),
        ShellTab(id: "deck-library", title: "Library", systemImage: "books.vertical"),
        ShellTab(id: "chat", title: "Chat", systemImage: "message"),
    ]

    static let moreGroups: [MoreGroup] = [
        MoreGroup(id: "study", title: "Study", destinations: [
            MoreDestination(id: "courses", title: "Courses", systemImage: "graduationcap"),
            MoreDestination(id: "modules", title: "Modules", systemImage: "square.grid.2x2"),
            MoreDestination(id: "cheat-sheets", title: "Cheat Sheets", systemImage: "doc.text"),
            MoreDestination(id: "notebooks", title: "Notebooks", systemImage: "notebook"),
            MoreDestination(id: "progress", title: "Progress", systemImage: "chart.bar"),
            MoreDestination(id: "prompt-forge", title: "Prompt Forge", systemImage: "sparkles"),
            MoreDestination(id: "print-studio", title: "Print Studio", systemImage: "printer"),
            MoreDestination(id: "focus", title: "Focus Timer", systemImage: "timer"),
            MoreDestination(id: "journal", title: "Journal", systemImage: "book.closed"),
            MoreDestination(id: "timetable", title: "Timetable", systemImage: "calendar"),
            MoreDestination(id: "goals", title: "Goals", systemImage: "target"),
            MoreDestination(id: "gradebook", title: "Gradebook", systemImage: "graduationcap"),
            MoreDestination(id: "question-bank", title: "Question Bank", systemImage: "tray.full"),
            MoreDestination(id: "bookmarks", title: "Bookmarks", systemImage: "bookmark"),
        ]),
        MoreGroup(id: "social", title: "Social", destinations: [
            MoreDestination(id: "activity", title: "Activity", systemImage: "bolt"),
            MoreDestination(id: "friends", title: "Friends", systemImage: "person.2"),
            MoreDestination(id: "chat-more", title: "Chat", systemImage: "message"),
            MoreDestination(id: "study-rooms", title: "Study Rooms", systemImage: "person.3"),
            MoreDestination(id: "duels", title: "Duels", systemImage: "bolt.fill"),
            MoreDestination(id: "leagues", title: "Leagues", systemImage: "trophy"),
            MoreDestination(id: "share-links", title: "Share Links", systemImage: "link"),
        ]),
        MoreGroup(id: "account", title: "Account", destinations: [
            MoreDestination(id: "profile", title: "Profile", systemImage: "person.circle"),
            MoreDestination(id: "settings", title: "Settings", systemImage: "gearshape"),
            MoreDestination(id: "achievements", title: "Achievements", systemImage: "trophy"),
        ]),
    ]
}

struct AppShellView: View {
    /// Phase 8: previous session ended without clean backgrounding
    /// (foreground crash / force-quit). Surfaced, never hidden.
    var previousExitAbnormal: Bool = false
    @State private var recoveryNoticeDismissed = false
    @State private var reviewBadge = 0
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var courses: CourseStore
    @EnvironmentObject private var notebooks: NotebookStore
    @EnvironmentObject private var productivity: ProductivityStore
    @EnvironmentObject private var cloud: CloudStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = "dashboard"

    @ViewBuilder
    private func tabDestination(_ id: String) -> some View {
        switch id {
        case "daily-review": ReviewView()
        case "deck-library": LibraryView()
        case "chat": SocialView(title: "Chat", initialSegment: 1)
        default: DashboardView()
        }
    }
    @State private var showingMore = false
    @State private var previousTab = "dashboard"

    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(ShellConfiguration.tabs) { tab in
                NavigationStack {
                    tabDestination(tab.id)
                }
                .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                // Native badges: Daily Review queue (Phase 3) and
                // unread chat threads (Phase 7, in-app only — no
                // APNs yet).
                // Badge count is memoised in state (Phase 8 perf):
                // rebuilding the SRS queue on every render is wasted
                // work on A10. Recomputed when decks/cap change.
                .badge(tab.id == "daily-review" ? reviewBadge
                       : tab.id == "chat" ? cloud.unreadThreadCount
                       : tab.badge)
                .tag(tab.id)
            }
            // More is a sheet, not a destination: selecting it presents the
            // searchable grouped sheet and returns selection to the prior tab.
            Color.clear
                .tabItem { Label("More", systemImage: "ellipsis.circle") }
                .tag("more")
        }
        .tint(DesignTokens.ColorToken.coralInk.color)
        // No-box rule: bars match paper/night exactly, no system material box.
        .toolbarBackground(DesignTokens.ColorToken.paper.color, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .onChange(of: selectedTab) { newValue in
            if newValue == "more" {
                showingMore = true
                selectedTab = previousTab
            } else {
                previousTab = newValue
            }
        }
        .sheet(isPresented: $showingMore) {
            MoreSheetView()
        }
        .safeAreaInset(edge: .top) {
            if previousExitAbnormal && !recoveryNoticeDismissed {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Knowly closed unexpectedly last time.")
                            .font(.subheadline.weight(.semibold))
                        Text("Your library is on this device. If "
                             + "anything looks missing, restore from "
                             + "Settings > Backup and restore.")
                            .font(.footnote)
                    }
                    Spacer()
                    Button("Dismiss") {
                        recoveryNoticeDismissed = true
                    }
                    .frame(minHeight: 44)
                }
                .foregroundStyle(DesignTokens.ColorToken.ink.color)
                .padding(.horizontal, 16)
                .background(DesignTokens.ColorToken.paper.color)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("shell.recoveryNotice")
            }
        }
        .onChange(of: learning.decks) { _ in refreshReviewBadge() }
        .onChange(of: learning.srsConfig.dailyNewCardCap) { _ in
            refreshReviewBadge()
        }
        // Cards become due with time, not only with edits
        // (CodeRabbit PR #10): refresh on foreground and periodically
        // while the shell is alive.
        .onChange(of: scenePhase) { phase in
            if phase == .active { refreshReviewBadge() }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(
                    nanoseconds: 15 * 60 * 1_000_000_000)
                if Task.isCancelled { break }
                refreshReviewBadge()
            }
        }
        .task {
            await learning.loadIfNeeded()
            await courses.loadIfNeeded()
            await notebooks.loadIfNeeded()
            await productivity.loadIfNeeded()
            await productivity.seedDemoIfRequested(decks: learning.decks)
            refreshReviewBadge()
        }
    }

    private func refreshReviewBadge() {
        reviewBadge = SrsEngine.buildDailyReviewQueue(
            decks: learning.decks, now: LearningStore.nowMs,
            cap: learning.srsConfig.dailyNewCardCap).queue.count
    }
}

struct MoreSheetView: View {
    @ViewBuilder
    private func moreDestination(_ id: String) -> some View {
        switch id {
        case "courses": CourseListView()
        case "modules": ModuleListView()
        case "cheat-sheets": CheatSheetsView()
        case "notebooks": NotebooksView()
        case "progress": ProgressHomeView()
        case "prompt-forge": PromptForgeView()
        case "print-studio": PrintStudioView()
        case "focus": FocusTimerView()
        case "journal": JournalView()
        case "timetable": TimetableView()
        case "goals": GoalsView()
        case "gradebook": GradebookView()
        case "question-bank": QuestionBankView()
        case "bookmarks": BookmarksHubView()
        case "activity": SocialView(title: "Activity", initialSegment: 0)
        case "friends": SocialView(title: "Friends", initialSegment: 1)
        case "chat-more": SocialView(title: "Chat", initialSegment: 1)
        case "study-rooms": SocialView(title: "Study Rooms", initialSegment: 2)
        case "duels": SocialView(title: "Duels", initialSegment: 3)
        case "leagues": SocialView(title: "Leagues", initialSegment: 4)
        case "share-links": ShareLinksView()
        case "profile": AccountView()
        case "settings": SettingsView()
        case "achievements": AchievementsView()
        default: DashboardView()
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appearancePolicy) private var appearance
    @State private var searchText = ""

    private var filteredGroups: [MoreGroup] {
        guard !searchText.isEmpty else { return ShellConfiguration.moreGroups }
        return ShellConfiguration.moreGroups.compactMap { group in
            let matches = group.destinations.filter {
                $0.title.localizedCaseInsensitiveContains(searchText)
            }
            return matches.isEmpty ? nil
                : MoreGroup(id: group.id, title: group.title, destinations: matches)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredGroups) { group in
                    Section(group.title) {
                        ForEach(group.destinations) { destination in
                            NavigationLink {
                                moreDestination(destination.id)
                            } label: {
                                Label(destination.title, systemImage: destination.systemImage)
                                    .frame(minHeight: appearance.rowMinHeight)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search Knowly")
            .navigationTitle("More")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}

/// Course contents entry point lives in Features/Courses
/// (CourseContentsSheet): native toolbar button + sheet, explicitly
/// not a second persistent bar (Option C, Phase 4).

private struct PlaceholderDestinationView: View {
    let title: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Knowly")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .foregroundStyle(DesignTokens.ColorToken.ink.color)
                Text("Phase 1 foundation. Navigation Option C shell; feature "
                     + "screens land in later phases.")
                    .foregroundStyle(DesignTokens.ColorToken.ink.color)
                Text("CI/simulator success does not establish physical-device "
                     + "iOS 16 operation. Device validation remains outstanding.")
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.ColorToken.mutedInk.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(DesignTokens.ColorToken.paper.color.ignoresSafeArea())
        .navigationTitle(title)
        .toolbarBackground(DesignTokens.ColorToken.paper.color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .accessibilityIdentifier("shell.destination.\(title)")
    }
}
