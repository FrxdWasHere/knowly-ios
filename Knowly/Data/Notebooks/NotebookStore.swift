import Combine
import Foundation
import UIKit

/// Phase 5 store: notebooks, sections, pages over the Phase 2 payload
/// repositories. Notebook metas load up front; pages load per notebook
/// on open (incremental — a large notebook never faults in the whole
/// library). Every mutation persists meta + that notebook's pages in
/// one Core Data save with sortIndex renormalized 0..<count (Option A).
@MainActor
final class NotebookStore: ObservableObject {
    @Published private(set) var notebooks: [NotebookModel] = []
    @Published private(set) var pagesByNotebook: [String: [NotePageModel]] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published var errorMessage: String?
    @Published var noticeMessage: String?

    let files: FileStorageService
    private let store: CoreDataLibraryStore

    init(store: CoreDataLibraryStore, files: FileStorageService) {
        self.store = store
        self.files = files
    }

    nonisolated static var nowMs: Double {
        Date().timeIntervalSince1970 * 1000
    }

    func notebook(id: String) -> NotebookModel? {
        notebooks.first { $0.id == id }
    }

    func pages(notebookID: String) -> [NotePageModel] {
        (pagesByNotebook[notebookID] ?? [])
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    func page(notebookID: String, pageID: String) -> NotePageModel? {
        pagesByNotebook[notebookID]?.first { $0.id == pageID }
    }

    /// Favorites first, then most recently updated (library list).
    var displayNotebooks: [NotebookModel] {
        notebooks.sorted {
            if $0.favorite != $1.favorite { return $0.favorite }
            return $0.updatedAt > $1.updatedAt
        }
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await load()
    }

    func load() async {
        isLoading = true
        defer { isLoading = false; hasLoaded = true }
        do {
            notebooks = try await store.notebooks().map {
                NotebookModel(payload: $0.payload, sortIndex: $0.sortIndex)
            }
            if notebooks.isEmpty,
               ProcessInfo.processInfo.arguments
                   .contains("-knowly-seed-phase5") {
                try await seedDemo()
            }
        } catch {
            errorMessage = "Your notebooks couldn't be read. Nothing was changed."
        }
    }

    /// Load one notebook's pages (only that notebook's), repair a
    /// missing default section, and stamp lastOpenedAt.
    @discardableResult
    func openNotebook(id: String) async -> [NotePageModel] {
        if pagesByNotebook[id] == nil {
            do {
                let records = try await store.notebookPages(notebookID: id)
                pagesByNotebook[id] = records.map {
                    NotePageModel(payload: $0.payload,
                                  sortIndex: $0.sortIndex)
                }
            } catch {
                errorMessage = "This notebook's pages couldn't be loaded. "
                    + "Your other notebooks are fine."
                pagesByNotebook[id] = []
            }
        }
        if var notebook = notebook(id: id) {
            let repaired = notebook.ensuringDefaultSection()
            notebook = repaired.notebook
            notebook.set("lastOpenedAt", .number(Self.nowMs))
            replace(notebook)
            await persistMeta(notebook)
        }
        return pages(notebookID: id)
    }

    // MARK: Persistence

    private func replace(_ notebook: NotebookModel) {
        if let index = notebooks.firstIndex(where: { $0.id == notebook.id }) {
            notebooks[index] = notebook
        } else {
            notebooks.append(notebook)
        }
    }

    /// Write meta + cached pages atomically. When pages were never
    /// loaded, only meta/sections write; stored pages stay untouched
    /// and pageIds in the payload remain authoritative.
    private func persist(_ notebook: NotebookModel,
                         deletedPageIDs: [String] = []) async {
        var notebook = notebook
        let cached = pagesByNotebook[notebook.id]
        if let cached {
            let ordered = cached.sorted { $0.sortIndex < $1.sortIndex }
            notebook.set("pageIds", .strings(ordered.map(\.id)))
            replace(notebook)
        }
        do {
            try await store.saveNotebookWithPages(
                notebook: EntityRecord(
                    id: notebook.id, title: notebook.title,
                    sortIndex: notebook.sortIndex, payload: notebook.payload),
                pages: (cached ?? []).map {
                    EntityRecord(id: $0.id, title: "",
                                 sortIndex: $0.sortIndex, payload: $0.payload)
                },
                deletedPageIDs: deletedPageIDs)
        } catch {
            errorMessage = "This notebook couldn't be saved. "
                + "Your edits are still here — try again."
        }
    }

    /// Meta/sections only; stored pages untouched (open path).
    private func persistMeta(_ notebook: NotebookModel) async {
        do {
            try await store.saveNotebookWithPages(
                notebook: EntityRecord(
                    id: notebook.id, title: notebook.title,
                    sortIndex: notebook.sortIndex, payload: notebook.payload),
                pages: [])
        } catch {
            errorMessage = "This notebook couldn't be saved. "
                + "Your edits are still here — try again."
        }
    }

    private func touch(_ notebook: NotebookModel) -> NotebookModel {
        var notebook = notebook
        notebook.set("updatedAt", .number(Self.nowMs))
        return notebook
    }

    // MARK: Notebook CRUD

    @discardableResult
    func createNotebook(title: String, subject: String, color: String,
                        emoji: String, template: PageTemplate,
                        width: Double, height: Double) async -> NotebookModel {
        let now = Self.nowMs
        var notebook = NotebookModel.new(
            title: title, subject: subject, color: color, emoji: emoji,
            template: template, width: width, height: height, now: now)
        notebook.sortIndex = (notebooks.map(\.sortIndex).max() ?? -1) + 1
        var page = NotePageModel.empty(
            notebookId: notebook.id, template: template,
            width: width, height: height,
            sectionId: notebook.sections.first?.id, now: now)
        page.sortIndex = 0
        notebooks.append(notebook)
        pagesByNotebook[notebook.id] = [page]
        await persist(touch(notebook))
        return self.notebook(id: notebook.id) ?? notebook
    }

    func updateNotebook(_ notebook: NotebookModel) async {
        replace(notebook)
        await persist(touch(notebook))
    }

    func toggleFavorite(id: String) async {
        guard var notebook = notebook(id: id) else { return }
        notebook.set("favorite", .bool(!notebook.favorite))
        replace(notebook)
        await persist(notebook)
    }

    func deleteNotebook(id: String) async {
        notebooks.removeAll { $0.id == id }
        pagesByNotebook[id] = nil
        do {
            try await store.deleteNotebook(id: id)
        } catch {
            errorMessage = "This notebook couldn't be deleted. Try again."
            await load()
        }
    }

    /// Full copy with fresh notebook/page ids (section/element ids kept,
    /// owner-scoped), bookmarks remapped, order preserved.
    func duplicateNotebook(id: String) async {
        guard let source = notebook(id: id) else { return }
        let sourcePages = await openNotebook(id: id)
        let now = Self.nowMs
        var copy = source
        let newID = NotebookIDs.new("nb", now: now)
        copy.set("id", .string(newID))
        copy.set("title", .string("\(source.title) copy"))
        copy.set("favorite", .bool(false))
        copy.set("createdAt", .number(now))
        copy.set("updatedAt", .number(now))
        copy.set("lastOpenedAt", .number(now))
        copy.sortIndex = (notebooks.map(\.sortIndex).max() ?? -1) + 1
        var idMap: [String: String] = [:]
        var copiedPages: [NotePageModel] = []
        for page in sourcePages {
            var pageCopy = page
            let newPageID = NotebookIDs.new("pg", now: now)
            idMap[page.id] = newPageID
            pageCopy.set("id", .string(newPageID))
            pageCopy.set("notebookId", .string(newID))
            copiedPages.append(pageCopy)
        }
        copy.set("bookmarkedPageIds", .strings(
            source.bookmarkedPageIds.compactMap { idMap[$0] }))
        notebooks.append(copy)
        pagesByNotebook[newID] = copiedPages
        await persist(copy)
    }

    // MARK: Sections

    func addSection(notebookID: String, name: String) async {
        guard var notebook = notebook(id: notebookID) else { return }
        var sections = notebook.sections
        sections.append(NotebookSectionModel(payload: .object([
            "id": .string(NotebookIDs.new("sc")),
            "name": .string(String(name.prefix(40))),
            "color": .string(notebook.color),
            "createdAt": .number(Self.nowMs),
        ])))
        notebook.setSections(sections)
        replace(notebook)
        await persist(touch(notebook))
    }

    func renameSection(notebookID: String, sectionID: String,
                       name: String) async {
        guard var notebook = notebook(id: notebookID) else { return }
        var sections = notebook.sections
        guard let index = sections.firstIndex(where: { $0.id == sectionID })
        else { return }
        sections[index].set(
            "name", .string(String(name.trimmingCharacters(
                in: .whitespaces).prefix(40))))
        notebook.setSections(sections)
        replace(notebook)
        await persist(touch(notebook))
    }

    /// Deleting a section keeps its pages: they fall back to the
    /// default (first) section, as on web.
    func deleteSection(notebookID: String, sectionID: String) async {
        _ = await openNotebook(id: notebookID)
        guard var notebook = notebook(id: notebookID),
              notebook.sections.count > 1 else { return }
        notebook.setSections(
            notebook.sections.filter { $0.id != sectionID })
        if var cached = pagesByNotebook[notebookID] {
            for index in cached.indices
            where cached[index].sectionId == sectionID {
                cached[index].set("sectionId", nil)
            }
            pagesByNotebook[notebookID] = cached
        }
        replace(notebook)
        await persist(touch(notebook))
    }

    func moveSection(notebookID: String, sectionID: String,
                     offset: Int) async {
        guard var notebook = notebook(id: notebookID) else { return }
        var sections = notebook.sections
        guard let from = sections.firstIndex(where: { $0.id == sectionID })
        else { return }
        let to = from + offset
        guard sections.indices.contains(to) else { return }
        sections.swapAt(from, to)
        notebook.setSections(sections)
        replace(notebook)
        await persist(touch(notebook))
    }

    // MARK: Pages

    private func renormalize(notebookID: String) {
        guard var cached = pagesByNotebook[notebookID] else { return }
        cached.sort { $0.sortIndex < $1.sortIndex }
        for index in cached.indices { cached[index].sortIndex = index }
        pagesByNotebook[notebookID] = cached
    }

    @discardableResult
    func addPage(notebookID: String, afterPageID: String? = nil,
                 sectionID: String? = nil,
                 template: PageTemplate? = nil,
                 paperMode: NotePaperMode = .light) async -> NotePageModel? {
        guard let notebook = notebook(id: notebookID) else { return nil }
        _ = await openNotebook(id: notebookID)
        var page = NotePageModel.empty(
            notebookId: notebookID,
            template: template ?? notebook.defaultTemplate,
            width: notebook.width, height: notebook.height,
            paperMode: paperMode,
            sectionId: sectionID ?? notebook.sections.first?.id,
            now: Self.nowMs)
        var cached = pages(notebookID: notebookID)
        let insertIndex: Int
        if let afterPageID,
           let after = cached.firstIndex(where: { $0.id == afterPageID }) {
            insertIndex = after + 1
        } else {
            insertIndex = cached.count
        }
        page.sortIndex = insertIndex
        cached.insert(page, at: insertIndex)
        pagesByNotebook[notebookID] = cached
        renormalize(notebookID: notebookID)
        await persist(touch(notebook))
        return self.page(notebookID: notebookID, pageID: page.id)
    }

    @discardableResult
    func duplicatePage(notebookID: String,
                       pageID: String) async -> NotePageModel? {
        guard let notebook = notebook(id: notebookID),
              let source = page(notebookID: notebookID, pageID: pageID)
        else { return nil }
        var copy = source
        let now = Self.nowMs
        copy.set("id", .string(NotebookIDs.new("pg", now: now)))
        // Duplicate is a new page event: createdAt = now (web
        // duplicatePage), order comes from sortIndex, not the clock.
        copy.set("createdAt", .number(now))
        copy.set("updatedAt", .number(now))
        var cached = pages(notebookID: notebookID)
        let insertIndex = (cached.firstIndex { $0.id == pageID } ?? -1) + 1
        copy.sortIndex = insertIndex
        cached.insert(copy, at: insertIndex)
        pagesByNotebook[notebookID] = cached
        renormalize(notebookID: notebookID)
        await persist(touch(notebook))
        return page(notebookID: notebookID, pageID: copy.id)
    }

    func deletePage(notebookID: String, pageID: String) async {
        guard var notebook = notebook(id: notebookID) else { return }
        pagesByNotebook[notebookID]?.removeAll { $0.id == pageID }
        notebook.set("bookmarkedPageIds", .strings(
            notebook.bookmarkedPageIds.filter { $0 != pageID }))
        renormalize(notebookID: notebookID)
        replace(notebook)
        await persist(touch(notebook), deletedPageIDs: [pageID])
    }

    /// Web movePage: swap with the neighbour within the active section
    /// in the global order; other sections' pages stay put.
    func movePage(notebookID: String, pageID: String, offset: Int) async {
        guard let notebook = notebook(id: notebookID) else { return }
        var cached = pages(notebookID: notebookID)
        guard let from = cached.firstIndex(where: { $0.id == pageID })
        else { return }
        let sectionID = cached[from].sectionId
            ?? notebook.sections.first?.id
        let sectionIndices = cached.indices.filter {
            (cached[$0].sectionId ?? notebook.sections.first?.id) == sectionID
        }
        guard let position = sectionIndices.firstIndex(of: from) else {
            return
        }
        let targetPosition = position + offset
        guard sectionIndices.indices.contains(targetPosition) else { return }
        cached.swapAt(from, sectionIndices[targetPosition])
        for index in cached.indices { cached[index].sortIndex = index }
        pagesByNotebook[notebookID] = cached
        await persist(touch(notebook))
    }

    func movePageToSection(notebookID: String, pageID: String,
                           sectionID: String?) async {
        guard let notebook = notebook(id: notebookID),
              var cached = pagesByNotebook[notebookID],
              let index = cached.firstIndex(where: { $0.id == pageID })
        else { return }
        cached[index].set("sectionId",
                          sectionID.map(JSONValue.string))
        cached[index].set("updatedAt", .number(Self.nowMs))
        pagesByNotebook[notebookID] = cached
        await persist(touch(notebook))
    }

    func toggleBookmark(notebookID: String, pageID: String) async {
        guard var notebook = notebook(id: notebookID) else { return }
        var bookmarks = notebook.bookmarkedPageIds
        if bookmarks.contains(pageID) {
            bookmarks.removeAll { $0 == pageID }
        } else {
            bookmarks.append(pageID)
        }
        notebook.set("bookmarkedPageIds", .strings(bookmarks))
        replace(notebook)
        await persist(notebook)
    }

    /// Save an edited page (canvas autosave). Elements, template, paper
    /// mode and opacity all ride the payload; sortIndex is preserved.
    func savePage(_ page: NotePageModel) async {
        guard let notebook = notebook(id: page.notebookId) else { return }
        var page = page
        page.set("updatedAt", .number(Self.nowMs))
        if var cached = pagesByNotebook[page.notebookId],
           let index = cached.firstIndex(where: { $0.id == page.id }) {
            page.sortIndex = cached[index].sortIndex
            cached[index] = page
            pagesByNotebook[page.notebookId] = cached
        } else {
            pagesByNotebook[page.notebookId] = [page]
        }
        await persist(touch(notebook))
    }

    // MARK: Bundle import/export

    /// Display-order bundle with media resolved to data URLs.
    func exportBundleData(notebookID: String) async -> Data? {
        guard let notebook = notebook(id: notebookID) else { return nil }
        let loaded = await openNotebook(id: notebookID)
        let resolved = loaded.map { page -> NotePageModel in
            var page = page
            page.payload = NotebookMedia.resolveMedia(
                in: page.payload, files: files)
            return page
        }
        let bundle = NotebookBundleCodec.export(
            notebook: notebook, pages: resolved, exportedAt: Self.nowMs)
        let broken = loaded.flatMap {
            NotebookMedia.unresolvedRefs(in: $0.payload, files: files)
        }
        if !broken.isEmpty {
            noticeMessage = "\(broken.count) media file(s) were missing "
                + "and exported as references. The rest of the notebook "
                + "exported normally."
        }
        return try? bundle.serializedData(pretty: true)
    }

    @discardableResult
    func importBundleData(_ data: Data) async -> NotebookModel? {
        guard let parsed = try? JSONValue.parse(data),
              let built = NotebookBundleCodec.normalizeImported(
                parsed, now: Self.nowMs) else {
            errorMessage = "That file isn't a Knowly notebook bundle. "
                + "Nothing was imported."
            return nil
        }
        var notebook = built.notebook
        notebook.sortIndex = (notebooks.map(\.sortIndex).max() ?? -1) + 1
        notebooks.append(notebook)
        pagesByNotebook[notebook.id] = built.pages
        // Single atomic save: a failed import leaves no orphan pages
        // under a nonexistent notebook (web bundle-import gap, fixed).
        await persist(notebook)
        if errorMessage != nil {
            notebooks.removeAll { $0.id == notebook.id }
            pagesByNotebook[notebook.id] = nil
            return nil
        }
        return notebook
    }

    // MARK: PDF import

    /// Import a PDF as a new notebook, or append its pages to an
    /// existing one. Pages + meta persist in one save (rollback-safe).
    @discardableResult
    func importPDF(data: Data, title: String,
                   intoNotebookID: String? = nil) async -> NotebookModel? {
        let now = Self.nowMs
        var notebook: NotebookModel
        let isNew: Bool
        if let intoNotebookID, let existing = self.notebook(id: intoNotebookID) {
            notebook = existing
            isNew = false
            _ = await openNotebook(id: existing.id)
        } else {
            var created = NotebookModel.new(
                title: title, subject: "PDF", color: "#42a5f5",
                emoji: "📄", template: .blank, width: 794, height: 1123,
                now: now)
            created.sortIndex = (notebooks.map(\.sortIndex).max() ?? -1) + 1
            notebook = created
            isNew = true
        }
        do {
            let result = try NotebookPDFImporter.importPDF(
                data: data, notebookId: notebook.id,
                sectionId: notebook.sections.first?.id, now: now,
                files: files)
            var cached = pages(notebookID: notebook.id)
            var imported = result.pages
            if let first = imported.first, isNew {
                notebook.set("width", .number(first.width))
                notebook.set("height", .number(first.height))
            }
            for index in imported.indices {
                imported[index].sortIndex = cached.count + index
            }
            cached.append(contentsOf: imported)
            if isNew { notebooks.append(notebook) }
            pagesByNotebook[notebook.id] = cached
            renormalize(notebookID: notebook.id)
            await persist(touch(notebook))
            if result.truncated {
                noticeMessage = "Imported the first \(result.imported) "
                    + "of \(result.total) pages (100-page limit)."
            }
            return self.notebook(id: notebook.id)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? "That PDF couldn't be imported. Nothing was changed."
            return nil
        }
    }

    // MARK: Search + study text

    func search(query: String) async -> [NoteSearchHit] {
        do {
            let records = try await store.allNotebookPages()
            let pages = records.map {
                NotePageModel(payload: $0.payload, sortIndex: $0.sortIndex)
            }
            return NotebookSearch.search(
                notebooks: notebooks, pages: pages, query: query).hits
        } catch {
            errorMessage = "Search couldn't read your notebooks."
            return []
        }
    }

    func studyText(notebookID: String) async -> String {
        let loaded = await openNotebook(id: notebookID)
        return NotebookSearch.collectNotebookText(pages: loaded)
    }

    // MARK: Demo seed (screenshots only, labelled)

    private func seedDemo() async throws {
        let now = Self.nowMs
        var notebook = NotebookModel.new(
            title: "Biology notes (demo seed)", subject: "Biology",
            color: "#35c2a1", emoji: "🔬", template: .lined,
            width: 794, height: 1123, now: now)
        let labSection = NotebookSectionModel(payload: .object([
            "id": .string("sc-seed-lab"), "name": .string("Lab"),
            "color": .string("#f2a65a"), "createdAt": .number(now),
        ]))
        notebook.setSections(notebook.sections + [labSection])
        let sectionID = notebook.sections.first?.id

        func strokePoints(_ base: [(Double, Double)]) -> [Double] {
            base.flatMap { [$0.0, $0.1, 0.6] }
        }
        // Visible demo image + 1s silent WAV, generated inline.
        let demoImage = UIGraphicsImageRenderer(
            size: CGSize(width: 440, height: 180)).image { context in
            UIColor(red: 0.21, green: 0.76, blue: 0.63, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 440, height: 180))
            UIColor(red: 0.76, green: 0.16, blue: 0.18, alpha: 1).setFill()
            context.cgContext.fillEllipse(
                in: CGRect(x: 150, y: 30, width: 140, height: 120))
            let label = "Leaf diagram (demo)" as NSString
            label.draw(
                at: CGPoint(x: 24, y: 140),
                withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 24),
                    .foregroundColor: UIColor.white,
                ])
        }
        let png = demoImage.pngData() ?? Data()
        let imageRef = (try? NotebookMedia.store(
            data: png, mimeType: "image/png", files: files))
            ?? FileStorageService.encodeDataURL(
                mimeType: "image/png", data: png)
        var wav = Data()
        let sampleRate = 8000
        let dataSize = sampleRate * 2
        func append32(_ value: UInt32) {
            var v = value.littleEndian
            wav.append(Data(bytes: &v, count: 4))
        }
        func append16(_ value: UInt16) {
            var v = value.littleEndian
            wav.append(Data(bytes: &v, count: 2))
        }
        wav.append(Data("RIFF".utf8)); append32(UInt32(36 + dataSize))
        wav.append(Data("WAVEfmt ".utf8)); append32(16); append16(1)
        append16(1); append32(UInt32(sampleRate))
        append32(UInt32(sampleRate * 2)); append16(2); append16(16)
        wav.append(Data("data".utf8)); append32(UInt32(dataSize))
        wav.append(Data(count: dataSize))
        let audioRef = (try? NotebookMedia.store(
            data: wav, mimeType: "audio/wav", files: files))
            ?? FileStorageService.encodeDataURL(
                mimeType: "audio/wav", data: wav)

        var page1 = NotePageModel.empty(
            notebookId: notebook.id, template: .lined,
            width: 794, height: 1123, sectionId: sectionID, now: now)
        var title = NoteElementModel.text(
            x: 64, y: 56, text: "Photosynthesis — demo seed")
        title.set("width", .number(660))
        title.set("fontSize", .number(34))
        title.set("bold", .bool(true))
        var audio = NoteElementModel.audio(
            x: 64, y: 640, src: audioRef, label: "Lecture clip (demo)",
            durationMs: 1000,
            waveform: AudioRules.downsampleWaveform(
                (0..<96).map { 0.3 + 0.6 * abs(sin(Double($0) / 6)) }))
        audio.set("transcript", .string(
            "Light reactions split water and release oxygen."))
        var tape = NoteElementModel.tape(x: 64, y: 520)
        tape.set("label", .string("6CO2 + 6H2O → C6H12O6 + 6O2"))
        page1.setElements([
            NoteElementModel.stroke(
                tool: .highlighter,
                points: strokePoints([(60, 120), (360, 118), (700, 122)]),
                color: "#fde68a", width: 26, opacity: 0.65),
            title,
            NoteElementModel.stroke(
                tool: .pen,
                points: strokePoints([(70, 210), (180, 180), (290, 225),
                                      (410, 175), (540, 220), (690, 185)]),
                color: "#2563eb", width: 5, opacity: 1),
            NoteElementModel.stroke(
                tool: .pencil,
                points: strokePoints([(70, 300), (240, 285), (430, 305),
                                      (690, 290)]),
                color: "#1f2937", width: 4, opacity: 0.85),
            NoteElementModel.sticky(x: 480, y: 330),
            NoteElementModel.shape(kind: .ellipse, x: 90, y: 350,
                                   width: 300, height: 130,
                                   stroke: "#059669"),
            tape,
            NoteElementModel.image(x: 480, y: 520, width: 220, height: 90,
                                   src: imageRef, alt: "Demo leaf diagram"),
            audio,
        ])
        page1.sortIndex = 0

        var page2 = NotePageModel.empty(
            notebookId: notebook.id, template: .grid,
            width: 794, height: 1123, paperMode: .dark,
            sectionId: labSection.id, now: now + 1000)
        var darkText = NoteElementModel.text(
            x: 64, y: 64, text: "Lab — dark paper page (demo)",
            color: "#e7e4de")
        darkText.set("fontSize", .number(30))
        page2.setElements([
            darkText,
            NoteElementModel.stroke(
                tool: .pen,
                points: strokePoints([(70, 220), (300, 190), (520, 235),
                                      (700, 200)]),
                color: "#e7e4de", width: 5, opacity: 1),
        ])
        page2.sortIndex = 1

        var page3 = NotePageModel.empty(
            notebookId: notebook.id, template: .blank,
            width: 794, height: 1123, sectionId: labSection.id,
            now: now + 2000)
        page3.set("searchText", .string(
            "Photosynthesis converts light energy into chemical energy "
            + "stored in glucose. Imported PDF page text is searchable."))
        var annotation = NoteElementModel.text(
            x: 64, y: 80, text: "PDF background + annotation overlay (demo)")
        annotation.set("fontSize", .number(26))
        page3.setElements([
            annotation,
            NoteElementModel.stroke(
                tool: .highlighter,
                points: strokePoints([(60, 150), (420, 148), (720, 152)]),
                color: "#bbf7d0", width: 24, opacity: 0.7),
        ])
        page3.sortIndex = 2

        notebooks.append(notebook)
        pagesByNotebook[notebook.id] = [page1, page2, page3]
        await persist(notebook)
    }
}
