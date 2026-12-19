import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Prompt Forge (UI draft 2.13): describe -> copy prompt -> paste
/// JSON -> strict validation -> import. The app contains no AI
/// service; the prompt goes to the learner's own LLM. Bulk import
/// (up to 100 files) shares the same validators.
struct PromptForgeView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var courses: CourseStore
    @EnvironmentObject private var notebooks: NotebookStore
    @EnvironmentObject private var productivity: ProductivityStore

    enum Kind: String, CaseIterable, Identifiable {
        case deck, course, module
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    @State private var kind: Kind = .deck
    @State private var topic = ""
    @State private var subject = ""
    @State private var level = ""
    @State private var language = ""
    @State private var material = ""
    @State private var extra = ""
    @State private var count = 20
    @State private var countAuto = false
    @State private var selectedTypes = Set(QuestionType.allCases)
    @State private var typesAuto = false
    @State private var moduleCount = 3
    @State private var lessonsPerModule = 3
    @State private var questionsPerLesson = 5
    @State private var includeAssessments = true
    @State private var difficulty = 2
    @State private var minutes = 15

    @State private var json = ""
    @State private var validation: SchemaValidation.Result?
    @State private var importStatus: String?
    @State private var copied = false
    @State private var showingFilePicker = false
    @State private var showingBulk = false
    @State private var templateName = ""

    private var prompt: String {
        switch kind {
        case .deck:
            return PromptBuilders.buildDeckPrompt(.init(
                material: material, title: topic, subject: subject,
                count: count, countAuto: countAuto,
                types: QuestionType.allCases.filter {
                    selectedTypes.contains($0)
                },
                typesAuto: typesAuto,
                audience: level, extra: extra, language: language))
        case .course:
            return PromptBuilders.buildCoursePrompt(.init(
                material: material, title: topic, subject: subject,
                level: level, moduleCount: moduleCount,
                lessonsPerModule: lessonsPerModule,
                questionsPerLesson: questionsPerLesson,
                includeAssessments: includeAssessments,
                audience: level, extra: extra, language: language))
        case .module:
            return PromptBuilders.buildModulePrompt(.init(
                material: material, title: topic, subject: subject,
                difficulty: difficulty, minutes: minutes,
                extra: extra, language: language))
        }
    }

    var body: some View {
        LearningScreen("Prompt Forge") {
            Label("Knowly doesn't run an AI. Copy the prompt, paste "
                  + "it into your own LLM, then paste the JSON it "
                  + "returns.",
                  systemImage: "sparkles")
                .foregroundStyle(K.ink.color)
                .accessibilityElement(children: .combine)

            Picker("Kind", selection: $kind) {
                ForEach(Kind.allCases) { value in
                    Text(value.label).tag(value)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Prompt kind")

            SectionHead(title: "1 · Describe")
            TextField("Topic / title", text: $topic)
                .frame(minHeight: 44)
            TextField("Subject", text: $subject)
                .frame(minHeight: 44)
            TextField("Level (e.g. Grade 10)", text: $level)
                .frame(minHeight: 44)
            TextField("Language (optional)", text: $language)
                .frame(minHeight: 44)
            switch kind {
            case .deck:
                Toggle("Let the LLM choose the count",
                       isOn: $countAuto).frame(minHeight: 44)
                Stepper("Questions: \(count)", value: $count,
                        in: 1...500)
                    .frame(minHeight: 44).disabled(countAuto)
                Toggle("Let the LLM choose question types",
                       isOn: $typesAuto).frame(minHeight: 44)
                if !typesAuto {
                    ForEach(QuestionType.allCases, id: \.rawValue) {
                        type in
                        Toggle(type.label, isOn: Binding(
                            get: { selectedTypes.contains(type) },
                            set: { on in
                                if on {
                                    selectedTypes.insert(type)
                                } else {
                                    selectedTypes.remove(type)
                                }
                            }))
                            .frame(minHeight: 44)
                    }
                }
            case .course:
                Stepper("Modules: \(moduleCount)",
                        value: $moduleCount, in: 1...20)
                    .frame(minHeight: 44)
                Stepper("Lessons per module: \(lessonsPerModule)",
                        value: $lessonsPerModule, in: 1...20)
                    .frame(minHeight: 44)
                Stepper("Questions per lesson: \(questionsPerLesson)",
                        value: $questionsPerLesson, in: 0...50)
                    .frame(minHeight: 44)
                Toggle("Include quizzes and final exam",
                       isOn: $includeAssessments)
                    .frame(minHeight: 44)
            case .module:
                Stepper("Difficulty: \(difficulty)",
                        value: $difficulty, in: 1...3)
                    .frame(minHeight: 44)
                Stepper("Minutes: \(minutes)", value: $minutes,
                        in: 5...240, step: 5)
                    .frame(minHeight: 44)
            }
            Text("Source notes / material")
                .font(.subheadline).foregroundStyle(K.mutedInk.color)
            TextEditor(text: $material)
                .font(.callout)
                .frame(height: 120)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.hairline.color))
                .accessibilityLabel("Source material")
            TextField("Extra instructions (optional)", text: $extra)
                .frame(minHeight: 44)

            SectionHead(title: "2 · Copy prompt")
            ScrollView {
                Text(prompt)
                    .font(.footnote.monospaced())
                    .foregroundStyle(K.ink.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 180)
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(K.hairline.color))
            .accessibilityLabel("Prompt preview")
            PrimaryButton(title: copied ? "Copied" : "Copy prompt") {
                UIPasteboard.general.string = prompt
                copied = true
            }
            .accessibilityIdentifier("forge.copy")
            ShareLink(item: prompt) {
                Label("Share prompt", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            HStack(spacing: 8) {
                TextField("Template name", text: $templateName)
                    .frame(minHeight: 44)
                Button("Save template") {
                    let name = templateName.trimmingCharacters(
                        in: .whitespaces)
                    guard !name.isEmpty else { return }
                    Task {
                        await productivity.saveTemplate(
                            name: name, body: prompt)
                        templateName = ""
                        importStatus = "Template saved."
                    }
                }
                .frame(minHeight: 44)
            }
            if !productivity.templates.isEmpty {
                ForEach(productivity.templates.indices, id: \.self) {
                    index in
                    let template = productivity.templates[index]
                    HStack {
                        Text(template["name"]?.stringValue ?? "Template")
                            .foregroundStyle(K.ink.color)
                        Spacer()
                        Button("Copy") {
                            UIPasteboard.general.string =
                                template["body"]?.stringValue
                        }
                        .frame(minHeight: 44)
                        Button("Delete", role: .destructive) {
                            Task {
                                await productivity.deleteTemplate(
                                    id: template["id"]?.stringValue
                                        ?? "")
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .frame(minHeight: 44)
                }
            }

            SectionHead(title: "3 · Paste JSON")
            TextEditor(text: $json)
                .font(.callout.monospaced())
                .frame(height: 160)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.hairline.color))
                .accessibilityLabel("Paste JSON from your LLM")
                .onChange(of: json) { _ in
                    validation = nil
                    importStatus = nil
                }
            HStack(spacing: 12) {
                SecondaryButton(title: "Paste from clipboard") {
                    if let pasted = UIPasteboard.general.string,
                       !pasted.isEmpty {
                        json = pasted
                    } else {
                        importStatus = "The clipboard is empty. Copy "
                            + "the JSON from your LLM first."
                    }
                }
                SecondaryButton(title: "Choose file") {
                    showingFilePicker = true
                }
            }
            PrimaryButton(title: "Validate") { validate() }
                .accessibilityIdentifier("forge.validate")

            if let validation {
                if validation.ok {
                    Text(validSummary)
                        .font(.subheadline).foregroundStyle(K.ink.color)
                    PrimaryButton(title: "Import") { importJSON() }
                        .accessibilityIdentifier("forge.import")
                } else {
                    Text("Nothing has been imported.")
                        .font(.subheadline).foregroundStyle(K.ink.color)
                    ForEach(validation.errors, id: \.self) { error in
                        ErrorBanner(message: error)
                    }
                }
                ForEach(validation.warnings, id: \.self) { warning in
                    Text(warning).font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                }
            }
            if let importStatus {
                Text(importStatus).font(.subheadline)
                    .foregroundStyle(K.ink.color)
                    .accessibilityIdentifier("forge.status")
            }

            SectionHead(title: "Bulk import")
            Text("Import up to 100 JSON files at once — decks, "
                 + "question packs, courses, modules, cheat sheets "
                 + "and notebook bundles. Duplicates are skipped; "
                 + "one bad file never blocks the rest.")
                .font(.subheadline).foregroundStyle(K.mutedInk.color)
            SecondaryButton(title: "Import many files") {
                showingBulk = true
            }
            .accessibilityIdentifier("forge.bulk")
        }
        .fileImporter(isPresented: $showingFilePicker,
                      allowedContentTypes: [.json, .data]) { result in
            if let url = try? result.get() {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
                if let data = try? Data(contentsOf: url),
                   let text = String(data: data, encoding: .utf8) {
                    json = text
                } else {
                    importStatus = "We can't read that file."
                }
            }
        }
        .sheet(isPresented: $showingBulk) {
            BulkImportSheet()
                .environmentObject(environment)
                .environmentObject(learning)
                .environmentObject(courses)
                .environmentObject(notebooks)
                .environmentObject(productivity)
        }
        .task {
            await learning.loadIfNeeded()
            await courses.loadIfNeeded()
            await productivity.loadIfNeeded()
        }
    }

    private var validSummary: String {
        guard let data = try? JSONValue.parse(Data(json.utf8)) else {
            return "Valid \(kind.label.lowercased()) · no errors"
        }
        switch kind {
        case .deck:
            let deck = data["deck"] ?? data
            let title = deck["title"]?.stringValue ?? "Imported Deck"
            let count = deck["questions"]?.arrayValue?.count
                ?? data.arrayValue?.count ?? 0
            return "Deck “\(title)” · \(count) questions · no errors"
        case .course:
            let course = data["course"] ?? data
            return "Course “\(course["title"]?.stringValue ?? "")” · "
                + "\(course["modules"]?.arrayValue?.count ?? 0) "
                + "modules · no errors"
        case .module:
            let module = data["module"] ?? data
            return "Module “\(module["title"]?.stringValue ?? "")” · "
                + "no errors"
        }
    }

    private func validate() {
        importStatus = nil
        if json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var result = SchemaValidation.Result()
            result.errors = ["This isn't valid JSON. Check that you "
                             + "copied the whole reply."]
            validation = result
            return
        }
        switch kind {
        case .deck:
            validation = SchemaValidation.validateDeckJSON(json)
        case .course:
            validation = SchemaValidation.validateCourseJSON(json)
        case .module:
            validation = SchemaValidation.validateModuleJSON(json)
        }
    }

    private func importJSON() {
        Task { @MainActor in
            switch kind {
            case .deck:
                let outcome = await learning.importDeck(json: json)
                importStatus = outcome.ok
                    ? "Imported. Find it in Library."
                    : outcome.errors.joined(separator: "\n")
                if outcome.ok {
                    await productivity.flushAchievements(
                        decks: learning.decks)
                }
            case .course:
                let outcome = await courses.importCourse(json: json)
                importStatus = outcome.ok
                    ? "Imported. Find it in More > Courses."
                    : outcome.errors.joined(separator: "\n")
            case .module:
                let outcome = await courses.importModule(json: json)
                importStatus = outcome.ok
                    ? "Imported. Find it in More > Modules."
                    : outcome.errors.joined(separator: "\n")
            }
            if importStatus?.hasPrefix("Imported") == true {
                validation = nil
                json = ""
            }
        }
    }
}

// MARK: Bulk import sheet

struct BulkImportSheet: View {
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var courses: CourseStore
    @EnvironmentObject private var notebooks: NotebookStore
    @EnvironmentObject private var productivity: ProductivityStore
    @Environment(\.dismiss) private var dismiss

    @State private var entries: [BulkImport.Entry] = []
    @State private var showingPicker = false
    @State private var running = false
    @State private var cancelled = false
    @State private var summary: BulkImport.Summary?
    @State private var pickerError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Up to \(BulkImport.maxFiles) .json files, "
                         + "50 MB each, 200 MB total. Files are read "
                         + "one at a time.")
                        .font(.subheadline)
                        .foregroundStyle(K.mutedInk.color)
                    if let pickerError {
                        ErrorBanner(message: pickerError)
                    }
                    SecondaryButton(title: "Choose files") {
                        showingPicker = true
                    }
                    .disabled(running)
                    .accessibilityIdentifier("bulk.choose")

                    if running || summary != nil {
                        let processed = BulkImport.processedCount(entries)
                        ProgressView(
                            value: Double(processed),
                            total: Double(max(1, entries.count))) {
                            Text(running
                                 ? "Importing \(processed) of "
                                    + "\(entries.count)"
                                 : "Done")
                        }
                        .accessibilityLabel(
                            "Importing \(processed) of \(entries.count)")
                        if running {
                            Button("Cancel", role: .destructive) {
                                cancelled = true
                            }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("bulk.cancel")
                        }
                    }
                    if let summary {
                        Text(summaryLine(summary))
                            .font(.subheadline)
                            .foregroundStyle(K.ink.color)
                            .accessibilityIdentifier("bulk.summary")
                        Button("Copy error report") {
                            UIPasteboard.general.string = errorReport
                        }
                        .frame(minHeight: 44)
                    }

                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(entry.title).font(.headline)
                                    .foregroundStyle(K.ink.color)
                                Spacer()
                                MonoCount(
                                    text: entry.status.rawValue
                                        .uppercased(),
                                    size: .footnote)
                            }
                            Text("\(entry.fileName)"
                                 + (entry.kind.map {
                                     " · \($0.label)"
                                 } ?? "")
                                 + (entry.detail.isEmpty ? ""
                                    : " · \(entry.detail)"))
                                .font(.footnote)
                                .foregroundStyle(K.mutedInk.color)
                            ForEach(entry.errors, id: \.self) { error in
                                Text(error).font(.footnote)
                                    .foregroundStyle(K.coralInk.color)
                            }
                            ForEach(entry.warnings, id: \.self) {
                                warning in
                                Text(warning).font(.footnote)
                                    .foregroundStyle(K.mutedInk.color)
                            }
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    }

                    if entries.contains(where: { $0.status == .ready }) {
                        PrimaryButton(title: "Import "
                                      + "\(entries.filter { $0.status == .ready }.count) "
                                      + "ready files") {
                            runImport()
                        }
                        .disabled(running)
                        .accessibilityIdentifier("bulk.run")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .background(K.paper.color.ignoresSafeArea())
            .navigationTitle("Bulk import")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showingPicker,
                          allowedContentTypes: [.json, .data],
                          allowsMultipleSelection: true) { result in
                handlePicked(result)
            }
        }
    }

    private func summaryLine(_ summary: BulkImport.Summary) -> String {
        var line = "Imported \(summary.imported) · Skipped duplicates "
            + "\(summary.skipped) · Failed \(summary.failed) · "
            + "Invalid \(summary.invalid)"
        if summary.cancelled {
            line += ". Cancelled. \(summary.imported) files were "
                + "imported."
        }
        return line
    }

    private var errorReport: String {
        entries.filter { !$0.errors.isEmpty }.map { entry in
            "\(entry.fileName): " + entry.errors.joined(separator: "; ")
        }.joined(separator: "\n")
    }

    private func handlePicked(_ result: Result<[URL], Error>) {
        pickerError = nil
        summary = nil
        do {
            let urls = try result.get()
            if urls.count > BulkImport.maxFiles {
                pickerError = "You chose \(urls.count) files. The "
                    + "limit is \(BulkImport.maxFiles). Choose fewer "
                    + "files."
            }
            // Read one at a time, never all in memory beyond the
            // classified batch's ready payloads.
            var classified: [BulkImport.Entry] = []
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
                let size = (try? url.resourceValues(
                    forKeys: [.fileSizeKey]).fileSize) ?? 0
                if size > BulkImport.maxFileBytes {
                    classified.append(BulkImport.classify(
                        fileName: url.lastPathComponent, raw: "",
                        sizeBytes: size))
                    continue
                }
                let raw = (try? Data(contentsOf: url))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? ""
                classified.append(BulkImport.classify(
                    fileName: url.lastPathComponent, raw: raw,
                    sizeBytes: size > 0 ? size : raw.utf8.count))
            }
            entries = BulkImport.merge(existing: entries,
                                       incoming: classified)
        } catch {
            pickerError = "Those files couldn't be read."
        }
    }

    private func runImport() {
        running = true
        cancelled = false
        summary = nil
        Task { @MainActor in
            let result = await BulkImport.run(
                entries: entries,
                isCancelled: { cancelled },
                onUpdate: { entries = $0 },
                importer: { entry in
                    await importEntry(entry)
                })
            entries = result.entries
            summary = result.summary
            running = false
            await productivity.flushAchievements(decks: learning.decks)
        }
    }

    /// Returns nil on success or the failure message. Fresh ids on
    /// every copy (web bulk rule): re-importing a file never
    /// overwrites the original.
    private func importEntry(_ entry: BulkImport.Entry) async -> String? {
        guard let raw = entry.raw, let kind = entry.kind else {
            return "Nothing to import."
        }
        switch kind {
        case .deck, .questions:
            let outcome = await learning.importDeck(json: raw)
            return outcome.ok ? nil
                : outcome.errors.joined(separator: "; ")
        case .course:
            let outcome = await courses.importCourse(json: raw)
            return outcome.ok ? nil
                : outcome.errors.joined(separator: "; ")
        case .module:
            let outcome = await courses.importModule(json: raw)
            return outcome.ok ? nil
                : outcome.errors.joined(separator: "; ")
        case .cheatSheet:
            guard let data = try? JSONValue.parse(Data(raw.utf8))
            else { return "This isn't valid JSON." }
            var sheet = data["cheatSheet"] ?? data
            sheet.set("id", .string(UUID().uuidString))
            if sheet["createdAt"] == nil {
                sheet.set("createdAt", .number(LearningStore.nowMs))
            }
            sheet.set("updatedAt", .number(LearningStore.nowMs))
            await courses.saveCheatSheet(
                CheatSheetModel(payload: sheet))
            return nil
        case .notebook:
            let imported = await notebooks.importBundleData(
                Data(raw.utf8))
            return imported == nil
                ? "That notebook bundle couldn't be read." : nil
        case .backup:
            return "Library backups must be imported on their own."
        }
    }
}
