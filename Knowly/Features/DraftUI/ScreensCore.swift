import SwiftUI
import Charts

// Draft screens 2.1-2.8. Demo data only, labelled. Navigation Option C
// governs tab structure; draft governs screen content (deviation documented
// in docs/phase1/06-ui-draft-implementation.md).

struct LandingView: View {
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    var body: some View {
        DraftScreen("Knowly") {
            ZStack(alignment: .leading) {
                DotGridBackground().frame(height: 150)
                VStack(alignment: .leading, spacing: 8) {
                Text("Knowly").font(DesignTokens.Typography.display(34)).accessibilityAddTraits(.isHeader)
                Rectangle().fill(K.coralInk.color).frame(width: 72, height: 3)
                Text("Decks, courses, cheat sheets and handwritten notebooks. Free, and it works offline with no account.")
                }
            }
            .foregroundStyle(K.ink.color)
            HStack(spacing: 12) {
                AccentBlock(title: "Free forever", detail: "NO ADS · NO TRACKING")
                AccentBlock(title: "Offline first", detail: "NO ACCOUNT NEEDED", grape: true)
            }
            // Labelled screenshot placeholders; production uses real captures.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(["Daily Review", "Course reader", "Notebook"], id: \.self) { name in
                        VStack {
                            Image(systemName: "photo").font(.largeTitle)
                            Text("Screenshot: \(name)").font(.caption)
                        }
                        .frame(width: 180, height: 240)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
                        .foregroundStyle(K.mutedInk.color)
                        .accessibilityLabel("Screenshot: \(name)")
                    }
                }
            }
            Toggle(isOn: $deviceSettings.potatoMode) {
                VStack(alignment: .leading) {
                    Text("Potato Mode")
                    Text("Turns off animation and texture on this device.")
                        .font(.footnote).foregroundStyle(K.mutedInk.color)
                }
            }
            .frame(minHeight: 56)
            PrimaryButton(title: "Start without an account")
            SecondaryButton(title: "Open the demo")
            NavigationLink("Sign in") { SignInView() }
                .frame(minHeight: 44)
            MonoCount(text: "Free · no ads · no tracking", size: .caption)
            StatesShowcase(empty: "Signed-out root; no empty state.",
                           error: "The demo couldn't be opened. Start without an account instead.")
        }
    }
}

struct SignInView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    var body: some View {
        DraftScreen("Account") {
            Text("Optional. Studying never needs an account.")
                .foregroundStyle(K.ink.color)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Email").font(.subheadline.weight(.semibold))
                    TextField("you@example.com", text: $email)
                        .font(.callout)
                        .textContentType(.emailAddress)
                        .autocapitalization(.none)
                        .frame(minHeight: 44)
                    Rectangle().fill(K.hairline.color).frame(height: 1)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Password").font(.subheadline.weight(.semibold))
                    HStack {
                        Group {
                            if showPassword { TextField("Password", text: $password) }
                            else { SecureField("Password", text: $password) }
                        }
                        .font(.callout)
                        .textContentType(.password)
                        Button(showPassword ? "Hide" : "Show") { showPassword.toggle() }
                            .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    Rectangle().fill(K.hairline.color).frame(height: 1)
                }
            }
            .foregroundStyle(K.ink.color)
            PrimaryButton(title: "Sign in")
            Button("Create account") {}.frame(minHeight: 44)
            // [P] Proposed only — not built as an existing feature.
            HStack {
                Image(systemName: "apple.logo")
                Text("Sign in with Apple").font(.headline)
                Spacer()
                Text("Proposed").font(.caption.weight(.bold)).foregroundStyle(K.grape.color)
            }
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(K.grape.color, style: StrokeStyle(lineWidth: 1, dash: [5])))
            .foregroundStyle(K.mutedInk.color)
            .accessibilityLabel("Sign in with Apple, proposed feature, not available")
            SectionHead(title: "Signed in (demo)")
            DraftRow(title: "Demo profile", detail: "Synced · last snapshot today 14:02 (demo)",
                     systemImage: "person.circle")
            Text("Sync uploads your whole library as one snapshot. Changes made on two devices are not merged item by item.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            SecondaryButton(title: "Sync now")
            Button("Sign out", role: .destructive) {}.frame(minHeight: 44)
            StatesShowcase(empty: "No account needed for local study.",
                           error: "Email or password is incorrect.")
        }
    }
}

struct DashboardView: View {
    private let week: [(String, Int)] = [("Mon", 18), ("Tue", 24), ("Wed", 12),
                                         ("Thu", 30), ("Fri", 22), ("Sat", 36), ("Sun", 0)]
    var body: some View {
        DraftScreen("Home") {
            ZStack(alignment: .leading) {
                DotGridBackground(tint: K.grape.color).frame(height: 84)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Today").font(DesignTokens.Typography.display(34)).accessibilityAddTraits(.isHeader)
                    Rectangle().fill(K.coralInk.color).frame(width: 64, height: 3)
                }
                .foregroundStyle(K.ink.color)
            }
            HeroCard {
                VStack(alignment: .leading, spacing: 10) {
                    MonoCount(text: "24 due", size: .largeTitle)
                    Text("18 overdue · 6 new").foregroundStyle(K.ink.color)
                    NavigationLink { StudySessionView() } label: {
                        Text("Start review").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(K.coralInk.color)
                            .foregroundStyle(K.onAccent.color)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .accessibilityElement(children: .contain)
            HStack(spacing: 24) {
                VStack(alignment: .leading) {
                    MonoCount(text: "12 days", size: .title3)
                    Text("Streak").font(.footnote).foregroundStyle(K.mutedInk.color)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Level 7 · 340 / 500 XP").font(.title3.monospaced()).foregroundStyle(K.grape.color)
                    ProgressRule(fraction: 0.68)
                }
            }
            SectionHead(title: "Continue studying")
            NavigationLink { DeckDetailView() } label: {
                StickerCard(title: "Biology 101 (demo)", detail: "14 / 40 · 14 DUE")
            }
            NavigationLink { CourseReaderView() } label: {
                DraftRow(title: "Algebra foundations (demo)", detail: "9 of 24 lessons", systemImage: "graduationcap")
            }
            SectionHead(title: "Weak spots")
            DraftRow(title: "Mitosis phases (demo)", detail: "3 lapses · leech", systemImage: "exclamationmark.triangle")
            NavigationLink { FocusTimerView() } label: {
                DraftRow(title: "Focus timer", detail: "25 min", systemImage: "timer")
            }
            SectionHead(title: "This week")
            Chart(week, id: \.0) { item in
                BarMark(x: .value("Day", item.0), y: .value("Cards", item.1))
                    .foregroundStyle(K.coralInk.color)
            }
            .frame(height: 120)
            .accessibilityLabel("142 cards this week (demo)")
            NavigationLink("See progress") { ProgressHomeView() }.frame(minHeight: 44)
            NavigationLink("Landing / onboarding draft") { LandingView() }.frame(minHeight: 44)
            StatesShowcase(empty: "Nothing to review yet. Create a deck, import JSON from Prompt Forge, or open the demo.",
                           error: "Your study data couldn't be read. Nothing was changed.")
        }
    }
}

struct LibraryView: View {
    @State private var collection = 0
    @State private var search = ""
    private let collections = ["Deck Library", "Modules", "Courses"]
    var body: some View {
        DraftScreen("Library") {
            Picker("Collection", selection: $collection) {
                ForEach(collections.indices, id: \.self) { Text(collections[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            HStack {
                ForEach(["All", "Favorites", "Biology", "Math"], id: \.self) { chip in
                    Text(chip).font(.subheadline.weight(chip == "All" ? .bold : .regular))
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(chip == "All" ? K.grape.color : Color.clear)
                        .foregroundStyle(chip == "All" ? K.onAccent.color : K.ink.color)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(chip == "All" ? K.grape.color : K.hairlineStrong.color))
                }
            }
            if collection == 0 {
                NavigationLink { DeckDetailView() } label: {
                    StickerCard(title: "Biology 101 (demo)", detail: "120 CARDS · 14 DUE · FAVORITE")
                }
                StickerCard(title: "Filipino vocab (demo)", detail: "80 CARDS · 3 DUE", grape: true)
            } else if collection == 1 {
                NavigationLink { ModuleReaderView() } label: {
                    DraftRow(title: "Cell structure (demo)", detail: "6 of 12 blocks", systemImage: "square.grid.2x2")
                }
            } else {
                NavigationLink { CourseReaderView() } label: {
                    DraftRow(title: "Algebra foundations (demo)", detail: "9 of 24 lessons", systemImage: "graduationcap")
                }
            }
            MonoCount(text: "Showing 50 of 312 (demo paging)", size: .caption)
            NavigationLink { PromptForgeView() } label: {
                Label("Import JSON / Prompt Forge", systemImage: "sparkles")
                    .frame(minHeight: 52)
            }
            StatesShowcase(empty: "No decks yet. Create one, or generate one with Prompt Forge and import the JSON.",
                           error: "This collection couldn't be loaded.")
        }
        .searchable(text: $search, prompt: "Search library")
    }
}

struct DeckDetailView: View {
    @State private var segment = 0
    var body: some View {
        DraftScreen("Biology 101") {
            MonoCount(text: "120 cards · 14 due · 6 new · 3 suspended · 2 leeches (demo)")
            Picker("Section", selection: $segment) {
                Text("Questions").tag(0); Text("Path").tag(1); Text("Bookmarks").tag(2)
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
            if segment == 0 {
                ForEach(QuestionType.allCases, id: \.rawValue) { type in
                    DraftRow(title: "Demo \(type.rawValue) question",
                             detail: type.rawValue, systemImage: "questionmark.circle")
                }
                NavigationLink("Add question (editor draft)") { QuestionEditorView() }
                    .frame(minHeight: 44)
            } else if segment == 1 {
                ForEach(["Foundations", "Cell division", "Genetics"], id: \.self) { stage in
                    DraftRow(title: stage, detail: "Stage progress (demo)", systemImage: "flag")
                }
            } else {
                DraftRow(title: "Bookmarked demo question", detail: "Bookmark · Note", systemImage: "bookmark")
            }
            HStack(spacing: 12) {
                NavigationLink { StudySessionView() } label: {
                    Text("Study").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                        .background(K.coralInk.color).foregroundStyle(K.onAccent.color)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                NavigationLink { QuizView() } label: {
                    Text("Quiz").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.ink.color, lineWidth: 2))
                        .foregroundStyle(K.ink.color)
                }
            }
            NavigationLink("Print this deck") { PrintStudioView() }.frame(minHeight: 44)
            StatesShowcase(empty: "This deck has no questions. Add one now or import JSON.",
                           error: "This question couldn't be saved. Your edits are still here. Try again.")
        }
    }
}

struct QuestionEditorView: View {
    @State private var type = QuestionType.multipleChoice
    @State private var prompt = ""
    var body: some View {
        DraftScreen("Edit question") {
            Picker("Question type", selection: $type) {
                ForEach(QuestionType.allCases, id: \.rawValue) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            MonoCount(text: "Raw value: \(type.rawValue)", size: .caption)
            TextField("Question prompt", text: $prompt, axis: .vertical)
                .font(.callout).frame(minHeight: 52)
            Text("Type-specific fields, explanation, tutor note, bookmark and suspend toggles render here per type (draft). Options shuffle at study time; the editor stores correct order.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            PrimaryButton(title: "Save")
        }
    }
}

struct StudySessionView: View {
    @State private var revealed = false
    @State private var index = 12
    var body: some View {
        DraftScreen("Study") {
            MonoCount(text: "\(index) / 40 (demo)")
            ProgressRule(fraction: Double(index) / 40)
            HeroCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What organelle produces most of a cell's ATP? (demo)")
                        .font(.title3).foregroundStyle(K.ink.color)
                    if revealed {
                        Text("Mitochondrion").font(.headline).foregroundStyle(K.coralInk.color)
                        Text("Explanation and tutor note appear here, open by default.")
                            .font(.subheadline).foregroundStyle(K.mutedInk.color)
                    }
                }
            }
            if !revealed {
                PrimaryButton(title: "Show answer") { revealed = true }
            } else {
                HStack(spacing: 8) {
                    ForEach(["Again", "Hard", "Good", "Easy"], id: \.self) { grade in
                        Button(grade) { revealed = false; index = min(index + 1, 40) }
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
                            .foregroundStyle(K.ink.color)
                            .accessibilityLabel("Grade \(grade)")
                    }
                }
            }
            Text("All nine question types share this container; answers shuffle everywhere, matching lists shuffle independently.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            StatesShowcase(empty: "Nothing to study here. Cards show up when they're due or new.",
                           error: "This question couldn't be shown. Skip or edit it.")
        }
    }
}

struct QuizView: View {
    @State private var answered = 7
    var body: some View {
        DraftScreen("Quiz") {
            MonoCount(text: "18:42 · \(answered) / 30 (demo timer)")
            ErrorBanner(message: "Resume quiz · 14 of 30 answered · 12:40 left (demo saved session)",
                        actionTitle: "Resume")
            Text("Demo multiple-choice question. No instant feedback in quiz mode.")
                .foregroundStyle(K.ink.color)
            ForEach(["Option A", "Option B", "Option C", "Option D"], id: \.self) { option in
                Button(option) { answered = min(answered + 1, 30) }
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .foregroundStyle(K.ink.color)
            }
            HStack {
                SecondaryButton(title: "Previous")
                SecondaryButton(title: "Flag")
                PrimaryButton(title: "Next")
            }
            SectionHead(title: "Results (demo)")
            MonoCount(text: "24 / 30 · 80% · per-type breakdown in review list", size: .title3)
            StatesShowcase(empty: "Add questions to this deck to take a quiz.",
                           error: "This quiz couldn't be restored. Start a new one.")
        }
    }
}

struct ReviewView: View {
    @State private var segment = 0
    var body: some View {
        DraftScreen("Review") {
            HeroCard {
                VStack(alignment: .leading, spacing: 8) {
                    MonoCount(text: "24 due", size: .largeTitle)
                    Text("18 overdue · 6 new. Overdue cards come first, then new cards.")
                        .foregroundStyle(K.ink.color)
                }
            }
            Text("New cards today: 6 of your daily limit (demo)")
                .font(.subheadline).foregroundStyle(K.mutedInk.color)
            Picker("Section", selection: $segment) {
                Text("Queue").tag(0); Text("Weak spots").tag(1); Text("Leeches").tag(2)
            }
            .pickerStyle(.segmented).frame(minHeight: 44)
            if segment == 0 {
                DraftRow(title: "Biology 101 (demo)", detail: "overdue 9 · new 3")
                DraftRow(title: "Filipino vocab (demo)", detail: "overdue 9 · new 3")
            } else if segment == 1 {
                DraftRow(title: "Mitosis phases (demo)", detail: "3 lapses", systemImage: "exclamationmark.triangle")
            } else {
                DraftRow(title: "Leech card (demo)", detail: "3 lapses · Suspend / Edit", systemImage: "exclamationmark.triangle")
                DraftRow(title: "Suspended (demo)", detail: "Excluded from review · Unsuspend", systemImage: "pause.circle")
            }
            HStack(spacing: 12) {
                NavigationLink { StudySessionView() } label: {
                    Text("Start review").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                        .background(K.coralInk.color).foregroundStyle(K.onAccent.color)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                SecondaryButton(title: "Cram mode")
            }
            StatesShowcase(empty: "All caught up. Nothing is due today.",
                           error: "The review queue couldn't be built. Nothing was changed.")
        }
    }
}
