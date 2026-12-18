import SwiftUI

/// Deck Library (real persistence) + deck detail/editor (UI draft
/// 2.4/2.5). Modules/Courses segments are the real Phase 4 lists;
/// exactly three collections, per Fred's library rule.
struct LibraryView: View {
    @EnvironmentObject private var learning: LearningStore
    @State private var collection = 0
    @State private var search = ""
    @State private var favoritesOnly = false
    @State private var sort = "recent"
    @State private var showingNewDeck = false
    /// Phase 8 pagination: first page materialises immediately, the
    /// rest pages in on demand however large the library grows.
    @State private var deckWindow = PagedWindow()
    private let collections = ["Deck Library", "Modules", "Courses"]

    private var filteredDecks: [DeckModel] {
        var decks = learning.decks
        if favoritesOnly { decks = decks.filter(\.favorite) }
        if !search.isEmpty {
            decks = decks.filter {
                $0.title.localizedCaseInsensitiveContains(search)
                    || $0.subject.localizedCaseInsensitiveContains(search)
                    || $0.tags.contains {
                        $0.localizedCaseInsensitiveContains(search)
                    }
            }
        }
        switch sort {
        case "name":
            decks.sort { $0.title.localizedCaseInsensitiveCompare($1.title)
                == .orderedAscending }
        case "added":
            decks.sort { $0.createdAt > $1.createdAt }
        case "due":
            let now = LearningStore.nowMs
            decks.sort {
                SrsEngine.deckStats(deck: $0, now: now).due
                    > SrsEngine.deckStats(deck: $1, now: now).due
            }
        default:
            decks.sort {
                ($0.lastStudiedAt ?? $0.createdAt)
                    > ($1.lastStudiedAt ?? $1.createdAt)
            }
        }
        return decks
    }

    var body: some View {
        LearningScreen("Library") {
            Picker("Collection", selection: $collection) {
                ForEach(collections.indices, id: \.self) {
                    Text(collections[$0]).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Library collection")

            if collection == 0 {
                deckLibrary
            } else if collection == 1 {
                ModuleListContent()
            } else {
                CourseListContent()
            }
        }
        .searchable(text: $search, prompt: "Search library")
        .onChange(of: search) { _ in deckWindow.reset() }
        .onChange(of: favoritesOnly) { _ in deckWindow.reset() }
        .onChange(of: sort) { _ in deckWindow.reset() }
        .task { await learning.loadIfNeeded() }
        .sheet(isPresented: $showingNewDeck) {
            DeckEditorSheet(deckID: nil)
        }
        .overlay(alignment: .bottomTrailing) {
            if collection == 0 {
                Button {
                    showingNewDeck = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(K.onAccent.color)
                        .frame(width: 56, height: 56)
                        .background(K.coralInk.color)
                        .clipShape(Circle())
                }
                .padding(16)
                .accessibilityLabel("Add to library")
                .accessibilityHint("Create a new deck")
            }
        }
    }

    @ViewBuilder
    private var deckLibrary: some View {
        HStack(spacing: 10) {
            Toggle("Favorites", isOn: $favoritesOnly)
                .frame(minHeight: 44)
            Spacer()
            Menu {
                Picker("Sort decks", selection: $sort) {
                    Text("Recently studied").tag("recent")
                    Text("Name").tag("name")
                    Text("Date added").tag("added")
                    Text("Most due").tag("due")
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
                    .frame(minHeight: 44)
            }
            .accessibilityLabel("Sort decks")
        }
        if let error = learning.errorMessage {
            ErrorBanner(message: error, actionTitle: "Retry")
        }
        if learning.isLoading && learning.decks.isEmpty {
            SkeletonBlock(); SkeletonBlock(height: 14)
        } else if learning.decks.isEmpty {
            EmptyStateView(
                title: "No decks yet",
                message: "Create one, or import a backup from Settings › "
                    + "Backup and restore.")
            PrimaryButton(title: "Create deck") { showingNewDeck = true }
        } else if filteredDecks.isEmpty {
            EmptyStateView(
                title: "No matches",
                message: "No matches for \"\(search)\". Check the spelling "
                    + "or clear filters.")
        } else {
            ForEach(deckWindow.visible(of: filteredDecks)) { deck in
                deckRow(deck)
            }
            if deckWindow.hasMore(total: filteredDecks.count) {
                SecondaryButton(
                    title: "Show more decks ("
                        + "\(deckWindow.remaining(total: filteredDecks.count))"
                        + " remaining)") {
                    deckWindow.showMore(total: filteredDecks.count)
                }
                .accessibilityIdentifier("library.showMoreDecks")
            }
            MonoCount(text: "Showing "
                      + "\(min(deckWindow.visibleCount, filteredDecks.count))"
                      + " of \(filteredDecks.count) decks"
                      + (filteredDecks.count == learning.decks.count
                         ? "" : " (\(learning.decks.count) total)"),
                      size: .caption)
        }
    }

    private func deckRow(_ deck: DeckModel) -> some View {
        let stats = SrsEngine.deckStats(deck: deck, now: LearningStore.nowMs)
        return NavigationLink {
            DeckDetailView(deckID: deck.id)
        } label: {
            StickerCard(
                title: deck.title,
                detail: "\(deck.questions.count) CARDS · \(stats.due) DUE"
                    + (deck.favorite ? " · FAVORITE" : "")
                    + (deck.tags.isEmpty ? ""
                       : " · " + deck.tags.joined(separator: ", ").uppercased()),
                grape: deck.favorite)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(deck.title), deck, \(deck.questions.count) "
            + "cards, \(stats.due) due\(deck.favorite ? ", favorite" : "")")
        .contextMenu {
            Button(deck.favorite ? "Remove favorite" : "Favorite",
                   systemImage: deck.favorite ? "star.slash" : "star") {
                Task { await learning.toggleFavorite(deckID: deck.id) }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                Task { await learning.duplicateDeck(id: deck.id) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await learning.deleteDeck(id: deck.id) }
            }
        }
    }
}

/// Create/edit deck metadata.
struct DeckEditorSheet: View {
    @EnvironmentObject private var learning: LearningStore
    @Environment(\.dismiss) private var dismiss
    let deckID: String?
    @State private var title = ""
    @State private var subject = ""
    @State private var description = ""
    @State private var tagsText = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Deck") {
                    TextField("Title", text: $title)
                        .frame(minHeight: 44)
                    TextField("Subject", text: $subject)
                        .frame(minHeight: 44)
                    TextField("Description (optional)", text: $description,
                              axis: .vertical)
                        .frame(minHeight: 44)
                    TextField("Tags, comma separated", text: $tagsText)
                        .frame(minHeight: 44)
                        .autocapitalization(.none)
                }
                if title.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("Add a title to save.")
                        .font(.footnote).foregroundStyle(K.coralInk.color)
                }
            }
            .font(DesignTokens.Typography.body())
            .navigationTitle(deckID == nil ? "New deck" : "Edit deck")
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
                guard !loaded, let deckID, let deck = learning.deck(id: deckID)
                else { return }
                loaded = true
                title = deck.title
                subject = deck.subject
                description = deck.deckDescription ?? ""
                tagsText = deck.tags.joined(separator: ", ")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let tags = tagsText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        Task {
            if let deckID {
                await learning.updateDeck(
                    id: deckID, title: title, subject: subject,
                    description: description, tags: tags)
            } else {
                await learning.createDeck(title: title, subject: subject,
                                          tags: tags)
            }
            dismiss()
        }
    }
}

// MARK: - Deck detail

struct DeckDetailView: View {
    @EnvironmentObject private var learning: LearningStore
    @Environment(\.dismiss) private var dismiss
    let deckID: String
    @State private var segment = 0
    @State private var typeFilter: String?
    @State private var editingQuestion: QuestionModel?
    @State private var addingQuestion = false
    @State private var editingDeck = false
    @State private var confirmingDelete = false
    @State private var studyMode: StudyLaunch?
    @State private var showingQuizSetup = false

    private var deck: DeckModel? { learning.deck(id: deckID) }

    var body: some View {
        Group {
            if let deck {
                detail(deck)
            } else {
                LearningScreen("Deck") {
                    EmptyStateView(title: "Deck not found",
                                   message: "It may have been deleted.")
                }
            }
        }
        .task { await learning.loadIfNeeded() }
        .sheet(isPresented: $editingDeck) { DeckEditorSheet(deckID: deckID) }
        .sheet(isPresented: $addingQuestion) {
            QuestionEditorSheet(deckID: deckID, question: nil)
        }
        .sheet(item: $editingQuestion) { question in
            QuestionEditorSheet(deckID: deckID, question: question)
        }
        .sheet(isPresented: $showingQuizSetup) {
            QuizSetupSheet(deckIDs: [deckID])
        }
        .fullScreenCover(item: $studyMode) { launch in
            StudySessionView(launch: launch)
        }
        .confirmationDialog(
            "Delete \"\(deck?.title ?? "deck")\"?",
            isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete deck", role: .destructive) {
                Task {
                    await learning.deleteDeck(id: deckID)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes \(deck?.questions.count ?? 0) questions from "
                 + "this device. Export a backup first if you might need them.")
        }
    }

    @ViewBuilder
    private func detail(_ deck: DeckModel) -> some View {
        let now = LearningStore.nowMs
        let stats = SrsEngine.deckStats(deck: deck, now: now)
        let leeches = SrsEngine.collectLeeches(decks: [deck]).count
        LearningScreen(deck.title) {
            if let description = deck.deckDescription, !description.isEmpty {
                Text(description).foregroundStyle(K.mutedInk.color)
            }
            MonoCount(text: "\(deck.questions.count) cards · \(stats.due) due · "
                      + "\(stats.fresh) new · \(deck.suspended.count) suspended · "
                      + "\(leeches) leeches", size: .footnote)
            if !deck.tags.isEmpty {
                MonoCount(text: deck.tags.joined(separator: " · "), size: .caption)
            }
            Picker("Section", selection: $segment) {
                Text("Questions").tag(0)
                Text("Path").tag(1)
                Text("Bookmarks").tag(2)
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Deck section")

            switch segment {
            case 1:
                LearningPathSection(deck: deck) { items in
                    studyMode = StudyLaunch(title: "Path practice",
                                            items: items, mode: .study)
                }
            case 2:
                bookmarkList(deck)
            default:
                questionList(deck)
            }

            HStack(spacing: 12) {
                PrimaryButton(title: "Study") {
                    let items = deck.questions
                        .filter { SrsEngine.isCardActive(deck: deck,
                                                         questionID: $0.id) }
                        .map { StudyItem(deckId: deck.id, deckTitle: deck.title,
                                         question: $0,
                                         card: deck.srs[$0.id]) }
                    studyMode = StudyLaunch(
                        title: deck.title,
                        items: Shuffling.shuffled(items), mode: .study)
                }
                SecondaryButton(title: "Quiz") { showingQuizSetup = true }
            }
            HStack(spacing: 12) {
                Button(deck.favorite ? "Favorited" : "Favorite",
                       systemImage: deck.favorite ? "star.fill" : "star") {
                    Task { await learning.toggleFavorite(deckID: deck.id) }
                }
                .frame(minHeight: 44)
                Spacer()
                Menu {
                    Button("Edit deck", systemImage: "pencil") {
                        editingDeck = true
                    }
                    Button("Duplicate", systemImage: "plus.square.on.square") {
                        Task { await learning.duplicateDeck(id: deck.id) }
                    }
                    Button("Cram this deck", systemImage: "bolt") {
                        studyMode = StudyLaunch(
                            title: "Cram · \(deck.title)",
                            items: CramEngine.buildQueue(
                                decks: [deck], deckIds: [deck.id],
                                order: .random, count: 20),
                            mode: .cram)
                    }
                    Button("Delete deck", systemImage: "trash",
                           role: .destructive) { confirmingDelete = true }
                } label: {
                    Label("More deck actions", systemImage: "ellipsis.circle")
                        .frame(minHeight: 44)
                }
            }
            .foregroundStyle(K.ink.color)
        }
    }

    @ViewBuilder
    private func questionList(_ deck: DeckModel) -> some View {
        HStack {
            SectionHead(title: "Questions")
            Spacer()
            Menu {
                Button("All types") { typeFilter = nil }
                ForEach(QuestionType.allCases, id: \.rawValue) { type in
                    Button(type.label) { typeFilter = type.rawValue }
                }
            } label: {
                Label(typeFilter ?? "Filter", systemImage: "line.3.horizontal.decrease")
                    .frame(minHeight: 44)
            }
            .accessibilityLabel("Filter questions by type")
        }
        if deck.questions.isEmpty {
            EmptyStateView(title: "No questions",
                           message: "This deck has no questions. Add one now "
                               + "or import a backup.")
        }
        let shown = deck.questions.filter {
            typeFilter == nil || $0.typeRaw == typeFilter
        }
        ForEach(shown) { question in
            questionRow(deck: deck, question: question)
        }
        PrimaryButton(title: "Add question") { addingQuestion = true }
    }

    @ViewBuilder
    private func bookmarkList(_ deck: DeckModel) -> some View {
        let bookmarked = deck.questions.filter { deck.isBookmarked($0.id) }
        if bookmarked.isEmpty {
            EmptyStateView(title: "No bookmarks",
                           message: "Bookmark a question and it shows up here.")
        }
        ForEach(bookmarked) { question in
            questionRow(deck: deck, question: question)
        }
        if !bookmarked.isEmpty {
            PrimaryButton(title: "Study bookmarks") {
                studyMode = StudyLaunch(
                    title: "Bookmarks",
                    items: Shuffling.shuffled(bookmarked
                        .filter { !deck.isSuspended($0.id) }
                        .map { StudyItem(deckId: deck.id, deckTitle: deck.title,
                                         question: $0, card: deck.srs[$0.id]) }),
                    mode: .study)
            }
        }
    }

    private func questionRow(deck: DeckModel,
                             question: QuestionModel) -> some View {
        let card = deck.srs[question.id]
        let suspended = deck.isSuspended(question.id)
        var badges: [String] = []
        if deck.isBookmarked(question.id) { badges.append("Bookmark") }
        if deck.notes[question.id] != nil { badges.append("Note") }
        if suspended { badges.append("Suspended") }
        if let card, card.lapses >= SrsEngine.leechThreshold {
            badges.append("Leech · \(card.lapses) lapses")
        }
        return Button {
            editingQuestion = question
        } label: {
            HStack(spacing: 12) {
                Image(systemName: question.type?.systemImage
                      ?? "questionmark.circle")
                    .foregroundStyle(K.coralInk.color)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(question.prompt)
                        .font(.body).foregroundStyle(K.ink.color)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    MonoCount(text: ([question.type?.label ?? question.typeRaw]
                                     + badges).joined(separator: " · "),
                              size: .caption)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(K.mutedInk.color)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 56)
            .opacity(suspended ? 0.55 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(question.type?.label ?? question.typeRaw). "
            + "\(question.prompt). \(badges.joined(separator: ", "))")
        .contextMenu {
            Button(deck.isBookmarked(question.id)
                   ? "Remove bookmark" : "Bookmark", systemImage: "bookmark") {
                Task {
                    await learning.toggleBookmark(deckID: deck.id,
                                                  questionID: question.id)
                }
            }
            Button(suspended ? "Unsuspend" : "Suspend",
                   systemImage: suspended ? "play.circle" : "pause.circle") {
                Task {
                    await learning.setSuspended(deckID: deck.id,
                                                questionID: question.id,
                                                suspended: !suspended)
                }
            }
            Button("Delete question", systemImage: "trash",
                   role: .destructive) {
                Task {
                    await learning.deleteQuestion(deckID: deck.id,
                                                  questionID: question.id)
                }
            }
        }
    }
}

// MARK: - Learning path section

struct LearningPathSection: View {
    @EnvironmentObject private var learning: LearningStore
    let deck: DeckModel
    var practice: ([StudyItem]) -> Void

    var body: some View {
        if let path = deck.learningPath {
            let stats = LearningPaths.stats(path: path)
            let audit = LearningPaths.audit(path: path, deck: deck)
            MonoCount(text: "\(stats.completedStages)/\(stats.stageCount) stages · "
                      + "\(Int(stats.masteryPct.rounded()))% mastery · "
                      + "~\(Int(path.estimatedMinutes.rounded())) min",
                      size: .footnote)
            ProgressRule(fraction: stats.masteryPct / 100)
            if !audit.isClean {
                ErrorBanner(message: "Path audit: "
                    + "\(audit.uncoveredQuestionIds.count) uncovered, "
                    + "\(audit.danglingQuestionIds.count) dangling cards. "
                    + "Regenerate to repair.")
            }
            ForEach(path.stages) { stage in
                let unlocked = LearningPaths.isStageUnlocked(
                    path: path, stageId: stage.id)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: stage.progress.status == "completed"
                              ? "checkmark.circle.fill"
                              : unlocked ? "flag" : "lock")
                            .foregroundStyle(K.coralInk.color)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stage.title).font(.headline)
                                .foregroundStyle(K.ink.color)
                            MonoCount(text: "\(stage.purpose) · "
                                      + "\(Int(stage.masteryPct.rounded()))% · "
                                      + "\(stage.progress.status)",
                                      size: .caption)
                        }
                        Spacer()
                        Button("Practice") {
                            Task {
                                await learning.markStageStarted(
                                    deckID: deck.id, stageID: stage.id)
                            }
                            let ids = Set(stage.activities
                                .flatMap(\.questions).map(\.questionId))
                            practice(deck.questions
                                .filter { ids.contains($0.id)
                                    && !deck.isSuspended($0.id) }
                                .map { StudyItem(deckId: deck.id,
                                                 deckTitle: deck.title,
                                                 question: $0,
                                                 card: deck.srs[$0.id]) })
                        }
                        .frame(minHeight: 44)
                        .disabled(!unlocked)
                        .accessibilityLabel("Practice stage \(stage.title)"
                            + (unlocked ? "" : ", locked"))
                    }
                    ProgressRule(fraction: stage.masteryPct / 100)
                }
                .padding(.vertical, 6)
            }
            HStack(spacing: 12) {
                SecondaryButton(title: "Regenerate path") {
                    Task { await learning.generateLearningPath(deckID: deck.id) }
                }
                Button("Remove path", role: .destructive) {
                    Task { await learning.removeLearningPath(deckID: deck.id) }
                }
                .frame(minHeight: 44)
            }
        } else {
            EmptyStateView(title: "No learning path",
                           message: "Generate stages from this deck's "
                               + "concepts, in order, with mastery checks.")
            PrimaryButton(title: "Generate learning path") {
                Task { await learning.generateLearningPath(deckID: deck.id) }
            }
        }
    }
}
