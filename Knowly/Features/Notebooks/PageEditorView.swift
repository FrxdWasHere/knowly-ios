import PhotosUI
import SwiftUI
import UIKit

/// Notebook page editor (UI draft 2.12): compact top bar with
/// undo/redo, canvas with one-finger drawing (finger or stylus force),
/// two-finger pinch/pan, colour/width context row, bottom tool dock.
/// Ink is the custom triple renderer — PencilKit is not the source of
/// truth. Typed text/sticky elements are the accessible path; the
/// Objects list names every element on the page.
enum NotebookTool: String, CaseIterable {
    case pen, pencil, highlighter, eraser, select, shape, text, sticky,
         tape, pan
    var label: String { rawValue.capitalized }
    var systemImage: String {
        switch self {
        case .pen: return "pencil.tip"
        case .pencil: return "pencil"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .select: return "cursorarrow.and.square.on.square.dashed"
        case .shape: return "square.on.circle"
        case .text: return "textformat"
        case .sticky: return "note.text"
        case .tape: return "bandage"
        case .pan: return "hand.draw"
        }
    }
    var strokeTool: StrokeTool? {
        switch self {
        case .pen: return .pen
        case .pencil: return .pencil
        case .highlighter: return .highlighter
        default: return nil
        }
    }
}

struct PageEditorView: View {
    @EnvironmentObject private var notebooks: NotebookStore
    let notebookID: String
    @State var pageID: String

    @State private var page: NotePageModel?
    @State private var tool: NotebookTool = .pen
    @State private var inkColor = "#1f2937"
    @State private var highlighterColor = "#fde68a"
    @State private var strokeWidth = 5.0
    @State private var shapeKind: ShapeKind = .rect
    @State private var selectedID: String?
    @State private var undoStack = UndoStack<[NoteElementModel]>()
    @State private var livePoints: [Double] = []
    @State private var dragStart: CGPoint?
    @State private var dragElementStart: NoteElementModel?
    @State private var resizeStart: NoteElementModel?
    @State private var resizeStartElements: [NoteElementModel]?
    @State private var erasedThisGesture = false
    @State private var zoom: CGFloat = 1
    @State private var panOffset: CGSize = .zero
    @State private var saveTask: Task<Void, Never>?
    @State private var editingElement: NoteElementModel?
    @State private var showingPaper = false
    @State private var showingObjects = false
    @State private var showingRecorder = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @StateObject private var player = NotebookAudioPlayer()

    private var notebook: NotebookModel? { notebooks.notebook(id: notebookID) }
    private var pages: [NotePageModel] { notebooks.pages(notebookID: notebookID) }
    private var pageIndex: Int {
        pages.firstIndex { $0.id == pageID } ?? 0
    }

    var body: some View {
        Group {
            if let page {
                editor(page: page)
            } else {
                ProgressView("Loading page…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(K.paper.color.ignoresSafeArea())
        .navigationTitle(notebook?.title ?? "Notebook")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(K.paper.color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar { toolbarContent }
        .task {
            _ = await notebooks.openNotebook(id: notebookID)
            page = notebooks.page(notebookID: notebookID, pageID: pageID)
        }
        .sheet(item: $editingElement) { element in
            ElementEditorSheet(
                element: element, files: notebooks.files,
                onSave: { applyEdited($0) },
                onDelete: { deleteElement(id: element.id) },
                onDuplicate: { duplicateElement(id: element.id) },
                onMoveZ: { moveElementZ(id: element.id, offset: $0) })
        }
        .sheet(isPresented: $showingPaper) {
            if let page {
                PaperSheet(page: page) { updated in
                    self.page = updated
                    scheduleSave()
                }
            }
        }
        .sheet(isPresented: $showingObjects) {
            objectsSheet
        }
        .sheet(isPresented: $showingRecorder) {
            RecorderSheet { data, durationMs, waveform in
                insertAudio(data: data, durationMs: durationMs,
                            waveform: waveform)
            }
        }
        .photosPicker(isPresented: $showingPhotoPicker,
                      selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(
                    type: Data.self) {
                    insertImage(data: data)
                }
                photoItem = nil
            }
        }
        .alert("Notebook", isPresented: Binding(
            get: { player.errorMessage != nil },
            set: { if !$0 { player.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.errorMessage ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Button {
                undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!undoStack.canUndo)
            .accessibilityLabel("Undo")
            Button {
                redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .disabled(!undoStack.canRedo)
            .accessibilityLabel("Redo")
            Menu {
                Button("Paper…", systemImage: "doc") { showingPaper = true }
                Button("Objects on page…", systemImage: "list.bullet") {
                    showingObjects = true
                }
                Button("Reset zoom", systemImage: "arrow.up.left.and.arrow.down.right") {
                    zoom = 1
                    panOffset = .zero
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Page options")
        }
    }

    private func editor(page: NotePageModel) -> some View {
        VStack(spacing: 0) {
            pageBar(page: page)
            GeometryReader { geometry in
                let baseScale = min(geometry.size.width / page.width,
                                    geometry.size.height / page.height)
                let scale = baseScale * zoom
                let pageSize = CGSize(width: page.width * scale,
                                      height: page.height * scale)
                ZStack {
                    NotebookPageCanvas(
                        page: page, files: notebooks.files,
                        liveStroke: livePoints.isEmpty ? nil : (
                            tool: tool.strokeTool ?? .pen,
                            points: livePoints,
                            color: tool == .highlighter
                                ? highlighterColor : inkColor,
                            width: tool == .highlighter
                                ? strokeWidth * 5 : strokeWidth,
                            opacity: tool == .highlighter ? 0.65
                                : tool == .pencil ? 0.85 : 1),
                        selectedElementID: selectedID)
                        .frame(width: pageSize.width, height: pageSize.height)
                    CanvasTouchView(
                        onTouch: { phase, samples in
                            handleTouch(phase: phase, samples: samples,
                                        scale: scale)
                        },
                        onPinch: { ratio, translation in
                            zoom = min(4, max(0.5, zoom * ratio))
                            panOffset.width += translation.x
                            panOffset.height += translation.y
                        })
                        .frame(width: pageSize.width, height: pageSize.height)
                        .accessibilityIdentifier("notebook.editor.canvas")
                    // Buttons/handles sit above the touch surface.
                    audioButtons(page: page, scale: scale)
                        .frame(width: pageSize.width, height: pageSize.height)
                    if let selectedID,
                       let element = page.elements.first(
                           where: { $0.id == selectedID }),
                       element.type != "stroke" {
                        resizeHandle(element: element, scale: scale)
                            .frame(width: pageSize.width,
                                   height: pageSize.height)
                    }
                }
                .frame(width: pageSize.width, height: pageSize.height)
                .offset(x: (geometry.size.width - pageSize.width) / 2
                            + panOffset.width,
                        y: (geometry.size.height - pageSize.height) / 2
                            + panOffset.height)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(
                    "Notebook page \(pageIndex + 1). Draw with your finger. "
                    + "Typed text and sticky notes are the accessible path; "
                    + "use Objects on page to list elements.")
            }
            .clipped()
            contextRow
            toolDock
        }
    }

    private func pageBar(page: NotePageModel) -> some View {
        HStack(spacing: 12) {
            Button {
                goToPage(offset: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(pageIndex == 0)
            .accessibilityLabel("Previous page")
            MonoCount(text: "Page \(pageIndex + 1) of \(max(pages.count, 1))")
            Button {
                goToPage(offset: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(pageIndex >= pages.count - 1)
            .accessibilityLabel("Next page")
            Spacer()
            if let notebook, notebook.bookmarkedPageIds.contains(page.id) {
                Label("Bookmarked", systemImage: "bookmark.fill")
                    .font(.footnote)
                    .foregroundStyle(K.coralInk.color)
            }
            Text(page.paperMode == .dark ? "Dark paper" : "Light paper")
                .font(.footnote)
                .foregroundStyle(K.mutedInk.color)
        }
        .padding(.horizontal, 8)
    }

    private var contextRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if tool == .shape {
                    ForEach(ShapeKind.allCases, id: \.self) { kind in
                        Button(kind.rawValue.capitalized) {
                            shapeKind = kind
                        }
                        .font(.footnote.weight(
                            shapeKind == kind ? .bold : .regular))
                        .foregroundStyle(shapeKind == kind
                            ? K.coralInk.color : K.ink.color)
                        .frame(minHeight: 44)
                        .accessibilityLabel(
                            "\(kind.rawValue) shape\(shapeKind == kind ? ", selected" : "")")
                    }
                }
                let palette = tool == .highlighter
                    ? NotebookConstants.highlighterColors
                    : NotebookConstants.penColors
                ForEach(palette, id: \.self) { hex in
                    let selected = tool == .highlighter
                        ? highlighterColor == hex : inkColor == hex
                    Button {
                        if tool == .highlighter {
                            highlighterColor = hex
                        } else {
                            inkColor = hex
                        }
                    } label: {
                        Circle()
                            .fill(Color(UIColor(hex: hex)))
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(
                                selected ? K.coralInk.color
                                    : K.hairlineStrong.color,
                                lineWidth: selected ? 3 : 1))
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Colour \(hex)\(selected ? ", selected" : "")")
                }
                HStack(spacing: 4) {
                    Text("Width").font(.footnote)
                        .foregroundStyle(K.mutedInk.color)
                    Slider(value: $strokeWidth, in: 1...16, step: 1)
                        .frame(width: 110)
                        .accessibilityLabel("Stroke width")
                    MonoCount(text: "\(Int(strokeWidth))")
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 52)
    }

    private var toolDock: some View {
        HStack(spacing: 2) {
            ForEach([NotebookTool.pen, .pencil, .highlighter, .eraser,
                     .select, .shape, .pan], id: \.self) { candidate in
                Button {
                    tool = candidate
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: candidate.systemImage)
                        Text(candidate.label).font(.caption2)
                    }
                    .frame(minWidth: 48, minHeight: 52)
                    .foregroundStyle(tool == candidate
                        ? K.coralInk.color : K.ink.color)
                }
                .accessibilityLabel(
                    "\(candidate.label)\(tool == candidate ? ", selected" : "")")
                .accessibilityIdentifier("notebook.tool.\(candidate.rawValue)")
            }
            Menu {
                Button("Text", systemImage: "textformat") { tool = .text }
                Button("Sticky note", systemImage: "note.text") {
                    tool = .sticky
                }
                Button("Study tape", systemImage: "bandage") { tool = .tape }
                Button("Image…", systemImage: "photo") {
                    showingPhotoPicker = true
                }
                Button("Record audio…", systemImage: "mic") {
                    showingRecorder = true
                }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "plus.square")
                    Text("Insert").font(.caption2)
                }
                .frame(minWidth: 48, minHeight: 52)
                .foregroundStyle(K.ink.color)
            }
            .accessibilityLabel("Insert element")
        }
        .padding(.horizontal, 4)
        .background(K.paper.color)
        .overlay(alignment: .top) {
            Rectangle().fill(K.hairline.color).frame(height: 1)
        }
    }

    private func audioButtons(page: NotePageModel, scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(page.elements.filter { $0.type == "audio" }) { element in
                Button {
                    player.toggle(elementID: element.id, src: element.src,
                                  files: notebooks.files)
                } label: {
                    Image(systemName: player.playingElementID == element.id
                          ? "pause.circle.fill" : "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(K.coralInk.color)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .offset(x: element.bounds.x * scale,
                        y: element.bounds.y * scale)
                .accessibilityLabel(
                    "\(player.playingElementID == element.id ? "Pause" : "Play") "
                    + element.accessibilityName)
            }
        }
    }

    private func resizeHandle(element: NoteElementModel,
                              scale: CGFloat) -> some View {
        let b = element.bounds
        return ZStack(alignment: .topLeading) {
            Circle()
                .fill(K.coralInk.color)
                .frame(width: 22, height: 22)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                .offset(x: (b.x + b.width) * scale - 11,
                        y: (b.y + b.height) * scale - 11)
                .gesture(DragGesture()
                    .onChanged { value in
                        if resizeStart == nil {
                            resizeStart = element
                            resizeStartElements = page?.elements
                        }
                        resizeSelected(
                            dx: value.translation.width / scale,
                            dy: value.translation.height / scale,
                            start: resizeStart ?? element)
                    }
                    .onEnded { _ in
                        if let resizeStartElements {
                            undoStack.record(resizeStartElements)
                        }
                        resizeStart = nil
                        resizeStartElements = nil
                        scheduleSave()
                    })
                .accessibilityLabel("Resize selected element")
        }
    }

    private var objectsSheet: some View {
        NavigationStack {
            List {
                if let page {
                    ForEach(Array(page.elements.enumerated()),
                            id: \.element.id) { index, element in
                        Button {
                            selectedID = element.id
                            tool = .select
                            showingObjects = false
                        } label: {
                            HStack {
                                Text("\(index + 1). \(element.accessibilityName)")
                                    .foregroundStyle(K.ink.color)
                                Spacer()
                                Text(element.type)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(K.mutedInk.color)
                            }
                            .frame(minHeight: 44)
                        }
                        .swipeActions {
                            Button("Edit") { editingElement = element }
                            Button("Delete", role: .destructive) {
                                deleteElement(id: element.id)
                            }
                        }
                    }
                    if page.elements.isEmpty {
                        Text("No elements yet. Draw with your finger, or insert text, a sticky note, tape, an image or audio.")
                            .foregroundStyle(K.mutedInk.color)
                    }
                }
            }
            .navigationTitle("Objects on page")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { showingObjects = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Touch handling

    private func handleTouch(phase: CanvasTouchPhase,
                             samples: [CanvasTouchSample], scale: CGFloat) {
        guard var page, let first = samples.first else { return }
        let point = CGPoint(x: first.location.x / scale,
                            y: first.location.y / scale)
        switch tool {
        case .pen, .pencil, .highlighter:
            guard let strokeTool = tool.strokeTool else { return }
            switch phase {
            case .began, .moved:
                for sample in samples {
                    let p = CGPoint(x: sample.location.x / scale,
                                    y: sample.location.y / scale)
                    let pressure: Double
                    if sample.force > 0 {
                        pressure = min(1, max(0.05, sample.force))
                    } else if livePoints.count >= 3 {
                        let distance = hypot(
                            p.x - livePoints[livePoints.count - 3],
                            p.y - livePoints[livePoints.count - 2])
                        pressure = StrokeGeometry.simulatedPressure(
                            distance: distance, tool: strokeTool)
                    } else {
                        pressure = 0.6
                    }
                    livePoints.append(contentsOf: [p.x, p.y, pressure])
                }
            case .ended:
                let simplified = StrokeGeometry.simplify(points: livePoints)
                livePoints = []
                guard simplified.count >= 6 else { return }
                commit { elements in
                    elements.append(.stroke(
                        tool: strokeTool, points: simplified,
                        color: tool == .highlighter
                            ? highlighterColor : inkColor,
                        width: tool == .highlighter
                            ? strokeWidth * 5 : strokeWidth,
                        opacity: tool == .highlighter ? 0.65
                            : tool == .pencil ? 0.85 : 1))
                }
            case .cancelled:
                livePoints = []
            }
        case .eraser:
            switch phase {
            case .began:
                erasedThisGesture = false
                erase(at: point)
            case .moved:
                erase(at: point)
            case .ended, .cancelled:
                if erasedThisGesture { scheduleSave() }
                erasedThisGesture = false
            }
        case .select:
            switch phase {
            case .began:
                if let hit = hitElement(at: point, in: page) {
                    selectedID = hit.id
                    dragStart = point
                    dragElementStart = hit
                    if hit.type == "tape" {
                        // Tap tape to reveal/hide (study behaviour).
                        var elements = page.elements
                        if let index = elements.firstIndex(
                            where: { $0.id == hit.id }) {
                            undoStack.record(elements)
                            elements[index].set(
                                "revealed", .bool(!hit.revealed))
                            page.setElements(elements)
                            self.page = page
                            scheduleSave()
                        }
                    }
                } else {
                    selectedID = nil
                    dragStart = nil
                    dragElementStart = nil
                }
            case .moved:
                guard let dragStart, let start = dragElementStart
                else { return }
                moveElement(id: start.id, from: start,
                            dx: point.x - dragStart.x,
                            dy: point.y - dragStart.y, recordUndo: false)
            case .ended:
                if let start = dragElementStart,
                   let freshPage = self.page,
                   let current = freshPage.elements.first(
                       where: { $0.id == start.id }),
                   current != start {
                    // Undo snapshot is the pre-drag element list.
                    var elements = freshPage.elements
                    if let index = elements.firstIndex(
                        where: { $0.id == start.id }) {
                        elements[index] = start
                    }
                    undoStack.record(elements)
                    scheduleSave()
                }
                dragStart = nil
                dragElementStart = nil
            case .cancelled:
                dragStart = nil
                dragElementStart = nil
            }
        case .shape:
            switch phase {
            case .began:
                dragStart = point
            case .moved:
                guard let dragStart else { return }
                livePoints = [dragStart.x, dragStart.y, 0.6,
                              point.x, point.y, 0.6]
            case .ended:
                guard let dragStart else { return }
                livePoints = []
                self.dragStart = nil
                let width = point.x - dragStart.x
                let height = point.y - dragStart.y
                let signed = shapeKind == .line || shapeKind == .arrow
                commit { elements in
                    elements.append(.shape(
                        kind: shapeKind,
                        x: signed ? dragStart.x : min(dragStart.x, point.x),
                        y: signed ? dragStart.y : min(dragStart.y, point.y),
                        width: signed ? width : max(24, abs(width)),
                        height: signed ? height : max(24, abs(height)),
                        stroke: inkColor))
                }
            case .cancelled:
                livePoints = []
                dragStart = nil
            }
        case .text, .sticky, .tape:
            guard phase == .began else { return }
            let element: NoteElementModel
            switch tool {
            case .text: element = .text(x: point.x, y: point.y,
                                        color: inkColor)
            case .sticky: element = .sticky(x: point.x, y: point.y)
            default: element = .tape(x: point.x, y: point.y)
            }
            commit { $0.append(element) }
            selectedID = element.id
            editingElement = element
            tool = .select
        case .pan:
            switch phase {
            case .began:
                dragStart = first.location
            case .moved:
                guard let dragStart else { return }
                panOffset.width += first.location.x - dragStart.x
                panOffset.height += first.location.y - dragStart.y
                self.dragStart = first.location
            case .ended, .cancelled:
                dragStart = nil
            }
        }
        _ = page
    }

    private func hitElement(at point: CGPoint,
                            in page: NotePageModel) -> NoteElementModel? {
        // Reverse array order = topmost first. Highlighter paints under
        // everything but keeps its array position for hit-testing
        // (documented web ambiguity, Phase 0 doc 02 section 6.3).
        page.elements.reversed().first {
            $0.hitTest(px: point.x, py: point.y)
        }
    }

    private func erase(at point: CGPoint) {
        guard var page, let hit = hitElement(at: point, in: page)
        else { return }
        if !erasedThisGesture {
            undoStack.record(page.elements)
            erasedThisGesture = true
        }
        page.setElements(page.elements.filter { $0.id != hit.id })
        if selectedID == hit.id { selectedID = nil }
        self.page = page
    }

    // MARK: Element mutations

    private func commit(_ mutate: (inout [NoteElementModel]) -> Void) {
        guard var page else { return }
        undoStack.record(page.elements)
        var elements = page.elements
        mutate(&elements)
        page.setElements(elements)
        self.page = page
        scheduleSave()
    }

    private func applyEdited(_ element: NoteElementModel) {
        commit { elements in
            if let index = elements.firstIndex(
                where: { $0.id == element.id }) {
                elements[index] = element
            }
        }
        selectedID = element.id
    }

    private func deleteElement(id: String) {
        commit { $0.removeAll { $0.id == id } }
        if selectedID == id { selectedID = nil }
    }

    private func duplicateElement(id: String) {
        guard let source = page?.elements.first(where: { $0.id == id })
        else { return }
        var copy = source
        copy.set("id", .string(NotebookIDs.new("el")))
        if copy.type != "stroke" {
            copy.set("x", .number(copy.x + 24))
            copy.set("y", .number(copy.y + 24))
        } else {
            var points = copy.points
            for index in points.indices where index % 3 != 2 {
                points[index] += 24
            }
            copy.set("points", .array(points.map(JSONValue.number)))
        }
        commit { $0.append(copy) }
        selectedID = copy.id
    }

    private func moveElementZ(id: String, offset: Int) {
        commit { elements in
            guard let from = elements.firstIndex(where: { $0.id == id })
            else { return }
            let to = from + offset
            guard elements.indices.contains(to) else { return }
            elements.swapAt(from, to)
        }
    }

    private func moveElement(id: String, from start: NoteElementModel,
                             dx: Double, dy: Double, recordUndo: Bool) {
        guard var page else { return }
        var elements = page.elements
        guard let index = elements.firstIndex(where: { $0.id == id })
        else { return }
        var moved = start
        if moved.type == "stroke" {
            var points = moved.points
            for i in points.indices {
                if i % 3 == 0 { points[i] += dx }
                if i % 3 == 1 { points[i] += dy }
            }
            moved.set("points", .array(points.map(JSONValue.number)))
        } else {
            moved.set("x", .number(start.x + dx))
            moved.set("y", .number(start.y + dy))
        }
        elements[index] = moved
        page.setElements(elements)
        self.page = page
    }

    private func resizeSelected(dx: Double, dy: Double,
                                start: NoteElementModel) {
        guard var page else { return }
        var elements = page.elements
        guard let index = elements.firstIndex(where: { $0.id == start.id })
        else { return }
        var resized = elements[index]
        let signX = start.width < 0 ? -1.0 : 1.0
        let signY = start.height < 0 ? -1.0 : 1.0
        resized.set("width", .number(
            signX * max(24, abs(start.width) + dx * signX)))
        resized.set("height", .number(
            signY * max(24, abs(start.height) + dy * signY)))
        elements[index] = resized
        page.setElements(elements)
        self.page = page
    }

    private func insertImage(data: Data) {
        guard let page,
              let prepared = NotebookMedia.prepareInsertedImage(data),
              let ref = try? NotebookMedia.store(
                  data: prepared.data, mimeType: prepared.mimeType,
                  files: notebooks.files) else {
            notebooks.errorMessage = "That image couldn't be added."
            return
        }
        let width = min(420, prepared.width)
        let height = prepared.width > 0
            ? width * prepared.height / prepared.width : 300
        let element = NoteElementModel.image(
            x: max(24, (page.width - width) / 2), y: 160,
            width: width, height: height, src: ref)
        commit { $0.append(element) }
        selectedID = element.id
        tool = .select
    }

    private func insertAudio(data: Data, durationMs: Double,
                             waveform: [Double]) {
        guard let page,
              let ref = try? NotebookMedia.store(
                  data: data, mimeType: "audio/mp4",
                  files: notebooks.files) else {
            notebooks.errorMessage = "That recording couldn't be saved."
            return
        }
        let element = NoteElementModel.audio(
            x: max(24, (page.width - 340) / 2), y: 220, src: ref,
            label: "Recording", durationMs: durationMs, waveform: waveform)
        commit { $0.append(element) }
        selectedID = element.id
        editingElement = element
        tool = .select
    }

    private func undo() {
        guard var page,
              let previous = undoStack.undo(current: page.elements)
        else { return }
        page.setElements(previous)
        self.page = page
        selectedID = nil
        scheduleSave()
    }

    private func redo() {
        guard var page,
              let next = undoStack.redo(current: page.elements)
        else { return }
        page.setElements(next)
        self.page = page
        selectedID = nil
        scheduleSave()
    }

    private func goToPage(offset: Int) {
        let target = pageIndex + offset
        guard pages.indices.contains(target) else { return }
        saveTask?.cancel()
        if let page {
            Task { await notebooks.savePage(page) }
        }
        pageID = pages[target].id
        page = pages[target]
        undoStack = UndoStack()
        selectedID = nil
        livePoints = []
        zoom = 1
        panOffset = .zero
    }

    /// Debounced autosave: one atomic meta+pages write per pause.
    private func scheduleSave() {
        saveTask?.cancel()
        guard let page else { return }
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await notebooks.savePage(page)
        }
    }
}

// MARK: - Touch input (coalesced touches + stylus force + pinch)

enum CanvasTouchPhase { case began, moved, ended, cancelled }

struct CanvasTouchSample {
    var location: CGPoint
    /// Normalized force 0-1; 0 for finger touches without force.
    var force: Double
}

struct CanvasTouchView: UIViewRepresentable {
    var onTouch: (CanvasTouchPhase, [CanvasTouchSample]) -> Void
    var onPinch: (CGFloat, CGPoint) -> Void

    func makeUIView(context: Context) -> TouchCaptureView {
        let view = TouchCaptureView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.onTouch = onTouch
        view.onPinch = onPinch
        return view
    }

    func updateUIView(_ view: TouchCaptureView, context: Context) {
        view.onTouch = onTouch
        view.onPinch = onPinch
    }
}

final class TouchCaptureView: UIView {
    var onTouch: ((CanvasTouchPhase, [CanvasTouchSample]) -> Void)?
    var onPinch: ((CGFloat, CGPoint) -> Void)?
    private var pinchDistance: CGFloat?
    private var pinchMidpoint: CGPoint?

    private func samples(for touch: UITouch,
                         event: UIEvent?) -> [CanvasTouchSample] {
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        return coalesced.map { sample in
            CanvasTouchSample(
                location: sample.location(in: self),
                force: sample.maximumPossibleForce > 0
                    ? Double(sample.force / sample.maximumPossibleForce)
                    : 0)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>,
                               with event: UIEvent?) {
        if (event?.allTouches?.count ?? touches.count) >= 2 {
            beginPinch(event: event)
            onTouch?(.cancelled, [])
            return
        }
        guard let touch = touches.first else { return }
        onTouch?(.began, samples(for: touch, event: event))
    }

    override func touchesMoved(_ touches: Set<UITouch>,
                               with event: UIEvent?) {
        if (event?.allTouches?.count ?? 0) >= 2 {
            updatePinch(event: event)
            return
        }
        guard let touch = touches.first else { return }
        onTouch?(.moved, samples(for: touch, event: event))
    }

    override func touchesEnded(_ touches: Set<UITouch>,
                               with event: UIEvent?) {
        pinchDistance = nil
        pinchMidpoint = nil
        guard let touch = touches.first else { return }
        onTouch?(.ended, samples(for: touch, event: event))
    }

    override func touchesCancelled(_ touches: Set<UITouch>,
                                   with event: UIEvent?) {
        pinchDistance = nil
        pinchMidpoint = nil
        onTouch?(.cancelled, [])
    }

    private func twoTouchGeometry(event: UIEvent?)
        -> (distance: CGFloat, midpoint: CGPoint)? {
        guard let touches = event?.allTouches, touches.count >= 2
        else { return nil }
        let points = touches.prefix(2).map { $0.location(in: self) }
        let distance = hypot(points[0].x - points[1].x,
                             points[0].y - points[1].y)
        let midpoint = CGPoint(x: (points[0].x + points[1].x) / 2,
                               y: (points[0].y + points[1].y) / 2)
        return (distance, midpoint)
    }

    private func beginPinch(event: UIEvent?) {
        guard let geometry = twoTouchGeometry(event: event) else { return }
        pinchDistance = geometry.distance
        pinchMidpoint = geometry.midpoint
    }

    private func updatePinch(event: UIEvent?) {
        guard let geometry = twoTouchGeometry(event: event) else { return }
        if let pinchDistance, pinchDistance > 0, let pinchMidpoint {
            onPinch?(
                geometry.distance / pinchDistance,
                CGPoint(x: geometry.midpoint.x - pinchMidpoint.x,
                        y: geometry.midpoint.y - pinchMidpoint.y))
        }
        pinchDistance = geometry.distance
        pinchMidpoint = geometry.midpoint
    }
}

// MARK: - Element editor (all 7 variants editable)

struct ElementEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var element: NoteElementModel
    let files: FileStorageService
    var onSave: (NoteElementModel) -> Void
    var onDelete: () -> Void
    var onDuplicate: () -> Void
    var onMoveZ: (Int) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(element.accessibilityName) {
                    fields
                }
                Section("Arrange") {
                    Button("Bring forward") { onMoveZ(1) }
                    Button("Send backward") { onMoveZ(-1) }
                    Button("Duplicate") {
                        onDuplicate()
                        dismiss()
                    }
                    Button("Delete element", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit element")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(element)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var fields: some View {
        switch element.type {
        case "stroke":
            Picker("Tool", selection: binding(
                get: { element.tool.rawValue },
                set: { element.set("tool", .string($0)) })) {
                ForEach(StrokeTool.allCases, id: \.self) { tool in
                    Text(tool.rawValue.capitalized).tag(tool.rawValue)
                }
            }
            colorPicker(label: "Colour", key: "color",
                        palette: NotebookConstants.penColors
                            + NotebookConstants.highlighterColors)
            slider(label: "Width", value: element.width, range: 1...40) {
                element.set("width", .number($0))
            }
            slider(label: "Opacity", value: element.opacity,
                   range: 0.1...1) {
                element.set("opacity", .number($0))
            }
            Text("\(element.points.count / 3) points · pressure preserved")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        case "text":
            TextEditor(text: binding(
                get: { element.text },
                set: { element.set("text", .string($0)) }))
                .frame(minHeight: 90)
                .accessibilityLabel("Text content")
            slider(label: "Font size", value: element.fontSize,
                   range: 10...64) {
                element.set("fontSize", .number($0))
            }
            Toggle("Bold", isOn: binding(
                get: { element.bold },
                set: { element.set("bold", $0 ? .bool(true) : nil) }))
            Toggle("Italic", isOn: binding(
                get: { element.italic },
                set: { element.set("italic", $0 ? .bool(true) : nil) }))
            Picker("Align", selection: binding(
                get: { element.align },
                set: {
                    element.set("align",
                                $0 == "left" ? nil : .string($0))
                })) {
                Text("Left").tag("left")
                Text("Center").tag("center")
                Text("Right").tag("right")
            }
            colorPicker(label: "Colour", key: "color",
                        palette: NotebookConstants.penColors)
        case "sticky":
            TextEditor(text: binding(
                get: { element.text },
                set: { element.set("text", .string($0)) }))
                .frame(minHeight: 90)
                .accessibilityLabel("Sticky note text")
            colorPicker(label: "Colour", key: "color",
                        palette: NotebookConstants.stickyColors)
        case "tape":
            TextField("Label (the hidden answer)", text: binding(
                get: { element.label },
                set: {
                    element.set("label",
                                $0.isEmpty ? nil : .string($0))
                }))
            Toggle("Revealed", isOn: binding(
                get: { element.revealed },
                set: { element.set("revealed", .bool($0)) }))
            colorPicker(label: "Colour", key: "color",
                        palette: NotebookConstants.tapeColors)
        case "shape":
            Picker("Shape", selection: binding(
                get: { element.shape.rawValue },
                set: { element.set("shape", .string($0)) })) {
                ForEach(ShapeKind.allCases, id: \.self) { kind in
                    Text(kind.rawValue.capitalized).tag(kind.rawValue)
                }
            }
            colorPicker(label: "Stroke", key: "stroke",
                        palette: NotebookConstants.penColors)
            colorPicker(label: "Fill", key: "fill",
                        palette: NotebookConstants.highlighterColors,
                        allowNone: true)
            slider(label: "Stroke width", value: element.strokeWidth,
                   range: 1...16) {
                element.set("strokeWidth", .number($0))
            }
        case "image":
            TextField("Alt text", text: binding(
                get: { element.alt },
                set: {
                    element.set("alt", $0.isEmpty ? nil : .string($0))
                }))
            Text(NotebookMedia.isRef(element.src)
                 ? "Stored as a managed file; exports as a data URL."
                 : "Remote or inline image source.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        case "audio":
            TextField("Label", text: binding(
                get: { element.label },
                set: { element.set("label", .string($0)) }))
            if let duration = AudioRules.durationLabel(element.durationMs) {
                Text("Duration \(duration)")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
            Text("Transcript (typed by you — no automatic transcription)")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
            TextEditor(text: binding(
                get: { element.transcript },
                set: {
                    element.set(
                        "transcript",
                        AudioRules.normalizeTranscript($0)
                            .map(JSONValue.string))
                }))
                .frame(minHeight: 110)
                .accessibilityLabel("Manual transcript")
        default:
            Text("Unknown element type — preserved as-is.")
        }
        if element.type != "stroke" {
            slider(label: "Element width", value: abs(element.width),
                   range: 24...1200) {
                let sign = element.width < 0 ? -1.0 : 1.0
                element.set("width", .number(sign * $0))
            }
            slider(label: "Element height", value: abs(element.height),
                   range: 24...1600) {
                let sign = element.height < 0 ? -1.0 : 1.0
                element.set("height", .number(sign * $0))
            }
        }
    }

    private func binding<Value>(get: @escaping () -> Value,
                                set: @escaping (Value) -> Void)
        -> Binding<Value> {
        Binding(get: get, set: set)
    }

    private func slider(label: String, value: Double,
                        range: ClosedRange<Double>,
                        onChange: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(label)
            Slider(value: binding(get: { value }, set: onChange),
                   in: range)
                .accessibilityLabel(label)
            Text("\(Int(value))").font(.caption.monospaced())
        }
    }

    private func colorPicker(label: String, key: String,
                             palette: [String],
                             allowNone: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if allowNone {
                        Button("None") { element.set(key, nil) }
                            .frame(minHeight: 44)
                    }
                    ForEach(palette, id: \.self) { hex in
                        Button {
                            element.set(key, .string(hex))
                        } label: {
                            Circle()
                                .fill(Color(UIColor(hex: hex)))
                                .frame(width: 30, height: 30)
                                .overlay(Circle().stroke(
                                    element.payload[key]?.stringValue == hex
                                        ? K.coralInk.color
                                        : K.hairlineStrong.color,
                                    lineWidth: 2))
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("\(label) \(hex)")
                    }
                }
            }
        }
    }
}

// MARK: - Paper sheet

struct PaperSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var page: NotePageModel
    var onChange: (NotePageModel) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Template") {
                    LazyVGrid(columns: [GridItem(.flexible()),
                                        GridItem(.flexible()),
                                        GridItem(.flexible()),
                                        GridItem(.flexible())],
                              spacing: 10) {
                        ForEach(PageTemplate.allCases) { template in
                            Button {
                                page.set("template",
                                         .string(template.rawValue))
                                onChange(page)
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: "doc")
                                    Text(template.label).font(.caption)
                                }
                                .frame(minHeight: 52)
                                .foregroundStyle(page.template == template
                                    ? K.coralInk.color : K.ink.color)
                            }
                            .accessibilityLabel(
                                "\(template.label) template\(page.template == template ? ", selected" : "")")
                        }
                    }
                }
                Section("Paper") {
                    Picker("Paper mode", selection: Binding(
                        get: { page.paperMode },
                        set: {
                            page.set("paperMode", .string($0.rawValue))
                            onChange(page)
                        })) {
                        Text("Light").tag(NotePaperMode.light)
                        Text("Dark").tag(NotePaperMode.dark)
                    }
                    .pickerStyle(.segmented)
                    Text("Paper is recorded per page and never follows the app theme. Existing ink is never recoloured.")
                        .font(.footnote).foregroundStyle(K.mutedInk.color)
                    HStack {
                        Text("Pattern strength")
                        Slider(value: Binding(
                            get: { Double(page.templateOpacity) },
                            set: {
                                page.set("templateOpacity",
                                         .number(Double(Int($0))))
                                onChange(page)
                            }), in: 0...100, step: 5)
                            .accessibilityLabel("Pattern strength")
                        Text("\(page.templateOpacity)")
                            .font(.caption.monospaced())
                    }
                }
                Section("Page size") {
                    ForEach(NotebookConstants.pageSizes, id: \.id) { size in
                        Button {
                            page.set("width", .number(size.width))
                            page.set("height", .number(size.height))
                            onChange(page)
                        } label: {
                            HStack {
                                Text(size.label)
                                Spacer()
                                Text("\(Int(size.width))×\(Int(size.height))")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(K.mutedInk.color)
                                if page.width == size.width,
                                   page.height == size.height {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(K.coralInk.color)
                                }
                            }
                            .frame(minHeight: 44)
                        }
                    }
                }
            }
            .navigationTitle("Paper")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Recorder sheet

struct RecorderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = NotebookAudioRecorder()
    var onFinish: (Data, Double, [Double]) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: recorder.isRecording
                      ? "waveform.circle.fill" : "mic.circle")
                    .font(.system(size: 56))
                    .foregroundStyle(K.coralInk.color)
                Text(AudioRules.formatRecordingTime(recorder.elapsedMs))
                    .font(DesignTokens.Typography.mono(28))
                    .accessibilityLabel(
                        "Recording time \(AudioRules.formatRecordingTime(recorder.elapsedMs))")
                ProgressRule(fraction: AudioRules.recordingCapProgress(
                    recorder.elapsedMs))
                Text("Stops automatically at 10:00. Add a typed transcript after recording — Knowly doesn't transcribe for you.")
                    .font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
                    .multilineTextAlignment(.center)
                if let error = recorder.errorMessage {
                    ErrorBanner(message: error)
                }
                if recorder.isRecording {
                    PrimaryButton(title: "Stop and add to page") {
                        recorder.stop()
                    }
                } else {
                    PrimaryButton(title: "Start recording") {
                        recorder.requestPermissionAndStart()
                    }
                }
                SecondaryButton(title: "Cancel") {
                    recorder.cancel()
                    dismiss()
                }
            }
            .padding(20)
            .navigationTitle("Voice note")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .onAppear {
            recorder.onFinish = { data, duration, waveform in
                onFinish(data, duration, waveform)
                dismiss()
            }
        }
        .onDisappear { recorder.cancel() }
    }
}
