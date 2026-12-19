import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Notebook list / sections / pages (UI draft 2.12, Bound Edition +
/// homepage accents: colour spine blocks, mono counts, hairlines,
/// sticker cards in light mode). Real data from NotebookStore.
struct NotebooksView: View {
    @EnvironmentObject private var notebooks: NotebookStore
    @State private var searchText = ""
    @State private var showingCreate = false
    @State private var showingPageSearch = false
    @State private var importKind: ImportKind?
    @State private var pendingDelete: NotebookModel?

    enum ImportKind: Identifiable {
        case bundle, pdf
        var id: String { self == .bundle ? "bundle" : "pdf" }
        var types: [UTType] { self == .bundle ? [.json] : [.pdf] }
    }

    private var filtered: [NotebookModel] {
        guard !searchText.isEmpty else { return notebooks.displayNotebooks }
        return notebooks.displayNotebooks.filter {
            $0.title.localizedCaseInsensitiveContains(searchText)
                || $0.subject.localizedCaseInsensitiveContains(searchText)
                || $0.tags.contains {
                    $0.localizedCaseInsensitiveContains(searchText)
                }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if notebooks.isLoading, notebooks.notebooks.isEmpty {
                    SkeletonBlock(height: 72)
                    SkeletonBlock(height: 72)
                } else if filtered.isEmpty {
                    EmptyStateView(
                        title: "No notebooks yet",
                        message: "Create one to write by hand or annotate a PDF.")
                } else {
                    ForEach(filtered) { notebook in
                        NavigationLink {
                            NotebookDetailView(notebookID: notebook.id)
                        } label: {
                            notebookRow(notebook)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(notebook.favorite
                                   ? "Remove favourite" : "Favourite",
                                   systemImage: "star") {
                                Task {
                                    await notebooks.toggleFavorite(
                                        id: notebook.id)
                                }
                            }
                            Button("Duplicate", systemImage: "doc.on.doc") {
                                Task {
                                    await notebooks.duplicateNotebook(
                                        id: notebook.id)
                                }
                            }
                            Button("Delete notebook", systemImage: "trash",
                                   role: .destructive) {
                                pendingDelete = notebook
                            }
                        }
                    }
                }
                if let error = notebooks.errorMessage {
                    ErrorBanner(message: error)
                }
                if let notice = notebooks.noticeMessage {
                    ErrorBanner(message: notice)
                }
            }
            .padding(16)
        }
        .background(K.paper.color.ignoresSafeArea())
        .navigationTitle("Notebooks")
        .toolbarBackground(K.paper.color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .searchable(text: $searchText, prompt: "Search notebooks")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    showingPageSearch = true
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Search inside notebooks")
                Menu {
                    Button("New notebook", systemImage: "plus") {
                        showingCreate = true
                    }
                    Button("Import notebook bundle…",
                           systemImage: "square.and.arrow.down") {
                        importKind = .bundle
                    }
                    Button("Import PDF…", systemImage: "doc.badge.plus") {
                        importKind = .pdf
                    }
                } label: {
                    Image(systemName: "plus.circle")
                }
                .accessibilityLabel("Add notebook")
            }
        }
        .sheet(isPresented: $showingCreate) {
            CreateNotebookSheet()
        }
        .sheet(isPresented: $showingPageSearch) {
            NotebookPageSearchView()
        }
        .fileImporter(
            isPresented: Binding(
                get: { importKind != nil },
                set: { if !$0 { importKind = nil } }),
            allowedContentTypes: importKind?.types ?? [.json]
        ) { result in
            let kind = importKind
            importKind = nil
            handleImport(result: result, kind: kind)
        }
        .confirmationDialog(
            "Delete this notebook and all its pages?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete notebook", role: .destructive) {
                if let pendingDelete {
                    Task { await notebooks.deleteNotebook(id: pendingDelete.id) }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
        .task { await notebooks.loadIfNeeded() }
    }

    private func handleImport(result: Result<URL, Error>,
                              kind: ImportKind?) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            notebooks.errorMessage = "That file couldn't be read."
            return
        }
        Task {
            switch kind {
            case .bundle:
                _ = await notebooks.importBundleData(data)
            case .pdf:
                let title = url.deletingPathExtension().lastPathComponent
                _ = await notebooks.importPDF(data: data, title: title)
            case nil:
                break
            }
        }
    }

    private func notebookRow(_ notebook: NotebookModel) -> some View {
        HeroCard {
            HStack(spacing: 12) {
                Rectangle()
                    .fill(Color(UIColor(hex: notebook.color)))
                    .frame(width: 8)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(notebook.emoji) \(notebook.title)")
                        .font(DesignTokens.Typography.headline())
                        .foregroundStyle(K.ink.color)
                    Text(notebook.subject)
                        .font(.subheadline)
                        .foregroundStyle(K.mutedInk.color)
                    MonoCount(text: "\(notebook.pageIds.count) pages · "
                        + "\(notebook.sections.count) sections"
                        + (notebook.isTextbook ? " · textbook" : ""))
                }
                Spacer()
                if notebook.favorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(K.coralInk.color)
                        .accessibilityLabel("Favourite")
                }
                Image(systemName: "chevron.right")
                    .foregroundStyle(K.mutedInk.color)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(notebook.title), \(notebook.subject), "
            + "\(notebook.pageIds.count) pages")
    }
}

// MARK: - Create

struct CreateNotebookSheet: View {
    @EnvironmentObject private var notebooks: NotebookStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var subject = "General"
    @State private var emoji = "📓"
    @State private var color = NotebookConstants.noteColors[0]
    @State private var template: PageTemplate = .lined
    @State private var sizeID = "a4"

    var body: some View {
        NavigationStack {
            Form {
                Section("Notebook") {
                    TextField("Title", text: $title)
                    TextField("Subject", text: $subject)
                    TextField("Emoji", text: $emoji)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(NotebookConstants.noteColors,
                                    id: \.self) { hex in
                                Button {
                                    color = hex
                                } label: {
                                    Circle()
                                        .fill(Color(UIColor(hex: hex)))
                                        .frame(width: 32, height: 32)
                                        .overlay(Circle().stroke(
                                            color == hex
                                                ? K.coralInk.color
                                                : K.hairlineStrong.color,
                                            lineWidth: 2))
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityLabel(
                                    "Notebook colour \(hex)\(color == hex ? ", selected" : "")")
                            }
                        }
                    }
                }
                Section("First page") {
                    Picker("Template", selection: $template) {
                        ForEach(PageTemplate.allCases) { template in
                            Text(template.label).tag(template)
                        }
                    }
                    Picker("Page size", selection: $sizeID) {
                        ForEach(NotebookConstants.pageSizes, id: \.id) { size in
                            Text("\(size.label) · \(Int(size.width))×\(Int(size.height))")
                                .tag(size.id)
                        }
                    }
                }
            }
            .navigationTitle("New notebook")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let size = NotebookConstants.pageSizes.first {
                            $0.id == sizeID
                        } ?? NotebookConstants.pageSizes[0]
                        Task {
                            _ = await notebooks.createNotebook(
                                title: title.trimmingCharacters(
                                    in: .whitespaces).isEmpty
                                    ? "Untitled notebook" : title,
                                subject: subject, color: color,
                                emoji: emoji.isEmpty ? "📓" : emoji,
                                template: template,
                                width: size.width, height: size.height)
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Detail: sections + page grid

struct NotebookDetailView: View {
    @EnvironmentObject private var notebooks: NotebookStore
    let notebookID: String
    @State private var selectedSectionID: String?
    @State private var showingStudyText = false
    @State private var showingAddSection = false
    @State private var newSectionName = ""
    @State private var renamingSection: NotebookSectionModel?
    @State private var renameText = ""
    @State private var exportURL: URL?
    @State private var showingPDFImporter = false
    @State private var showingSourcePDF = false
    @State private var pendingDeletePage: NotePageModel?

    private var notebook: NotebookModel? { notebooks.notebook(id: notebookID) }
    private var allPages: [NotePageModel] {
        notebooks.pages(notebookID: notebookID)
    }
    private var visiblePages: [NotePageModel] {
        guard let notebook else { return allPages }
        let sectionID = selectedSectionID ?? notebook.sections.first?.id
        let known = Set(notebook.sections.map(\.id))
        return allPages.filter { page in
            let effective = page.sectionId.flatMap {
                known.contains($0) ? $0 : nil
            } ?? notebook.sections.first?.id
            return effective == sectionID
        }
    }

    var body: some View {
        detailPresentations(detailContent)
    }

    private var detailContent: some View {
        ScrollView { detailList }
            .background(K.paper.color.ignoresSafeArea())
            .navigationTitle(notebook?.title ?? "Notebook")
            .toolbarBackground(K.paper.color, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { detailToolbar }
    }

    private var detailList: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let notebook {
                header(notebook)
                sectionTabs(notebook)
                pageGrid(notebook)
            } else {
                EmptyStateView(
                    title: "Notebook unavailable",
                    message: "This notebook couldn't be loaded. Your other notebooks are fine.")
            }
            if let error = notebooks.errorMessage {
                ErrorBanner(message: error)
            }
            if let notice = notebooks.noticeMessage {
                ErrorBanner(message: notice)
            }
        }
        .padding(16)
    }

    @ToolbarContentBuilder
    private var detailToolbar: some ToolbarContent {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button("Add page", systemImage: "plus") {
                        Task {
                            _ = await notebooks.addPage(
                                notebookID: notebookID,
                                sectionID: selectedSectionID
                                    ?? notebook?.sections.first?.id)
                        }
                    }
                    Button("Import PDF pages…",
                           systemImage: "doc.badge.plus") {
                        showingPDFImporter = true
                    }
                    Button("Study text…", systemImage: "text.book.closed") {
                        showingStudyText = true
                    }
                    Button("Export bundle…",
                           systemImage: "square.and.arrow.up") {
                        Task { await exportBundle() }
                    }
                    if NotebookPDFImporter.sourceURL(
                        notebookId: notebookID,
                        files: notebooks.files) != nil {
                        Button("View source PDF", systemImage: "doc.richtext") {
                            showingSourcePDF = true
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Notebook options")
            }
    }

    private func detailPresentations<Content: View>(
        _ content: Content
    ) -> some View {
        content
        .sheet(isPresented: $showingStudyText) {
            StudyTextView(notebookID: notebookID)
        }
        .sheet(isPresented: $showingSourcePDF) {
            if let url = NotebookPDFImporter.sourceURL(
                notebookId: notebookID, files: notebooks.files) {
                SourcePDFView(url: url,
                              title: notebook?.title ?? "Source PDF")
            }
        }
        .sheet(item: $exportURL) { url in
            ShareSheet(items: [url])
        }
        .fileImporter(isPresented: $showingPDFImporter,
                      allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            guard let data = try? Data(contentsOf: url) else {
                notebooks.errorMessage = "That PDF couldn't be read."
                return
            }
            Task {
                _ = await notebooks.importPDF(
                    data: data,
                    title: url.deletingPathExtension().lastPathComponent,
                    intoNotebookID: notebookID)
            }
        }
        .alert("New section", isPresented: $showingAddSection) {
            TextField("Section name", text: $newSectionName)
            Button("Add") {
                let name = newSectionName.trimmingCharacters(
                    in: .whitespaces)
                newSectionName = ""
                guard !name.isEmpty else { return }
                Task {
                    await notebooks.addSection(
                        notebookID: notebookID, name: name)
                }
            }
            Button("Cancel", role: .cancel) { newSectionName = "" }
        }
        .alert("Rename section", isPresented: Binding(
            get: { renamingSection != nil },
            set: { if !$0 { renamingSection = nil } })) {
            TextField("Section name", text: $renameText)
            Button("Save") {
                if let section = renamingSection {
                    Task {
                        await notebooks.renameSection(
                            notebookID: notebookID, sectionID: section.id,
                            name: renameText)
                    }
                }
                renamingSection = nil
            }
            Button("Cancel", role: .cancel) { renamingSection = nil }
        }
        .confirmationDialog(
            "Delete this page?", isPresented: Binding(
                get: { pendingDeletePage != nil },
                set: { if !$0 { pendingDeletePage = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete page", role: .destructive) {
                if let page = pendingDeletePage {
                    Task {
                        await notebooks.deletePage(
                            notebookID: notebookID, pageID: page.id)
                    }
                }
                pendingDeletePage = nil
            }
            Button("Cancel", role: .cancel) { pendingDeletePage = nil }
        }
        .task {
            _ = await notebooks.openNotebook(id: notebookID)
            if selectedSectionID == nil {
                selectedSectionID = notebook?.sections.first?.id
            }
        }
    }

    private func header(_ notebook: NotebookModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(notebook.emoji) \(notebook.subject)")
                .font(.subheadline)
                .foregroundStyle(K.mutedInk.color)
            MonoCount(text: "\(allPages.count) pages · "
                + "\(notebook.sections.count) sections · "
                + "sortIndex order")
            if notebook.isTextbook, !notebook.moduleIds.isEmpty {
                Text("Textbook · \(notebook.moduleIds.count) linked modules")
                    .font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
            }
        }
    }

    private func sectionTabs(_ notebook: NotebookModel) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(notebook.sections) { section in
                    let selected = (selectedSectionID
                        ?? notebook.sections.first?.id) == section.id
                    Button {
                        selectedSectionID = section.id
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(UIColor(hex: section.color)))
                                .frame(width: 10, height: 10)
                            Text(section.name)
                                .font(.subheadline.weight(
                                    selected ? .bold : .regular))
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(selected
                            ? Color(UIColor(hex: section.color))
                                .opacity(0.18)
                            : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(
                            selected ? K.coralInk.color
                                : K.hairlineStrong.color,
                            lineWidth: selected ? 2 : 1))
                        .foregroundStyle(K.ink.color)
                    }
                    .accessibilityLabel(
                        "Section \(section.name)\(selected ? ", selected" : "")")
                    .contextMenu {
                        Button("Rename section", systemImage: "pencil") {
                            renameText = section.name
                            renamingSection = section
                        }
                        Button("Move section left",
                               systemImage: "arrow.left") {
                            Task {
                                await notebooks.moveSection(
                                    notebookID: notebookID,
                                    sectionID: section.id, offset: -1)
                            }
                        }
                        Button("Move section right",
                               systemImage: "arrow.right") {
                            Task {
                                await notebooks.moveSection(
                                    notebookID: notebookID,
                                    sectionID: section.id, offset: 1)
                            }
                        }
                        if notebook.sections.count > 1 {
                            Button("Delete section (pages kept)",
                                   systemImage: "trash",
                                   role: .destructive) {
                                Task {
                                    await notebooks.deleteSection(
                                        notebookID: notebookID,
                                        sectionID: section.id)
                                    selectedSectionID =
                                        notebook.sections.first?.id
                                }
                            }
                        }
                    }
                }
                Button {
                    showingAddSection = true
                } label: {
                    Label("Section", systemImage: "plus")
                        .frame(minHeight: 44)
                }
                .accessibilityLabel("Add section")
            }
        }
    }

    private func pageGrid(_ notebook: NotebookModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if visiblePages.isEmpty {
                EmptyStateView(
                    title: "No pages in this section",
                    message: "Add a page to write by hand, or import a PDF to annotate.")
            }
            LazyVGrid(columns: [GridItem(.flexible()),
                                GridItem(.flexible())], spacing: 16) {
                ForEach(visiblePages) { page in
                    pageCell(page: page, notebook: notebook)
                }
            }
            PrimaryButton(title: "Add page") {
                Task {
                    _ = await notebooks.addPage(
                        notebookID: notebookID,
                        afterPageID: visiblePages.last?.id,
                        sectionID: selectedSectionID
                            ?? notebook.sections.first?.id)
                }
            }
        }
    }


    private func pageCell(page: NotePageModel,
                          notebook: NotebookModel) -> some View {
        let globalIndex = allPages.firstIndex { $0.id == page.id } ?? 0
        return
                    NavigationLink {
                        PageEditorView(notebookID: notebookID,
                                       pageID: page.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            NotebookPageThumbnail(
                                page: page, files: notebooks.files)
                            HStack(spacing: 6) {
                                MonoCount(text: "Page \(globalIndex + 1)")
                                Text(page.template.label)
                                    .font(.caption)
                                    .foregroundStyle(K.mutedInk.color)
                                if notebook.bookmarkedPageIds
                                    .contains(page.id) {
                                    Image(systemName: "bookmark.fill")
                                        .font(.caption)
                                        .foregroundStyle(K.coralInk.color)
                                }
                                Spacer()
                                Text("\(page.elements.count) elements")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(K.mutedInk.color)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "Page \(globalIndex + 1), \(page.template.label), "
                        + "\(page.elements.count) elements")
                    .contextMenu { pageMenu(page: page, notebook: notebook) }
                    .accessibilityAction(named: "Move page earlier") {
                        Task {
                            await notebooks.movePage(
                                notebookID: notebookID,
                                pageID: page.id, offset: -1)
                        }
                    }
                    .accessibilityAction(named: "Move page later") {
                        Task {
                            await notebooks.movePage(
                                notebookID: notebookID,
                                pageID: page.id, offset: 1)
                        }
                    }
                    .accessibilityAction(named: "Duplicate page") {
                        Task {
                            _ = await notebooks.duplicatePage(
                                notebookID: notebookID, pageID: page.id)
                        }
                    }
    }

    @ViewBuilder
    private func pageMenu(page: NotePageModel,
                          notebook: NotebookModel) -> some View {
        Button("Move earlier", systemImage: "arrow.up") {
            Task {
                await notebooks.movePage(notebookID: notebookID,
                                         pageID: page.id, offset: -1)
            }
        }
        Button("Move later", systemImage: "arrow.down") {
            Task {
                await notebooks.movePage(notebookID: notebookID,
                                         pageID: page.id, offset: 1)
            }
        }
        Button("Duplicate page", systemImage: "doc.on.doc") {
            Task {
                _ = await notebooks.duplicatePage(
                    notebookID: notebookID, pageID: page.id)
            }
        }
        Button(notebook.bookmarkedPageIds.contains(page.id)
               ? "Remove bookmark" : "Bookmark page",
               systemImage: "bookmark") {
            Task {
                await notebooks.toggleBookmark(
                    notebookID: notebookID, pageID: page.id)
            }
        }
        Menu("Move to section") {
            ForEach(notebook.sections) { section in
                Button(section.name) {
                    Task {
                        await notebooks.movePageToSection(
                            notebookID: notebookID, pageID: page.id,
                            sectionID: section.id)
                    }
                }
            }
        }
        Button("Delete page", systemImage: "trash", role: .destructive) {
            pendingDeletePage = page
        }
    }

    private func exportBundle() async {
        guard let data = await notebooks.exportBundleData(
            notebookID: notebookID) else {
            notebooks.errorMessage = "This notebook couldn't be exported."
            return
        }
        let name = (notebook?.title ?? "notebook")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name.isEmpty ? "notebook" : name).knowly-notebook.json")
        do {
            try data.write(to: url, options: [.atomic])
            exportURL = url
        } catch {
            notebooks.errorMessage = "This notebook couldn't be exported."
        }
    }
}

extension URL: Identifiable {
    public var id: String { absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context)
        -> UIActivityViewController {
        UIActivityViewController(activityItems: items,
                                 applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController,
                                context: Context) {}
}

// MARK: - Search inside notebooks

struct NotebookPageSearchView: View {
    @EnvironmentObject private var notebooks: NotebookStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [NoteSearchHit] = []
    @State private var searched = false

    var body: some View {
        NavigationStack {
            List {
                if searched, hits.isEmpty {
                    Text("No pages contain “\(query)”. Search covers typed text, sticky notes, tape labels, transcripts and imported PDF text.")
                        .foregroundStyle(K.mutedInk.color)
                }
                ForEach(hits) { hit in
                    NavigationLink {
                        PageEditorView(notebookID: hit.notebookID,
                                       pageID: hit.pageID)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(hit.notebookTitle) · Page \(hit.pageNumber)")
                                .font(.headline)
                                .foregroundStyle(K.ink.color)
                            Text(hit.snippet)
                                .font(.subheadline)
                                .foregroundStyle(K.mutedInk.color)
                                .lineLimit(3)
                        }
                        .frame(minHeight: 52)
                    }
                }
            }
            .navigationTitle("Search inside notebooks")
            .searchable(text: $query, prompt: "Search page text")
            .onSubmit(of: .search) { runSearch() }
            .onChange(of: query) { _ in runSearch() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func runSearch() {
        let current = query
        Task {
            let results = await notebooks.search(query: current)
            guard current == query else { return }
            hits = results
            searched = !current.trimmingCharacters(
                in: .whitespaces).isEmpty
        }
    }
}

// MARK: - Study text extraction

struct StudyTextView: View {
    @EnvironmentObject private var notebooks: NotebookStore
    @Environment(\.dismiss) private var dismiss
    let notebookID: String
    @State private var text = ""
    @State private var promptKind = 0

    private var title: String {
        notebooks.notebook(id: notebookID)?.title ?? "Notebook"
    }
    private var prompt: String {
        switch promptKind {
        case 1: return NotebookSearch.flashcardPrompt(title: title, text: text)
        case 2: return NotebookSearch.quizPrompt(title: title, text: text)
        default: return NotebookSearch.summaryPrompt(title: title, text: text)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Study text is extracted in page order from typed text, sticky notes, tape labels, transcripts and imported PDF text. Handwriting is not transcribed.")
                        .font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                    if text.isEmpty {
                        EmptyStateView(
                            title: "No study text yet",
                            message: "Add typed text, sticky notes or a transcript, then come back.")
                    } else {
                        PaperSurface {
                            Text(text)
                                .font(.body)
                                .frame(maxWidth: .infinity,
                                       alignment: .leading)
                                .padding(14)
                                .textSelection(.enabled)
                        }
                        .overlay(RoundedRectangle(cornerRadius: 6)
                            .stroke(K.hairline.color))
                        Picker("Prompt", selection: $promptKind) {
                            Text("Summary").tag(0)
                            Text("Flashcards").tag(1)
                            Text("Quiz").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .frame(minHeight: 44)
                        ShareLink(item: prompt) {
                            Label("Share study prompt",
                                  systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        Button("Copy study prompt") {
                            UIPasteboard.general.string = prompt
                        }
                        .frame(minHeight: 44)
                    }
                }
                .padding(16)
            }
            .background(K.paper.color.ignoresSafeArea())
            .navigationTitle("Study text")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { text = await notebooks.studyText(notebookID: notebookID) }
        }
    }
}

// MARK: - Source PDF viewer (PDFKit)

/// Retained source PDF viewing/navigation. Annotations live on the
/// notebook pages as overlay elements; this viewer never modifies the
/// PDF. Only the visible page is rendered by PDFKit.
struct SourcePDFView: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let title: String

    var body: some View {
        NavigationStack {
            PDFKitView(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
