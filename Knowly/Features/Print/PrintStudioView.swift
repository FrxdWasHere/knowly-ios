import SwiftUI
import UIKit

/// Print Studio (UI draft 2.14): source + layout pickers, light-
/// paper preview pager (always light, both app modes), options,
/// vector PDF export with progress/cancel, DOCX export, system
/// print dialog, share sheet. One layout engine drives preview,
/// PDF and DOCX so they cannot drift apart.
struct PrintStudioView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var learning: LearningStore
    @EnvironmentObject private var courses: CourseStore

    @State private var layout: PrintLayoutKind = .flashcards
    @State private var sourceID: String?
    @State private var options = PrintOptions()
    @State private var pageIndex = 0
    @State private var showingOptions = false
    @State private var exportURL: URL?
    @State private var status: String?
    @State private var error: String?
    @State private var exporting = false
    @State private var exportProgress = 0.0
    @State private var exportCancelled = false

    private var sources: [(id: String, title: String)] {
        switch layout {
        case .flashcards, .exam:
            return learning.decks.map { ($0.id, $0.title) }
        case .cheatSheet:
            return courses.cheatSheets.map { ($0.id, $0.title) }
        case .course:
            return courses.courses.map { ($0.id, $0.title) }
        case .module:
            return courses.modules.map { ($0.id, $0.title) }
        }
    }

    private var selectedDeck: DeckModel? {
        sourceID.flatMap { learning.deck(id: $0) }
            ?? learning.decks.first
    }

    private var document: PrintDocument? {
        switch layout {
        case .flashcards:
            guard let deck = selectedDeck else { return nil }
            return PrintDocument(
                title: deck.title,
                blocks: [.title(deck.title)] + deck.questions.map {
                    .question(number: 0, prompt: $0.prompt,
                              options: [], answerLines: 0)
                })
        case .exam:
            guard let deck = selectedDeck else { return nil }
            return PrintDocuments.exam(
                deck: deck, options: options,
                instructions: "Answer every question. "
                    + "Options are shuffled on paper.")
        case .cheatSheet:
            guard let sheet = sourceID.flatMap({
                courses.cheatSheet(id: $0)
            }) ?? courses.cheatSheets.first else { return nil }
            return PrintDocuments.cheatSheet(sheet)
        case .course:
            guard let course = sourceID.flatMap({
                courses.course(id: $0)
            }) ?? courses.courses.first else { return nil }
            return PrintDocuments.course(course, options: options)
        case .module:
            guard let module = sourceID.flatMap({
                courses.module(id: $0)
            }) ?? courses.modules.first else { return nil }
            return PrintDocuments.module(module, options: options)
        }
    }

    private var pages: [PrintPage] {
        guard let document else { return [] }
        if layout == .flashcards, let deck = selectedDeck {
            return PrintLayoutEngine.flashcardPages(
                cards: PrintDocuments.flashcards(deck: deck),
                options: options)
        }
        return PrintLayoutEngine.paginate(document: document,
                                          options: options)
    }

    var body: some View {
        LearningScreen("Print studio") {
            Picker("Layout", selection: $layout) {
                ForEach(PrintLayoutKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityLabel("Print layout")
            .onChange(of: layout) { _ in
                sourceID = nil
                pageIndex = 0
                exportURL = nil
            }

            if sources.isEmpty {
                EmptyStateView(title: "Pick something to print",
                               message: "Pick something to print. "
                                   + "Create or import content first.")
            } else {
                Menu {
                    ForEach(sources, id: \.id) { source in
                        Button(source.title) {
                            sourceID = source.id
                            pageIndex = 0
                            exportURL = nil
                        }
                    }
                } label: {
                    DraftRow(title: document?.title ?? "Choose source",
                             detail: layout.label,
                             systemImage: "doc.text")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Print source")

                previewPager

                HStack(spacing: 12) {
                    SecondaryButton(title: "Options") {
                        showingOptions = true
                    }
                    SecondaryButton(title: "Print") { printPages() }
                }
                PrimaryButton(title: "Export PDF") { exportPDF() }
                    .disabled(exporting)
                    .accessibilityIdentifier("print.exportPDF")
                SecondaryButton(title: "Export DOCX") { exportDOCX() }
                    .disabled(exporting)
                    .accessibilityIdentifier("print.exportDOCX")
                if exporting {
                    ProgressView(value: exportProgress) {
                        Text("Exporting…")
                    }
                    Button("Cancel export", role: .destructive) {
                        exportCancelled = true
                    }
                    .frame(minHeight: 44)
                }
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Share exported file",
                              systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .accessibilityIdentifier("print.share")
                }
                if let status {
                    Text(status).font(.subheadline)
                        .foregroundStyle(K.ink.color)
                        .accessibilityIdentifier("print.status")
                }
                if let error { ErrorBanner(message: error) }
                Text("Previews and exports are light paper in both "
                     + "app modes. PDF text is vector — selectable "
                     + "and searchable.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        }
        .sheet(isPresented: $showingOptions) {
            PrintOptionsSheet(options: $options, layout: layout)
        }
        .task {
            await learning.loadIfNeeded()
            await courses.loadIfNeeded()
        }
    }

    private var previewPager: some View {
        let pages = self.pages
        return VStack(spacing: 8) {
            if pages.isEmpty {
                EmptyStateView(title: "Nothing to print",
                               message: "This source has no content yet.")
            } else {
                TabView(selection: $pageIndex) {
                    ForEach(Array(pages.enumerated()), id: \.offset) {
                        index, page in
                        PrintPagePreview(page: page, options: options)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 460)
                HStack {
                    Button("Previous page") {
                        pageIndex = max(0, pageIndex - 1)
                    }
                    .frame(minHeight: 44)
                    .disabled(pageIndex == 0)
                    Spacer()
                    MonoCount(text: "Page \(min(pageIndex + 1, pages.count)) / \(pages.count)")
                        .accessibilityLabel(
                            "Page \(min(pageIndex + 1, pages.count)) "
                            + "of \(pages.count)")
                    Spacer()
                    Button("Next page") {
                        pageIndex = min(pages.count - 1, pageIndex + 1)
                    }
                    .frame(minHeight: 44)
                    .disabled(pageIndex >= pages.count - 1)
                }
            }
        }
    }

    private func exportPDF() {
        guard let document else { return }
        exporting = true
        exportCancelled = false
        exportProgress = 0
        error = nil
        let pages = self.pages
        let options = self.options
        Task { @MainActor in
            defer { exporting = false }
            // Page-by-page with progress; cancel stops the export
            // and nothing is saved.
            let data = PrintExport.pdfData(
                pages: pages, options: options,
                title: document.title) { index, total in
                    exportProgress = Double(index) / Double(max(1, total))
                    return !exportCancelled
                }
            guard let data, !exportCancelled else {
                status = "Export cancelled. Nothing was saved."
                return
            }
            do {
                let name = FileStorageService.safeFileName(
                    document.title) ?? "knowly-print"
                exportURL = try environment.fileStorage.write(
                    data, area: .staging, name: "\(name).pdf")
                status = "PDF ready — \(pages.count) pages, "
                    + "\(data.count / 1024) KB."
            } catch {
                self.error = "The PDF couldn't be created. "
                    + "Nothing was saved."
            }
        }
    }

    private func exportDOCX() {
        guard let document else { return }
        error = nil
        let data: Data
        if layout == .flashcards, let deck = selectedDeck {
            data = PrintExport.flashcardDocxData(
                cards: PrintDocuments.flashcards(deck: deck),
                title: deck.title, options: options)
        } else {
            data = PrintExport.docxData(document: document,
                                        options: options)
        }
        do {
            let name = FileStorageService.safeFileName(document.title)
                ?? "knowly-print"
            exportURL = try environment.fileStorage.write(
                data, area: .staging, name: "\(name).docx")
            status = "DOCX ready — \(data.count / 1024) KB."
        } catch {
            self.error = "The DOCX couldn't be created. "
                + "Nothing was saved."
        }
    }

    private func printPages() {
        guard let document else { return }
        guard let data = PrintExport.pdfData(
            pages: pages, options: options, title: document.title)
        else {
            error = "The PDF couldn't be created. Nothing was saved."
            return
        }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = document.title
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true, completionHandler: nil)
    }
}

/// One light-paper page preview, scaled to fit. Sheet palette only.
struct PrintPagePreview: View {
    let page: PrintPage
    let options: PrintOptions

    var body: some View {
        GeometryReader { geo in
            let pageSize = options.pageSize
            let scale = min(geo.size.width / pageSize.width,
                            geo.size.height / pageSize.height)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(K.paperSheet.color)
                content
                    .frame(width: pageSize.width, height: pageSize.height,
                           alignment: .topLeading)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: pageSize.width * scale,
                           height: pageSize.height * scale,
                           alignment: .topLeading)
            }
            .frame(width: pageSize.width * scale,
                   height: pageSize.height * scale)
            .overlay(Rectangle().stroke(K.hairline.color, lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.colorScheme, .light)
        .accessibilityLabel("Print preview, page \(page.number)")
    }

    @ViewBuilder
    private var content: some View {
        switch page.content {
        case .flow(let blocks):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(blocks.enumerated()), id: \.offset) {
                    _, block in
                    blockView(block)
                }
            }
            .padding(options.marginPoints)
            .frame(width: options.pageSize.width,
                   height: options.pageSize.height,
                   alignment: .topLeading)
        case .cards(let cells):
            ZStack(alignment: .topLeading) {
                if options.cutGuides {
                    ForEach(cells) { cell in
                        Rectangle()
                            .stroke(K.paperMuted.color.opacity(0.6),
                                    style: StrokeStyle(
                                        lineWidth: 0.5, dash: [4, 4]))
                            .frame(width: cell.rect.width,
                                   height: cell.rect.height)
                            .offset(x: cell.rect.minX,
                                    y: cell.rect.minY)
                    }
                }
                ForEach(cells) { cell in
                    VStack(spacing: 4) {
                        Text(cell.text)
                            .font(.system(
                                size: CGFloat(options.fontSizePt + 1),
                                weight: cell.isBack ? .regular : .bold))
                            .foregroundStyle(K.paperInk.color)
                            .multilineTextAlignment(.center)
                        Text(cell.isBack ? "BACK" : "FRONT")
                            .font(.system(size: 7, design: .monospaced))
                            .foregroundStyle(K.paperMuted.color)
                    }
                    .padding(10)
                    .frame(width: cell.rect.width,
                           height: cell.rect.height)
                    .offset(x: cell.rect.minX, y: cell.rect.minY)
                }
            }
            .frame(width: options.pageSize.width,
                   height: options.pageSize.height,
                   alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func blockView(_ block: PrintBlock) -> some View {
        switch block {
        case .title(let text):
            Text(text)
                .font(.system(size: CGFloat(options.fontSizePt * 1.8),
                              weight: .bold))
                .foregroundStyle(K.paperInk.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 10)
        case .heading(let text):
            Text(text)
                .font(.system(size: CGFloat(options.fontSizePt * 1.25),
                              weight: .bold))
                .foregroundStyle(K.paperCoral.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 8)
        case .paragraph(let text):
            Text(text)
                .font(.system(size: CGFloat(options.fontSizePt)))
                .foregroundStyle(K.paperInk.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 4)
        case .bullet(let text):
            Text("•  \(text)")
                .font(.system(size: CGFloat(options.fontSizePt)))
                .foregroundStyle(K.paperInk.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .padding(.bottom, 4)
        case .question(let number, let prompt, let lines,
                       let answerLines):
            VStack(alignment: .leading, spacing: 2) {
                Text("\(number). \(prompt)")
                    .font(.system(size: CGFloat(options.fontSizePt),
                                  weight: .bold))
                    .foregroundStyle(K.paperInk.color)
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.system(
                            size: CGFloat(options.fontSizePt)))
                        .foregroundStyle(K.paperInk.color)
                        .padding(.leading, 16)
                }
                ForEach(0..<answerLines, id: \.self) { _ in
                    Rectangle().fill(K.paperMuted.color.opacity(0.5))
                        .frame(height: 0.5)
                        .padding(.leading, 16)
                        .padding(.top, CGFloat(options.fontSizePt * 1.6))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
        case .answerKeyLine(let number, let answer):
            Text("\(number). \(answer)")
                .font(.system(size: CGFloat(options.fontSizePt)))
                .foregroundStyle(K.paperInk.color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 2)
        case .rule:
            Rectangle().fill(K.paperCoral.color)
                .frame(width: 48, height: 1.5)
                .padding(.vertical, 4)
        }
    }
}

struct PrintOptionsSheet: View {
    @Binding var options: PrintOptions
    let layout: PrintLayoutKind
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Paper") {
                    Picker("Page size", selection: $options.paper) {
                        ForEach(PrintPaper.allCases) { paper in
                            Text(paper.label).tag(paper)
                        }
                    }
                    Toggle("Landscape", isOn: $options.landscape)
                    Stepper("Margins: \(options.marginMM, specifier: "%.1f") mm",
                            value: $options.marginMM,
                            in: 0...50, step: 1.27)
                    Stepper("Font size: \(Int(options.fontSizePt)) pt",
                            value: $options.fontSizePt,
                            in: 8...20, step: 1)
                }
                if layout == .flashcards {
                    Section("Flashcards") {
                        Picker("Cards per page",
                               selection: $options.cardsPerPage) {
                            ForEach(PrintLayoutEngine
                                        .cardsPerPageOptions, id: \.self) {
                                count in
                                Text("\(count)").tag(count)
                            }
                        }
                        Picker("Front and back",
                               selection: $options.backMode) {
                            ForEach(FlashcardBackMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        Toggle("Cut guides", isOn: $options.cutGuides)
                        Text("Duplex mirrors each back horizontally "
                             + "so a long-edge flip aligns it behind "
                             + "its front.")
                            .font(.footnote)
                            .foregroundStyle(K.mutedInk.color)
                    }
                }
                if layout == .exam || layout == .module {
                    Section("Answer key") {
                        Toggle("Include answer key",
                               isOn: $options.includeAnswerKey)
                    }
                }
            }
            .navigationTitle("Print options")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
