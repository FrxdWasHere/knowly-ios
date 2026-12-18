import XCTest
@testable import Knowly

/// Phase 5 golden tests: web notebook contract (types.ts, db.ts
/// sanitize/bundle/search, audio.ts, pdf.ts, study.ts, render.ts
/// ordering) + Option A page order + media data-URL boundary.
final class Phase5GoldenTests: XCTestCase {
    private let now: Double = 1_700_000_000_000

    private func fixtureData(_ name: String) throws -> Data {
        let bundle = Bundle(for: Phase5GoldenTests.self)
        if let url = bundle.url(forResource: name, withExtension: "json") {
            return try Data(contentsOf: url)
        }
        let root = try XCTUnwrap(bundle.resourceURL)
        let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            if url.lastPathComponent == "\(name).json" {
                return try Data(contentsOf: url)
            }
        }
        throw XCTSkip("Fixture \(name) not in test bundle")
    }

    // MARK: Constants / paper

    func testTemplatesSizesColoursPaper() {
        XCTAssertEqual(PageTemplate.allCases.map(\.rawValue),
                       ["blank", "lined", "grid", "dotted", "cornell",
                        "checklist", "graph", "music"])
        XCTAssertEqual(NotebookConstants.pageSizes.map(\.id),
                       ["a4", "letter", "square", "wide"])
        XCTAssertEqual(NotebookConstants.pageSizes[0].width, 794)
        XCTAssertEqual(NotebookConstants.pageSizes[0].height, 1123)
        XCTAssertEqual(NotebookConstants.penColors.count, 8)
        XCTAssertEqual(NotebookConstants.highlighterColors.count, 5)
        XCTAssertEqual(NotePaperMode.light.paperHex, "#fffefa")
        XCTAssertEqual(NotePaperMode.dark.paperHex, "#201e1a")
        XCTAssertEqual(NotePaperMode.dark.inkHex, "#e7e4de")
        // Legacy page (no paperMode) renders light; opacity 0 preserved.
        let legacy = NotePageModel(payload: .object([
            "id": .string("p"), "templateOpacity": .number(0)]))
        XCTAssertEqual(legacy.paperMode, .light)
        XCTAssertEqual(legacy.templateOpacity, 0)
        XCTAssertEqual(NotebookConstants.clampTemplateOpacity(140), 100)
        XCTAssertEqual(NotebookConstants.clampTemplateOpacity(nil), 100)
        XCTAssertTrue(NotebookConstants.isDarkHex("#1f2937"))
        XCTAssertFalse(NotebookConstants.isDarkHex("#f8fafc"))
    }

    // MARK: Sanitize (web db.ts)

    func testSanitizeRepairsAndDrops() {
        XCTAssertNil(NotebookSanitize.element(.object([
            "type": .string("hologram")])))
        XCTAssertNil(NotebookSanitize.element(.object([
            "type": .string("stroke"),
            "points": .array([.number(1), .number(2)])])))
        XCTAssertNil(NotebookSanitize.element(.object([
            "type": .string("stroke"),
            "points": .array([.number(1), .number(2), .number(0.5),
                              .number(3), .number(4)])])))
        XCTAssertNil(NotebookSanitize.element(.object([
            "type": .string("text"), "x": .number(1)])))
        XCTAssertNil(NotebookSanitize.element(.object([
            "type": .string("shape"), "shape": .string("star"),
            "x": .number(0), "y": .number(0),
            "width": .number(10), "height": .number(10)])))
        XCTAssertNil(NotebookSanitize.element(.object([
            "type": .string("image"), "x": .number(0), "y": .number(0),
            "width": .number(10), "height": .number(10)])))
        let stroke = NotebookSanitize.element(.object([
            "type": .string("stroke"),
            "points": .array([.number(0), .number(0), .number(0.5),
                              .number(9), .number(9), .number(0.6)])]))
        XCTAssertEqual(stroke?["tool"]?.stringValue, "pen")
        XCTAssertEqual(stroke?["color"]?.stringValue, "#1f2937")
        XCTAssertEqual(stroke?["width"]?.numberValue, 4)
        XCTAssertEqual(stroke?["opacity"]?.numberValue, 1)
        let text = NotebookSanitize.element(.object([
            "id": .string("t1"), "type": .string("text"),
            "x": .number(0), "y": .number(0),
            "width": .number(100), "height": .number(50),
            "bold": .bool(true), "align": .string("right")]))
        XCTAssertEqual(text?["fontSize"]?.numberValue, 18)
        XCTAssertEqual(text?["bold"]?.boolValue, true)
        XCTAssertEqual(text?["align"]?.stringValue, "right")
        let audio = NotebookSanitize.element(.object([
            "type": .string("audio"), "x": .number(0), "y": .number(0),
            "width": .number(300), "height": .number(80),
            "src": .string("data:audio/wav;base64,AAAA"),
            "durationMs": .number(9_999_999),
            "transcript": .string("  hello  ")]))
        XCTAssertEqual(audio?["label"]?.stringValue, "Recording")
        XCTAssertEqual(audio?["durationMs"]?.numberValue,
                       AudioRules.maxDurationMs)
        XCTAssertEqual(audio?["transcript"]?.stringValue, "hello")
    }

    // MARK: Bundle round-trip, reordered (Option A)

    func testReorderedBundleImportSeedsFromPageIds() throws {
        let parsed = try JSONValue.parse(
            fixtureData("reordered-bundle"))
        let built = try XCTUnwrap(
            NotebookBundleCodec.normalizeImported(parsed, now: now))
        let notebook = built.notebook
        let pages = built.pages
        // Re-id + imported suffix + favorite reset; sections kept.
        XCTAssertNotEqual(notebook.id, "nb-reordered")
        XCTAssertEqual(notebook.title, "Reordered fixture (imported)")
        XCTAssertFalse(notebook.favorite)
        XCTAssertEqual(notebook.sections.map(\.id),
                       ["sc-keep-1", "sc-keep-2"])
        XCTAssertEqual(notebook.linkedDeckId, "deck-bio")
        // Display order from pageIds: c, a, b, then orphan d appended.
        // Templates identify pages after re-id: cornell, lined, grid, dotted.
        XCTAssertEqual(pages.map { $0.template.rawValue },
                       ["cornell", "lined", "grid", "dotted"])
        XCTAssertEqual(pages.map(\.sortIndex), [0, 1, 2, 3])
        XCTAssertEqual(notebook.pageIds, pages.map(\.id))
        // createdAt preserved verbatim (historical, not order).
        XCTAssertEqual(pages[1].createdAt, 1_690_001_000_000)
        // Bookmark remapped to the dark page; missing dropped.
        XCTAssertEqual(notebook.bookmarkedPageIds, [pages[2].id])
        // Unknown sectionId dropped; known kept.
        XCTAssertNil(pages[0].sectionId)
        XCTAssertEqual(pages[1].sectionId, "sc-keep-1")
        // All 7 element variants survive; unknown + bad stroke dropped.
        XCTAssertEqual(pages[1].elements.map(\.type),
                       ["stroke", "stroke", "text", "sticky", "tape",
                        "shape", "image", "audio"])
        // Stroke triples preserved exactly.
        XCTAssertEqual(pages[1].elements[0].points,
                       [10, 10, 0.5, 100, 40, 0.7, 200, 20, 0.6])
        // Negative shape width preserved (arrow direction).
        XCTAssertEqual(pages[1].elements[5].width, -160)
        XCTAssertEqual(pages[1].elements[5].bounds.width, 160)
        XCTAssertEqual(pages[2].paperMode, .dark)
    }

    func testBundleExportDisplayOrderRoundTrip() throws {
        let parsed = try JSONValue.parse(fixtureData("reordered-bundle"))
        let built = try XCTUnwrap(
            NotebookBundleCodec.normalizeImported(parsed, now: now))
        let exported = NotebookBundleCodec.export(
            notebook: built.notebook, pages: built.pages, exportedAt: now)
        // pages[] and pageIds both in display order (intentional bug fix).
        let exportedIDs = (exported["pages"]?.arrayValue ?? [])
            .compactMap { $0["id"]?.stringValue }
        XCTAssertEqual(exportedIDs, built.pages.map(\.id))
        XCTAssertEqual(exported["notebook"]?["pageIds"]?.stringArray,
                       exportedIDs)
        // Re-import preserves the same display order.
        let reimported = try XCTUnwrap(
            NotebookBundleCodec.normalizeImported(exported, now: now + 1))
        XCTAssertEqual(reimported.pages.map { $0.template.rawValue },
                       built.pages.map { $0.template.rawValue })
        XCTAssertEqual(reimported.pages.map(\.sortIndex), [0, 1, 2, 3])
        // Element order/z-order preserved through both trips.
        XCTAssertEqual(reimported.pages[1].elements.map(\.id),
                       built.pages[1].elements.map(\.id))
    }

    func testBundleRejectsNonBundleAndMissingTitle() {
        XCTAssertNil(NotebookBundleCodec.normalizeImported(
            .object(["format": .string("other")]), now: now))
        XCTAssertNil(NotebookBundleCodec.normalizeImported(.object([
            "format": .string("knowly-notebook"),
            "notebook": .object(["title": .string("  ")]),
            "pages": .array([]),
        ]), now: now))
    }

    // MARK: Search + study text

    private func searchFixture() -> ([NotebookModel], [NotePageModel]) {
        var notebook = NotebookModel.new(
            title: "Biology", subject: "Science", color: "#35c2a1",
            emoji: "🔬", template: .lined, width: 794, height: 1123,
            now: now)
        notebook.set("id", .string("nb1"))
        var page = NotePageModel.empty(
            notebookId: "nb1", template: .lined, width: 794, height: 1123,
            now: now)
        page.set("searchText", .string("Osmosis moves water"))
        var audio = NoteElementModel.audio(
            x: 0, y: 0, src: "data:audio/wav;base64,AAAA",
            label: "Lecture", durationMs: 1000, waveform: [])
        audio.set("transcript", .string("Photosynthesis in leaves"))
        page.setElements([
            .text(x: 0, y: 0, text: "Mitochondria makes ATP"),
            audio,
        ])
        page.sortIndex = 0
        return ([notebook], [page])
    }

    func testSearchCoversTextPdfAndTranscript() {
        let (notebooks, pages) = searchFixture()
        XCTAssertEqual(NotebookSearch.search(
            notebooks: notebooks, pages: pages, query: "osmosis").total, 1)
        XCTAssertEqual(NotebookSearch.search(
            notebooks: notebooks, pages: pages,
            query: "mitochondria").total, 1)
        // Transcript searchable (documented fix vs web db.ts haystack).
        XCTAssertEqual(NotebookSearch.search(
            notebooks: notebooks, pages: pages,
            query: "photosynthesis").total, 1)
        // Notebook title is not in the haystack (web rule).
        XCTAssertEqual(NotebookSearch.search(
            notebooks: notebooks, pages: pages, query: "biology").total, 0)
        XCTAssertEqual(NotebookSearch.search(
            notebooks: notebooks, pages: pages, query: "  ").total, 0)
    }

    func testStudyTextExtractionAndPrompts() {
        let (_, pages) = searchFixture()
        let text = NotebookSearch.collectNotebookText(pages: pages)
        XCTAssertTrue(text.hasPrefix("--- Page 1 ---"))
        XCTAssertTrue(text.contains("Osmosis moves water"))
        XCTAssertTrue(text.contains("Photosynthesis in leaves"))
        let summary = NotebookSearch.summaryPrompt(
            title: "Biology", text: text)
        XCTAssertTrue(summary.contains("NOTEBOOK: Biology"))
        XCTAssertTrue(summary.contains("Do not invent facts"))
        XCTAssertTrue(NotebookSearch.flashcardPrompt(
            title: "Biology", text: text).contains("15 flashcards"))
        XCTAssertTrue(NotebookSearch.quizPrompt(
            title: "Biology", text: text).contains("10-question quiz"))
    }

    // MARK: Audio + PDF rules

    func testAudioRules() {
        XCTAssertEqual(AudioRules.formatRecordingTime(7000), "0:07")
        XCTAssertEqual(AudioRules.formatRecordingTime(204000), "3:24")
        XCTAssertEqual(AudioRules.formatRecordingTime(600000), "10:00")
        XCTAssertTrue(AudioRules.recordingHitCap(600000))
        XCTAssertFalse(AudioRules.recordingHitCap(599999))
        XCTAssertEqual(AudioRules.downsampleWaveform([]).count, 48)
        XCTAssertEqual(AudioRules.downsampleWaveform([0, 1, 0, 0.5],
                                                     bars: 2), [1, 0.5])
        XCTAssertEqual(AudioRules.normalizeTranscript("  hi  "), "hi")
        XCTAssertNil(AudioRules.normalizeTranscript("   "))
        XCTAssertEqual(AudioRules.durationLabel(65000), "1:05")
        XCTAssertNil(AudioRules.durationLabel(nil))
        let waveform = AudioRules.normalizeWaveform(
            .array((0..<300).map { _ in .number(2) }))
        XCTAssertEqual(waveform?.count, 192)
        XCTAssertEqual(waveform?.first, 1)
    }

    func testPdfImportPlan() {
        XCTAssertEqual(PdfRules.importPlan(totalPages: 5).imported, 5)
        let plan = PdfRules.importPlan(totalPages: 140)
        XCTAssertEqual(plan.imported, 100)
        XCTAssertEqual(plan.total, 140)
        XCTAssertTrue(plan.truncated)
        XCTAssertEqual(PdfRules.maxFileSize, 50 * 1024 * 1024)
    }

    // MARK: Geometry / hit test / undo

    func testHitTestAndSimplify() {
        let stroke = NoteElementModel.stroke(
            tool: .pen, points: [0, 0, 0.5, 100, 0, 0.5],
            color: "#1f2937", width: 4, opacity: 1)
        XCTAssertTrue(stroke.hitTest(px: 50, py: 8))
        XCTAssertFalse(stroke.hitTest(px: 50, py: 40))
        let simplified = StrokeGeometry.simplify(
            points: [0, 0, 0.5, 0.4, 0.2, 0.5, 50, 0, 0.6, 100, 0, 0.7])
        XCTAssertEqual(simplified.count % 3, 0)
        XCTAssertEqual(Array(simplified.suffix(3)), [100, 0, 0.7])
        XCTAssertEqual(StrokeGeometry.simulatedPressure(
            distance: 0, tool: .highlighter), 0.5)
        XCTAssertGreaterThan(StrokeGeometry.radius(
            width: 10, pressure: 0.9, tool: .pen),
            StrokeGeometry.radius(width: 10, pressure: 0.2, tool: .pen))
        XCTAssertEqual(StrokeGeometry.radius(
            width: 24, pressure: 0.1, tool: .highlighter), 12)
    }

    func testUndoStack() {
        var stack = UndoStack<Int>(depthCap: 2)
        stack.record(1)
        stack.record(2)
        stack.record(3)
        XCTAssertEqual(stack.undo(current: 4), 3)
        XCTAssertEqual(stack.undo(current: 3), 2)
        XCTAssertNil(stack.undo(current: 2))
        XCTAssertEqual(stack.redo(current: 2), 3)
        stack.record(9)
        XCTAssertFalse(stack.canRedo)
    }

    // MARK: Media boundary

    func testMediaExtractResolveRoundTrip() throws {
        let files = FileStorageService(
            root: FileManager.default.temporaryDirectory
                .appendingPathComponent("knowly-phase5-\(UUID().uuidString)"))
        let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII="
        var page = NotePageModel.empty(
            notebookId: "nb", template: .blank, width: 794, height: 1123,
            now: now)
        page.set("background", .string(png))
        page.setElements([
            .image(x: 0, y: 0, width: 100, height: 100, src: png),
            .image(x: 0, y: 0, width: 100, height: 100,
                   src: "https://example.com/leaf.png"),
        ])
        let extracted = NotebookMedia.extractMedia(
            in: page.payload, files: files)
        let background = try XCTUnwrap(
            extracted["background"]?.stringValue)
        XCTAssertTrue(NotebookMedia.isRef(background))
        let elements = extracted["elements"]?.arrayValue ?? []
        XCTAssertTrue(NotebookMedia.isRef(
            elements[0]["src"]?.stringValue ?? ""))
        // Remote src untouched; identical bytes dedupe to one file.
        XCTAssertEqual(elements[1]["src"]?.stringValue,
                       "https://example.com/leaf.png")
        XCTAssertEqual(background, elements[0]["src"]?.stringValue)
        let resolved = NotebookMedia.resolveMedia(
            in: extracted, files: files)
        XCTAssertEqual(resolved["background"]?.stringValue, png)
        XCTAssertEqual(resolved["elements"]?.arrayValue?.first?["src"]?
            .stringValue, png)
        XCTAssertTrue(NotebookMedia.unresolvedRefs(
            in: extracted, files: files).isEmpty)
    }

    // MARK: Store integration (in-memory Core Data)

    @MainActor
    func testStorePageOpsKeepSortIndexConsistent() async throws {
        let persistence = PersistenceController(inMemory: true)
        let files = FileStorageService(
            root: FileManager.default.temporaryDirectory
                .appendingPathComponent("knowly-phase5-\(UUID().uuidString)"))
        let library = CoreDataLibraryStore(
            persistence: persistence, mediaFiles: files)
        let store = NotebookStore(store: library, files: files)
        await store.load()
        let notebook = await store.createNotebook(
            title: "Ops", subject: "General", color: "#6d8cff",
            emoji: "📓", template: .lined, width: 794, height: 1123)
        let first = try XCTUnwrap(
            store.pages(notebookID: notebook.id).first)
        let secondPage = await store.addPage(
            notebookID: notebook.id, afterPageID: first.id)
        let second = try XCTUnwrap(secondPage)
        let thirdPage = await store.addPage(
            notebookID: notebook.id, afterPageID: second.id)
        let third = try XCTUnwrap(thirdPage)
        XCTAssertEqual(store.pages(notebookID: notebook.id).map(\.id),
                       [first.id, second.id, third.id])
        // Insert after first, duplicate, move, delete.
        let insertedPage = await store.addPage(
            notebookID: notebook.id, afterPageID: first.id)
        let inserted = try XCTUnwrap(insertedPage)
        XCTAssertEqual(store.pages(notebookID: notebook.id).map(\.id),
                       [first.id, inserted.id, second.id, third.id])
        let duplicatePage = await store.duplicatePage(
            notebookID: notebook.id, pageID: second.id)
        let duplicate = try XCTUnwrap(duplicatePage)
        await store.movePage(notebookID: notebook.id,
                             pageID: third.id, offset: -1)
        await store.deletePage(notebookID: notebook.id,
                               pageID: inserted.id)
        let pages = store.pages(notebookID: notebook.id)
        XCTAssertEqual(pages.map(\.sortIndex),
                       Array(0..<pages.count))
        XCTAssertEqual(Set(pages.map(\.id)),
                       [first.id, second.id, duplicate.id, third.id])
        XCTAssertEqual(store.notebook(id: notebook.id)?.pageIds,
                       pages.map(\.id))
        // Reload from Core Data: order survives.
        let reloaded = NotebookStore(store: library, files: files)
        await reloaded.load()
        let reloadedPages = await reloaded.openNotebook(id: notebook.id)
        XCTAssertEqual(reloadedPages.map(\.id), pages.map(\.id))
        XCTAssertEqual(reloadedPages.map(\.sortIndex),
                       Array(0..<pages.count))
        // Bundle export -> import round-trip through the store.
        let exportedData = await store.exportBundleData(
            notebookID: notebook.id)
        let bundleData = try XCTUnwrap(exportedData)
        let importedNotebook = await store.importBundleData(bundleData)
        let imported = try XCTUnwrap(importedNotebook)
        XCTAssertEqual(store.pages(notebookID: imported.id).count,
                       pages.count)
        XCTAssertTrue(imported.title.hasSuffix("(imported)"))
    }

    @MainActor
    func testPdfImportCreatesAnnotatedPages() async throws {
        // Minimal one-page PDF generated with PDFKit-free raw syntax.
        let pdf = """
        %PDF-1.4
        1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
        2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj
        3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj
        4 0 obj<</Length 44>>stream
        BT /F1 24 Tf 72 720 Td (Osmosis notes) Tj ET
        endstream endobj
        5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj
        trailer<</Root 1 0 R>>
        %%EOF
        """
        let files = FileStorageService(
            root: FileManager.default.temporaryDirectory
                .appendingPathComponent("knowly-phase5-\(UUID().uuidString)"))
        let result = try NotebookPDFImporter.importPDF(
            data: Data(pdf.utf8), notebookId: "nb-pdf", sectionId: nil,
            now: now, files: files)
        XCTAssertEqual(result.pages.count, 1)
        XCTAssertEqual(result.pages[0].template, .blank)
        XCTAssertEqual(result.pages[0].width, 612)
        XCTAssertEqual(result.pages[0].height, 792)
        let background = try XCTUnwrap(result.pages[0].background)
        XCTAssertTrue(NotebookMedia.isRef(background))
        XCTAssertTrue(result.pages[0].searchText.contains("Osmosis"))
        XCTAssertNotNil(NotebookPDFImporter.sourceURL(
            notebookId: "nb-pdf", files: files))
    }
}
