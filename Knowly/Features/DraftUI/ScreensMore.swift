import SwiftUI
import Charts

// Draft screens 2.9-2.18. Demo data only, labelled.

struct ContentBlocksDemo: View {
    @State private var revealed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHead(title: "Lesson (demo blocks)")
            Text("Markdown renders natively; single line breaks render as line breaks. Math renders to cached images, never a WebView.")
                .foregroundStyle(K.ink.color)
            DraftRow(title: "Timeline", detail: "Dated nodes on a rail", systemImage: "list.bullet")
            VStack(alignment: .leading, spacing: 8) {
                Text("Worked problem").font(.headline)
                Text("Step 1: factor by grouping. (demo)")
                if revealed { Text("Step 2: slide and divide. (demo)") }
                Button(revealed ? "Hide steps" : "Show next step") { revealed.toggle() }
                    .frame(minHeight: 44)
            }.foregroundStyle(K.ink.color)
            DraftRow(title: "Comparison table", detail: "Hide/reveal cells · Reveal all", systemImage: "tablecells")
            DraftRow(title: "Flowchart", detail: "Canvas + Read as steps", systemImage: "arrow.triangle.branch")
            Chart([("A", 4), ("B", 7), ("C", 5)], id: \.0) { item in
                BarMark(x: .value("Category", item.0), y: .value("Value", item.1))
                    .foregroundStyle(K.grape.color)
            }
            .frame(height: 110)
            .accessibilityLabel("Demo chart with data table alternative")
            DraftRow(title: "Reading passage", detail: "Highlighted spans · Highlights toggle", systemImage: "text.book.closed")
            DraftRow(title: "Vocabulary bank", detail: "Tap term to reveal definition", systemImage: "text.book.closed")
            VStack(alignment: .leading, spacing: 4) {
                Text("Formula").font(.headline)
                MonoCount(text: "x = (-b ± √(b² - 4ac)) / 2a", size: .title3)
                Text("Variable legend renders under the formula.").font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
            }.foregroundStyle(K.ink.color)
            DraftRow(title: "Mind map", detail: "Collapsible tree · Map view", systemImage: "brain")
            DraftRow(title: "Scenario", detail: "Situation, choices, outcome reveal", systemImage: "theatermasks")
            DraftRow(title: "Checkpoint question", detail: "Inline, no SRS grading", systemImage: "checkmark.circle")
        }
    }
}

struct CourseReaderView: View {
    var body: some View {
        DraftScreen("Algebra foundations") {
            MonoCount(text: "9 of 24 lessons (demo)")
            ProgressRule(fraction: 9.0 / 24.0)
            ForEach(["Module 1 · Numbers", "Module 2 · Factoring"], id: \.self) { module in
                SectionHead(title: module)
                DraftRow(title: "Lesson (demo)", detail: "Completed", systemImage: "checkmark.circle.fill")
                DraftRow(title: "Lesson (demo)", detail: "Not started", systemImage: "circle")
            }
            ContentBlocksDemo()
            HStack(spacing: 12) {
                SecondaryButton(title: "Previous")
                PrimaryButton(title: "Mark complete")
                SecondaryButton(title: "Next")
            }
            StatesShowcase(empty: "This course has no modules yet.",
                           error: "This timeline couldn't be displayed. The rest of the lesson still renders.")
        }
        .toolbar { CourseContentsButton(lessonTitles: ["Numbers", "Factoring", "Quadratics"]) }
    }
}

struct ModuleReaderView: View {
    var body: some View {
        DraftScreen("Cell structure") {
            MonoCount(text: "Block 5 of 18 (demo)")
            ContentBlocksDemo()
            NavigationLink("Pages (paper preview)") { PrintStudioView() }.frame(minHeight: 44)
            NavigationLink("Edit blocks (draft)") { ModuleEditorView() }.frame(minHeight: 44)
            StatesShowcase(empty: "This module is empty. Add a text block or a content block.",
                           error: "This block couldn't be saved. Your edits are still here.")
        }
    }
}

struct ModuleEditorView: View {
    var body: some View {
        DraftScreen("Edit module") {
            ForEach(["Markdown text", "Timeline", "Checkpoint"], id: \.self) { block in
                DraftRow(title: block, detail: "Drag to reorder · live preview", systemImage: "line.3.horizontal")
            }
            SecondaryButton(title: "Add block")
            PrimaryButton(title: "Save")
        }
    }
}

struct CheatSheetsView: View {
    var body: some View {
        DraftScreen("Cheat sheets") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                ForEach(["Organic chemistry", "Trig identities"], id: \.self) { name in
                    PaperSurface {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(name).font(.headline)
                            Text("Dense one-page reference (demo). Light paper in both modes.")
                                .font(.caption)
                            Spacer()
                            Text("2 pages").font(.caption.monospaced()).foregroundStyle(K.paperMuted.color)
                        }
                        .padding(12)
                        .frame(height: 220)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
                    .accessibilityLabel("Cheat sheet: \(name), 2 pages")
                }
            }
            PrimaryButton(title: "New cheat sheet")
            NavigationLink("Print / share PDF") { PrintStudioView() }.frame(minHeight: 44)
            StatesShowcase(empty: "No cheat sheets yet. Make one from your own notes, or from a deck or module.",
                           error: "This sheet couldn't be rendered.")
        }
    }
}

struct NotebooksView: View {
    var body: some View {
        DraftScreen("Notebooks") {
            NavigationLink { NotebookCanvasView() } label: {
                DraftRow(title: "Biology notes (demo)", detail: "Sections · pages in sortIndex order",
                         systemImage: "book.closed")
            }
            DraftRow(title: "Math scratch (demo)", detail: "PDF annotation overlay", systemImage: "pencil.and.outline")
            Text("Page order: explicit sortIndex seeded from pageIds (Option A). createdAt is historical metadata only.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            PrimaryButton(title: "New notebook")
            StatesShowcase(empty: "No notebooks yet. Create one to write by hand or annotate a PDF.",
                           error: "This page couldn't be loaded. Your other pages are fine.")
        }
    }
}

struct NotebookCanvasView: View {
    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    @State private var tool = "Pen"
    var body: some View {
        DraftScreen("Notebook page") {
            HStack {
                ForEach(["Undo", "Redo"], id: \.self) { action in
                    Button(action) { if action == "Undo", !strokes.isEmpty { strokes.removeLast() } }
                        .frame(minWidth: 44, minHeight: 44)
                }
                Spacer()
                MonoCount(text: "Page 1 (demo)", size: .caption)
            }
            PaperSurface {
                Canvas { context, _ in
                    for stroke in strokes + [current] where stroke.count > 1 {
                        var path = Path()
                        path.move(to: stroke[0])
                        for point in stroke.dropFirst() { path.addLine(to: point) }
                        context.stroke(path, with: .color(K.paperInk.color), lineWidth: 2)
                    }
                }
                .frame(height: 380)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { current.append($0.location) }
                    .onEnded { _ in strokes.append(current); current = [] })
                .accessibilityLabel("Drawing canvas. Draw with your finger. Typed text and sticky notes are the accessible path.")
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
            HStack(spacing: 8) {
                ForEach(["Pen", "Highlighter", "Eraser", "Select", "Insert"], id: \.self) { name in
                    Button(name) { tool = name }
                        .font(.footnote.weight(tool == name ? .bold : .regular))
                        .frame(minHeight: 44)
                        .foregroundStyle(tool == name ? K.coralInk.color : K.ink.color)
                        .accessibilityLabel("\(name)\(tool == name ? ", selected" : "")")
                }
            }
            Text("Insert: shapes, text, sticky note, study tape, image, audio. Paper: blank, ruled, grid, dot. PDF pages import as backgrounds; ink is a separate overlay.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }
}

struct PromptForgeView: View {
    @State private var kind = 0
    @State private var topic = ""
    @State private var json = ""
    @State private var validated: String? = nil
    var body: some View {
        DraftScreen("Prompt Forge") {
            Label("Knowly doesn't run an AI. Copy the prompt, paste it into your own LLM, then paste the JSON it returns.",
                  systemImage: "sparkles")
                .foregroundStyle(K.ink.color)
            Picker("Kind", selection: $kind) {
                Text("Deck").tag(0); Text("Course").tag(1); Text("Module").tag(2)
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
            SectionHead(title: "1 · Describe")
            TextField("Topic", text: $topic).font(.callout).frame(minHeight: 44)
            SectionHead(title: "2 · Copy prompt")
            Text("Prompt preview (mono, from existing web templates — not rewritten).")
                .font(.footnote.monospaced()).foregroundStyle(K.mutedInk.color)
            PrimaryButton(title: "Copy prompt")
            SectionHead(title: "3 · Paste JSON")
            TextEditor(text: $json)
                .font(.callout.monospaced())
                .frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
                .accessibilityLabel("Paste JSON from your LLM")
            SecondaryButton(title: "Validate") {
                validated = json.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{")
                    ? "Looks like JSON. Full schema validation is Phase 2; nothing has been imported."
                    : "This isn't valid JSON. Check that you copied the whole reply. Nothing has been imported."
            }
            if let validated {
                ErrorBanner(message: validated)
            }
            Text("Bulk import: up to 100 files, progress with Cancel, imported / skipped duplicates / failed summary.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            StatesShowcase(empty: "The clipboard is empty. Copy the JSON from your LLM first.",
                           error: "questions[4].options: needs at least 2 items")
        }
    }
}

struct PrintStudioView: View {
    @State private var layout = 0
    var body: some View {
        DraftScreen("Print studio") {
            Picker("Layout", selection: $layout) {
                Text("Flashcards").tag(0); Text("Exam").tag(1); Text("Module").tag(2)
                Text("Course").tag(3); Text("Cheat sheet").tag(4)
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
            PaperSurface {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Flashcard sheet preview (demo)").font(.headline)
                    ForEach(0..<4, id: \.self) { i in
                        HStack {
                            Text("Front \(i + 1)").frame(maxWidth: .infinity, minHeight: 64)
                                .overlay(Rectangle().stroke(K.paperMuted.color))
                            Text("Back \(i + 1)").frame(maxWidth: .infinity, minHeight: 64)
                                .overlay(Rectangle().stroke(K.paperMuted.color))
                        }
                        .font(.caption)
                    }
                    Text("Page 1 / 8").font(.caption.monospaced()).foregroundStyle(K.paperMuted.color)
                }
                .padding(16)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
            Text("Options: Letter / A4, margins, cards per page, front-and-back duplex, cut guides.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            HStack(spacing: 12) {
                PrimaryButton(title: "Export PDF")
                SecondaryButton(title: "Print")
            }
            StatesShowcase(empty: "Pick something to print.",
                           error: "The PDF couldn't be created. Nothing was saved.")
        }
    }
}

struct ProgressHomeView: View {
    var body: some View {
        DraftScreen("Progress") {
            HeroCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Level 7").font(DesignTokens.Typography.display(28, relativeTo: .title)).foregroundStyle(K.ink.color)
                    MonoCount(text: "340 / 500 XP · Streak 12 days (demo)")
                    ProgressRule(fraction: 0.68)
                }
            }
            ForEach(["Analytics", "Achievements", "Study history", "Journal and mood",
                     "Timetable", "Goals", "Gradebook", "Question bank"], id: \.self) { name in
                NavigationLink { ProgressDetailView(name: name) } label: {
                    DraftRow(title: name, detail: "Demo", systemImage: "chart.bar")
                }
            }
            StatesShowcase(empty: "No study history yet. Finish a session and it shows up here.",
                           error: "Progress couldn't be calculated. Your cards are unchanged.")
        }
    }
}

struct ProgressDetailView: View {
    let name: String
    @State private var mood = 2
    var body: some View {
        DraftScreen(name) {
            if name == "Analytics" {
                Chart([("Mon", 18), ("Tue", 24), ("Wed", 12), ("Thu", 30)], id: \.0) { item in
                    BarMark(x: .value("Day", item.0), y: .value("Cards", item.1))
                        .foregroundStyle(K.coralInk.color)
                }
                .frame(height: 160)
                .accessibilityLabel("Cards per day chart (demo), data table available")
                Text("Show data table").font(.subheadline).frame(minHeight: 44)
            } else if name == "Journal and mood" {
                Picker("Mood", selection: $mood) {
                    ForEach(["Rough", "Low", "Okay", "Good", "Great"].indices, id: \.self) { i in
                        Text(["Rough", "Low", "Okay", "Good", "Great"][i]).tag(i)
                    }
                }
                .pickerStyle(.segmented).frame(minHeight: 44)
                Text("No entries yet. (demo)").foregroundStyle(K.mutedInk.color)
            } else if name == "Achievements" {
                DraftRow(title: "First deck (demo)", detail: "Earned", systemImage: "trophy.fill")
                DraftRow(title: "Locked achievement", detail: "Locked · criteria shown", systemImage: "lock")
            } else {
                DraftRow(title: "\(name) (demo)", detail: "Draft sub-screen", systemImage: "list.bullet")
                EmptyStateView(title: "Nothing here yet",
                               message: "Draft placeholder with labelled demo data only.")
            }
        }
    }
}

struct SocialView: View {
    var title: String = "Social"
    @State private var segment: Int
    init(title: String = "Social", initialSegment: Int = 0) {
        self.title = title
        _segment = State(initialValue: initialSegment)
    }
    var body: some View {
        DraftScreen(title) {
            ErrorBanner(message: "Social features need an account. Studying doesn't.",
                        actionTitle: "Sign in")
            Picker("Section", selection: $segment) {
                Text("Feed").tag(0); Text("Friends").tag(1); Text("Rooms").tag(2)
                Text("Duels").tag(3); Text("Leagues").tag(4)
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
            switch segment {
            case 0:
                DraftRow(title: "Alex studied Biology (demo)", detail: "2h ago", systemImage: "person.circle")
            case 1:
                NavigationLink { ChatThreadView() } label: {
                    DraftRow(title: "Alex (demo)", detail: "Online · last message 14:02", systemImage: "message")
                }
                DraftRow(title: "Friend requests (demo)", detail: "1 pending", systemImage: "person.badge.plus")
            case 2:
                MonoCount(text: "ROOM42", size: .largeTitle)
                Text("Room code (demo). Join with code, live multiplayer review lobby.")
                    .foregroundStyle(K.mutedInk.color)
                PrimaryButton(title: "Create room")
                SecondaryButton(title: "Join with code")
            case 3:
                DraftRow(title: "Your turn (demo)", detail: "Async duel · Biology 101", systemImage: "bolt")
            default:
                DraftRow(title: "Weekly league (demo)", detail: "Rank 3 · 420 XP this week", systemImage: "trophy")
            }
            SectionHead(title: "Privacy")
            Text("Who can find me, message me, online status, typing, read receipts, profile visibility, leagues, share links. Proposed default: everything off until you choose [A34]. Chat push needs APNs — pending decision, in-app unread counts only.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            StatesShowcase(empty: "No activity yet. Add friends or join a room to see what people are studying.",
                           error: "Social couldn't be reached. Studying isn't affected.")
        }
    }
}

struct ChatThreadView: View {
    @State private var draft = ""
    var body: some View {
        DraftScreen("Alex") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Alex, 14:02, read").font(.caption).foregroundStyle(K.mutedInk.color)
                Text("Ready for the duel? (demo message)")
                    .padding(12)
                    .background(K.surface2.color)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(K.ink.color)
                Text("Alex is typing").font(.footnote).foregroundStyle(K.mutedInk.color)
            }
            HStack {
                Button {} label: { Image(systemName: "paperclip") }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("Attach photo, file, or deck link")
                TextField("Message", text: $draft).font(.callout).frame(minHeight: 44)
                Button("Send") {}.frame(minHeight: 44)
            }
            .foregroundStyle(K.ink.color)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    @EnvironmentObject private var learning: LearningStore
    var body: some View {
        DraftScreen("Settings") {
            SectionHead(title: "Appearance")
            DraftRow(title: "Showing: device theme wins", detail: "Imports and sync never change it",
                     systemImage: "circle.lefthalf.filled")
            SectionHead(title: "Potato Mode")
            Toggle(isOn: $deviceSettings.potatoMode) {
                VStack(alignment: .leading) {
                    Text("Potato Mode")
                    Text("Turns off animation and texture on this device. Stored on this device, never synced to your Knowly account.")
                        .font(.footnote).foregroundStyle(K.mutedInk.color)
                }
            }
            .frame(minHeight: 56)
            SectionHead(title: "Accessibility")
            DraftRow(title: "Reduce Motion / Increase Contrast / text size",
                     detail: "Follows iOS Settings", systemImage: "person.crop.circle")
            SectionHead(title: "Study configuration")
            Stepper("New cards per day: \(learning.srsConfig.dailyNewCardCap)",
                    value: Binding(
                        get: { learning.srsConfig.dailyNewCardCap },
                        set: { value in
                            Task { await learning.setDailyNewCardCap(value) }
                        }),
                    in: SrsEngine.dailyNewCardCapMin...SrsEngine.dailyNewCardCapMax)
                .frame(minHeight: 44)
            Text("Leech threshold: 3 lapses (read-only)").font(.footnote)
                .foregroundStyle(K.mutedInk.color)
            SectionHead(title: "Backup and restore")
            NavigationLink { BackupSettingsView() } label: {
                DraftRow(title: "Backup and restore",
                         detail: "Export · import preview · recovery points",
                         systemImage: "externaldrive.badge.timemachine")
            }
            .accessibilityIdentifier("settings.backup")
            Text("Import preview shows owner, date, app version and counts. Importing replaces your entire library on this device. There is no merge. Corrupt input never touches the library.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            SectionHead(title: "Account")
            NavigationLink { SignInView() } label: {
                DraftRow(title: "Account", detail: "Sign in · sync status", systemImage: "person.circle")
            }
            Button("Delete account", role: .destructive) {}.frame(minHeight: 44)
            NavigationLink("Cheat sheets") { CheatSheetsView() }.frame(minHeight: 44)
            NavigationLink("Prompt Forge") { PromptForgeView() }.frame(minHeight: 44)
            NavigationLink("Print studio") { PrintStudioView() }.frame(minHeight: 44)
            NavigationLink("Progress") { ProgressHomeView() }.frame(minHeight: 44)
            NavigationLink("Focus timer") { FocusTimerView() }.frame(minHeight: 44)
            StatesShowcase(empty: "Everything except Account and Social works signed out.",
                           error: "The backup couldn't be created. Nothing was saved.")
        }
    }
}

struct FocusTimerView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var minutes = 25
    @State private var running = false
    @State private var keepScreenOn = false
    @State private var notify = false
    @State private var secondsLeft = 25 * 60
    /// Duration of the current session, captured when the session is
    /// (re)started or Reset. Progress divides by this, not by the
    /// editable Length, so shortening Length mid-run cannot push the
    /// fraction (or its accessibility percent) negative.
    @State private var sessionSeconds = 25 * 60
    /// End date while running; remaining time is derived from it so
    /// backgrounding / missed ticks do not stretch the session.
    @State private var endDate: Date? = nil
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private func refreshRemaining() {
        guard running, let endDate else { return }
        secondsLeft = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
        if secondsLeft == 0 {
            running = false
            self.endDate = nil
        }
    }
    var body: some View {
        DraftScreen("Focus timer") {
            DraftRow(title: "Studying: Biology 101 (demo)", detail: "Choose a deck or none",
                     systemImage: "rectangle.stack")
            MonoCount(text: String(format: "%d:%02d", secondsLeft / 60, secondsLeft % 60), size: .largeTitle)
                .accessibilityLabel("\(secondsLeft / 60) minutes \(secondsLeft % 60) seconds remaining")
            ProgressRule(fraction: sessionSeconds > 0
                         ? 1 - Double(secondsLeft) / Double(sessionSeconds) : 0)
            Stepper("Length: \(minutes) min", value: $minutes, in: 5...120, step: 5)
                .frame(minHeight: 44)
                .onChange(of: minutes) { newValue in
                    if !running {
                        secondsLeft = newValue * 60
                        sessionSeconds = newValue * 60
                    }
                }
            PrimaryButton(title: running ? "Pause" : "Start") {
                if running {
                    refreshRemaining()
                    endDate = nil
                    running = false
                } else {
                    if secondsLeft <= 0 {
                        secondsLeft = minutes * 60
                        sessionSeconds = minutes * 60
                    }
                    endDate = Date().addingTimeInterval(TimeInterval(secondsLeft))
                    running = true
                }
            }
            SecondaryButton(title: "Reset") {
                running = false
                endDate = nil
                secondsLeft = minutes * 60
                sessionSeconds = minutes * 60
            }
            Toggle("Keep screen on", isOn: $keepScreenOn).frame(minHeight: 44)
            Toggle("Notify me when done", isOn: $notify).frame(minHeight: 44)
            Text("Counts to an end date, so backgrounding does not stretch it.")
                .onReceive(ticker) { _ in refreshRemaining() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active { refreshRemaining() }
                }
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }
}
