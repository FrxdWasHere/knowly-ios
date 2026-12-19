import SwiftUI

/// Phase 4 standalone modules (UI draft 2.10) and cheat sheets (2.11).
/// Cheat-sheet preview is themed light paper in both modes (Fred rule).

struct ModuleListView: View {
    var body: some View {
        LearningScreen("Modules") {
            ModuleListContent()
        }
    }
}

/// Embeddable module list (Library Modules segment + More > Modules).
struct ModuleListContent: View {
    @EnvironmentObject private var store: CourseStore
    @State private var search = ""
    @State private var showingNew = false
    @State private var showingImport = false

    private var filtered: [ModuleModel] {
        store.modules.filter { !$0.archived }.filter {
            search.isEmpty
                || $0.title.localizedCaseInsensitiveContains(search)
                || $0.subject.localizedCaseInsensitiveContains(search)
                || $0.tags.contains {
                    $0.localizedCaseInsensitiveContains(search)
                }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let error = store.errorMessage {
                ErrorBanner(message: error, actionTitle: "Retry")
            }
            TextField("Search modules", text: $search)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: DesignTokens.minimumTouchTarget)
                .accessibilityLabel("Search modules")
            HStack(spacing: 12) {
                PrimaryButton(title: "New module") { showingNew = true }
                SecondaryButton(title: "Import JSON") { showingImport = true }
            }
            if store.isLoading && store.modules.isEmpty {
                SkeletonBlock(); SkeletonBlock(height: 14)
            } else if filtered.isEmpty {
                EmptyStateView(
                    title: store.modules.isEmpty ? "No modules yet" : "No matches",
                    message: store.modules.isEmpty
                        ? "Create one, or import module JSON from Prompt Forge."
                        : "No matches for \"\(search)\".")
            } else {
                ForEach(filtered) { module in
                    moduleRow(module)
                }
                MonoCount(text: "Showing \(filtered.count) of "
                          + "\(store.modules.count) modules", size: .caption)
            }
        }
        .task { await store.loadIfNeeded() }
        .sheet(isPresented: $showingNew) {
            ModuleEditorSheet(moduleID: nil)
        }
        .sheet(isPresented: $showingImport) {
            CourseImportSheet(kind: .module)
        }
    }

    private func moduleRow(_ module: ModuleModel) -> some View {
        let progress = store.progress(moduleID: module.id)
        let status = progress?["status"]?.stringValue ?? "not-started"
        let fraction = progress?["readFraction"]?.numberValue ?? 0
        return NavigationLink {
            ModuleReaderView(moduleID: module.id)
        } label: {
            StickerCard(
                title: "\(module.emoji) \(module.title)",
                detail: "\(module.blocks.count) BLOCKS · "
                    + "\(module.questions.count) QUESTIONS · "
                    + (status == "completed" ? "COMPLETED"
                       : status == "in-progress"
                           ? "\(Int(fraction * 100))% READ" : "NOT STARTED")
                    + (module.favorite ? " · FAVORITE" : ""),
                grape: module.favorite)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(module.title), module, \(status)")
        .contextMenu {
            Button(module.favorite ? "Remove favorite" : "Favorite",
                   systemImage: module.favorite ? "star.slash" : "star") {
                Task { await store.toggleFavoriteModule(id: module.id) }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                Task { await store.duplicateModule(id: module.id) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await store.deleteModule(id: module.id) }
            }
        }
    }
}

struct ModuleReaderView: View {
    @EnvironmentObject private var store: CourseStore
    let moduleID: String
    @State private var showingEdit = false
    @State private var notes = ""
    @State private var notesLoaded = false
    @State private var openedAt = Date()
    @State private var highlightBlockID: String?
    @State private var highlightQuote = ""

    var body: some View {
        Group {
            if let module = store.module(id: moduleID) {
                reader(module)
            } else {
                LearningScreen("Module") {
                    EmptyStateView(title: "Module not found",
                                   message: "It may have been deleted.")
                }
            }
        }
        .task {
            await store.loadIfNeeded()
            await store.openModule(moduleID)
            openedAt = Date()
            if !notesLoaded {
                notes = store.progress(moduleID: moduleID)?["notes"]?
                    .stringValue ?? ""
                notesLoaded = true
            }
        }
        .sheet(isPresented: $showingEdit) {
            ModuleEditorSheet(moduleID: moduleID)
        }
        .onDisappear {
            if Date().timeIntervalSince(openedAt) * 1000
                >= CourseProgressLogic.shortContentDwellMs {
                Task {
                    await store.recordModuleReadFraction(
                        moduleID: moduleID, fraction: 0.5)
                }
            }
        }
    }

    private func reader(_ module: ModuleModel) -> some View {
        let progress = store.progress(moduleID: module.id)
        let status = progress?["status"]?.stringValue ?? "not-started"
        let fraction = progress?["readFraction"]?.numberValue ?? 0
        return LearningScreen(module.title) {
            MonoCount(text: "\(module.subject.uppercased()) · "
                      + "\(Int(module.estimatedMinutes)) MIN · DIFFICULTY "
                      + "\(module.difficulty)/3 · \(Int(fraction * 100))% READ")
            ProgressRule(fraction: fraction)
            if let notes = module.notes, !notes.isEmpty {
                MarkdownView(markdown: notes)
            }
            if !module.objectives.isEmpty {
                SectionHead(title: "Goals")
                ForEach(module.objectives, id: \.self) { objective in
                    Label(objective, systemImage: "target")
                        .foregroundStyle(K.ink.color)
                }
            }
            if module.blocks.isEmpty {
                EmptyStateView(
                    title: "This module is empty",
                    message: "Add a text block or a content block in Edit mode.")
            }
            ForEach(module.blocks) { block in
                VStack(alignment: .leading, spacing: 6) {
                    ContentBlockView(
                        block: block,
                        questions: module.questions,
                        highlights: store.highlights(
                            documentType: "module", documentID: module.id,
                            locationID: block.id),
                        onCheckpoint: { question, correct in
                            Task {
                                await store.recordModuleQuestion(
                                    moduleID: module.id, question: question,
                                    correct: correct)
                            }
                        })
                    HStack(spacing: 16) {
                        Button {
                            highlightBlockID = block.id
                            highlightQuote = ""
                        } label: {
                            Label("Highlight", systemImage: "highlighter")
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                        Spacer()
                        MonoCount(text: block.typeRaw, size: .caption)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(K.mutedInk.color)
                    .sheet(isPresented: Binding(
                        get: { highlightBlockID == block.id },
                        set: { if !$0 { highlightBlockID = nil } })) {
                        HighlightSheet(
                            blockText: BlockPlainText.text(for: block),
                            quote: $highlightQuote,
                            existing: store.highlights(
                                documentType: "module", documentID: module.id,
                                locationID: block.id),
                            onAdd: { quote in
                                Task {
                                    _ = await store.addHighlight(
                                        documentType: "module",
                                        documentID: module.id,
                                        locationID: block.id,
                                        blockPlainText:
                                            BlockPlainText.text(for: block),
                                        selected: quote)
                                }
                            },
                            onRemove: { id in
                                Task { await store.removeHighlight(id: id) }
                            })
                    }
                }
            }
            let placedIDs = Set(module.blocks.compactMap(\.questionId))
            let unplaced = module.questions.filter {
                !placedIDs.contains($0.id)
            }
            if !unplaced.isEmpty {
                SectionHead(title: "Check yourself")
                ForEach(unplaced) { question in
                    CheckpointQuestionView(question: question) { correct in
                        Task {
                            await store.recordModuleQuestion(
                                moduleID: module.id, question: question,
                                correct: correct)
                        }
                    }
                }
            }
            SectionHead(title: "Your notes")
            TextEditor(text: $notes)
                .frame(minHeight: 90)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.hairline.color))
                .accessibilityLabel("Module notes")
            SecondaryButton(title: "Save notes") {
                Task {
                    await store.setModuleNotes(moduleID: module.id,
                                               notes: notes)
                }
            }
            HStack(spacing: 12) {
                PrimaryButton(title: status == "completed"
                              ? "Completed ✓" : "Mark complete") {
                    Task {
                        await store.setModuleCompleted(
                            moduleID: module.id,
                            completed: status != "completed")
                    }
                }
                SecondaryButton(title: "Edit module") { showingEdit = true }
            }
        }
    }
}

struct ModuleEditorSheet: View {
    @EnvironmentObject private var store: CourseStore
    @Environment(\.dismiss) private var dismiss
    let moduleID: String?

    @State private var title = ""
    @State private var subject = ""
    @State private var difficulty = 2
    @State private var tags = ""
    @State private var objectives = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Module") {
                    TextField("Title", text: $title)
                    TextField("Subject", text: $subject)
                    Stepper("Difficulty: \(difficulty) of 3",
                            value: $difficulty, in: 1...3)
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                    TextField("Tags, comma separated", text: $tags)
                }
                Section("Goals, one per line") {
                    TextEditor(text: $objectives).frame(minHeight: 70)
                }
                if let moduleID, let module = store.module(id: moduleID) {
                    Section("Blocks") {
                        BlockListEditor(blocks: module.blocks) { blocks in
                            var updated = module
                            updated.set("blocks",
                                        .array(blocks.map(\.payload)))
                            Task { await store.saveModule(updated) }
                        }
                    }
                }
            }
            .navigationTitle(moduleID == nil ? "New module" : "Edit module")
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
            .task {
                guard !loaded else { return }
                loaded = true
                if let moduleID, let module = store.module(id: moduleID) {
                    title = module.title
                    subject = module.subject
                    difficulty = module.difficulty
                    tags = module.tags.joined(separator: ", ")
                    objectives = module.objectives.joined(separator: "\n")
                }
            }
        }
    }

    private func save() {
        Task {
            if let moduleID, var module = store.module(id: moduleID) {
                module.set("title", .string(title))
                module.set("subject", .string(subject))
                module.set("difficulty", .number(Double(difficulty)))
                module.set("tags", .strings(tags.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }))
                module.set("objectives", .strings(objectives
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }))
                await store.saveModule(module)
            } else {
                let module = await store.createModule(title: title,
                                                      subject: subject)
                var updated = module
                updated.set("difficulty", .number(Double(difficulty)))
                await store.saveModule(updated)
            }
            dismiss()
        }
    }
}

// MARK: - Cheat sheets

struct CheatSheetsView: View {
    @EnvironmentObject private var store: CourseStore
    @State private var search = ""
    @State private var showingNew = false

    private var filtered: [CheatSheetModel] {
        store.cheatSheets.filter {
            search.isEmpty
                || $0.title.localizedCaseInsensitiveContains(search)
                || $0.subject.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        LearningScreen("Cheat sheets") {
            if let error = store.errorMessage {
                ErrorBanner(message: error, actionTitle: "Retry")
            }
            PrimaryButton(title: "New cheat sheet") { showingNew = true }
            if store.isLoading && store.cheatSheets.isEmpty {
                SkeletonBlock(); SkeletonBlock(height: 14)
            } else if filtered.isEmpty {
                EmptyStateView(
                    title: store.cheatSheets.isEmpty
                        ? "No cheat sheets yet" : "No matches",
                    message: store.cheatSheets.isEmpty
                        ? "Make one from your own notes — dense, one page."
                        : "No matches for \"\(search)\".")
            } else {
                LazyVGrid(columns: [GridItem(.flexible()),
                                    GridItem(.flexible())], spacing: 16) {
                    ForEach(filtered) { sheet in
                        NavigationLink {
                            CheatSheetDetailView(sheetID: sheet.id)
                        } label: {
                            cheatCard(sheet)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Duplicate",
                                   systemImage: "plus.square.on.square") {
                                Task {
                                    await store.duplicateCheatSheet(
                                        id: sheet.id)
                                }
                            }
                            Button("Delete", systemImage: "trash",
                                   role: .destructive) {
                                Task {
                                    await store.deleteCheatSheet(id: sheet.id)
                                }
                            }
                        }
                    }
                }
                MonoCount(text: "\(filtered.count) cheat sheets",
                          size: .caption)
            }
        }
        .searchable(text: $search, prompt: "Search cheat sheets")
        .task { await store.loadIfNeeded() }
        .sheet(isPresented: $showingNew) {
            CheatSheetEditorSheet(sheetID: nil)
        }
    }

    private func cheatCard(_ sheet: CheatSheetModel) -> some View {
        PaperSurface {
            VStack(alignment: .leading, spacing: 6) {
                Rectangle()
                    .fill(Color(UIColor(hex: sheet.color)))
                    .frame(width: 48, height: 4)
                Text(sheet.title).font(.headline)
                    .foregroundStyle(K.paperInk.color)
                if !sheet.subject.isEmpty {
                    Text(sheet.subject).font(.caption)
                        .foregroundStyle(K.paperMuted.color)
                }
                Spacer()
                Text("\(sheet.sections.count) sections · "
                     + "\(sheet.filledPointCount) points")
                    .font(.caption.monospaced())
                    .foregroundStyle(K.paperMuted.color)
                if sheet.exceedsPageBudget {
                    Text("Won't fit one page")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(K.paperCoral.color)
                }
            }
            .padding(12)
            .frame(height: 200, alignment: .topLeading)
        }
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.hairline.color))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cheat sheet: \(sheet.title), "
            + "\(sheet.sections.count) sections, "
            + "\(sheet.filledPointCount) points")
    }
}

struct CheatSheetDetailView: View {
    @EnvironmentObject private var store: CourseStore
    let sheetID: String
    @State private var showingEdit = false
    @State private var themeIndex = 0

    /// Paper themes: light paper always; accent varies (web document
    /// themes, print studio itself is Phase 6).
    private static let themes: [(name: String, accent: Color)] = [
        ("Coral", K.paperCoral.color),
        ("Grape", K.paperGrape.color),
        ("Ink", K.paperInk.color),
    ]

    var body: some View {
        Group {
            if let sheet = store.cheatSheet(id: sheetID) {
                detail(sheet)
            } else {
                LearningScreen("Cheat sheet") {
                    EmptyStateView(title: "Cheat sheet not found",
                                   message: "It may have been deleted.")
                }
            }
        }
        .task { await store.loadIfNeeded() }
        .sheet(isPresented: $showingEdit) {
            CheatSheetEditorSheet(sheetID: sheetID)
        }
    }

    private func detail(_ sheet: CheatSheetModel) -> some View {
        let theme = Self.themes[themeIndex]
        return LearningScreen(sheet.title) {
            Picker("Paper theme", selection: $themeIndex) {
                ForEach(Self.themes.indices, id: \.self) { index in
                    Text(Self.themes[index].name).tag(index)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: DesignTokens.minimumTouchTarget)
            .accessibilityLabel("Paper theme")
            if sheet.exceedsPageBudget {
                ErrorBanner(message: "This sheet won't fit one page "
                    + "(\(sheet.sections.count) sections, "
                    + "\(sheet.pointCount) points). Trim it, or print "
                    + "it across pages in Phase 6 print studio.")
            }
            PaperSurface {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sheet.title)
                            .font(DesignTokens.Typography.display(26))
                            .foregroundStyle(K.paperInk.color)
                            .accessibilityAddTraits(.isHeader)
                        if !sheet.subject.isEmpty {
                            Text(sheet.subject.uppercased())
                                .font(DesignTokens.Typography.mono(12))
                                .foregroundStyle(K.paperMuted.color)
                        }
                        Rectangle().fill(theme.accent)
                            .frame(width: 64, height: 3)
                    }
                    ForEach(sheet.sections) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            if !section.title.isEmpty {
                                Text(section.title)
                                    .font(DesignTokens.Typography.headline(16))
                                    .foregroundStyle(theme.accent)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            ForEach(Array(section.points.enumerated()), id: \.offset) { _, point in
                                if !point.text.trimmingCharacters(
                                    in: .whitespaces).isEmpty {
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("•")
                                            .foregroundStyle(theme.accent)
                                            .accessibilityHidden(true)
                                        MarkdownView(markdown: point.text,
                                                     paper: true)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(K.hairline.color))
            .accessibilityIdentifier("cheatsheet.paper")
            HStack(spacing: 12) {
                PrimaryButton(title: "Edit cheat sheet") {
                    showingEdit = true
                }
                SecondaryButton(title: "Duplicate") {
                    Task { await store.duplicateCheatSheet(id: sheet.id) }
                }
            }
            Text("Print / share PDF arrives with the Phase 6 print studio. "
                 + "The preview above is the light-paper sheet in both modes.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }
}

struct CheatSheetEditorSheet: View {
    @EnvironmentObject private var store: CourseStore
    @Environment(\.dismiss) private var dismiss
    let sheetID: String?

    @State private var title = ""
    @State private var subject = ""
    @State private var color = CheatSheetModel.colors[0]
    @State private var sections: [CheatSheetModel.Section] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Cheat sheet") {
                    TextField("Title", text: $title)
                    TextField("Subject", text: $subject)
                    HStack(spacing: 10) {
                        ForEach(CheatSheetModel.colors, id: \.self) { option in
                            Button {
                                color = option
                            } label: {
                                Circle()
                                    .fill(Color(UIColor(hex: option)))
                                    .frame(width: 32, height: 32)
                                    .overlay(Circle().stroke(
                                        K.ink.color,
                                        lineWidth: color == option ? 3 : 0))
                            }
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityLabel("Colour \(option)")
                            .accessibilityValue(color == option
                                                ? "Selected" : "")
                        }
                    }
                }
                ForEach(Array(sections.enumerated()), id: \.element.id) {
                    sectionIndex, section in
                    Section("Section \(sectionIndex + 1)") {
                        TextField("Section title", text: Binding(
                            get: { sections[sectionIndex].title },
                            set: { sections[sectionIndex].title = $0 }))
                        ForEach(Array(section.points.enumerated()),
                                id: \.element.id) { pointIndex, _ in
                            HStack {
                                TextField("Point (**bold** works)",
                                          text: Binding(
                                    get: {
                                        sections[sectionIndex]
                                            .points[pointIndex].text
                                    },
                                    set: {
                                        sections[sectionIndex]
                                            .points[pointIndex].text = $0
                                    }))
                                Button(role: .destructive) {
                                    sections[sectionIndex].points
                                        .remove(at: pointIndex)
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Delete point")
                            }
                        }
                        if section.points.count
                            < CheatSheetModel.maxPointsPerSection {
                            Button("Add point") {
                                sections[sectionIndex].points.append(
                                    (UUID().uuidString, ""))
                            }
                            .frame(minHeight: DesignTokens.minimumTouchTarget)
                        }
                        Button("Delete section", role: .destructive) {
                            sections.remove(at: sectionIndex)
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                    }
                }
                if sections.count < CheatSheetModel.maxSections {
                    Section {
                        Button("Add section") {
                            sections.append(.init(
                                id: UUID().uuidString, title: "",
                                points: [(UUID().uuidString, "")]))
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                    }
                }
            }
            .navigationTitle(sheetID == nil
                             ? "New cheat sheet" : "Edit cheat sheet")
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
            .task {
                guard !loaded else { return }
                loaded = true
                if let sheetID, let sheet = store.cheatSheet(id: sheetID) {
                    title = sheet.title
                    subject = sheet.subject
                    color = sheet.color
                    sections = sheet.sections
                } else {
                    let blank = CheatSheetModel.new(title: "", subject: "",
                                                    now: CourseStore.nowMs)
                    sections = blank.sections
                }
            }
        }
    }

    private func save() {
        Task {
            if let sheetID, var sheet = store.cheatSheet(id: sheetID) {
                sheet.set("title", .string(title))
                sheet.set("subject", .string(subject))
                sheet.set("color", .string(color))
                sheet.setSections(sections)
                await store.saveCheatSheet(sheet)
            } else {
                let created = await store.createCheatSheet(
                    title: title, subject: subject)
                var sheet = created
                sheet.set("color", .string(color))
                sheet.setSections(sections)
                await store.saveCheatSheet(sheet)
            }
            dismiss()
        }
    }
}
