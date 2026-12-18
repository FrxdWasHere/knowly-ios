import Foundation

/// Phase 5 notebook domain model — payload-backed, like Phase 3/4 models.
/// The JSON payload is the web wire shape (`src/lib/notes/types.ts`)
/// verbatim, so unknown fields survive import -> export; typed accessors
/// read/write known fields only. Page order is Option A (Fred-approved):
/// explicit `sortIndex` seeded from `pageIds`, `createdAt` historical,
/// bundle export in display order (intentional bug fix vs web, whose
/// bundle `pages[]` is createdAt-ordered and loses reordering).
///
/// Stroke source of truth is the flat `[x, y, pressure]` triples — NOT
/// PencilKit. A custom canvas renders the triples directly, so bundle /
/// backup / cloud round-trips preserve points and pressure exactly
/// (Phase 0 doc 02 section 8 recommendation).

enum PageTemplate: String, CaseIterable, Identifiable {
    case blank, lined, grid, dotted, cornell, checklist, graph, music
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum NotePaperMode: String, CaseIterable {
    case light, dark
    /// NOTE_PAPER_PAIR from web types.ts. Paper is recorded per page and
    /// never follows the live app theme; legacy pages render light.
    var paperHex: String { self == .dark ? "#201e1a" : "#fffefa" }
    var inkHex: String { self == .dark ? "#e7e4de" : "#1f2937" }
}

enum StrokeTool: String, CaseIterable {
    case pen, pencil, highlighter
}

enum ShapeKind: String, CaseIterable {
    case rect, ellipse, line, arrow
}

enum NotebookConstants {
    /// PAGE_SIZES (page-coordinate units, ~CSS px @96dpi).
    struct PageSizeOption: Identifiable {
        let id: String
        let label: String
        let width: Double
        let height: Double
    }
    static let pageSizes: [PageSizeOption] = [
        PageSizeOption(id: "a4", label: "A4", width: 794, height: 1123),
        PageSizeOption(id: "letter", label: "Letter", width: 816, height: 1056),
        PageSizeOption(id: "square", label: "Square", width: 900, height: 900),
        PageSizeOption(id: "wide", label: "Wide", width: 1280, height: 800),
    ]
    static let noteColors = ["#6d8cff", "#35c2a1", "#f2a65a", "#e06c9f",
                             "#9b7bf7", "#e35d6a", "#42a5f5", "#8aa35a"]
    static let penColors = ["#1f2937", "#2563eb", "#dc2626", "#059669",
                            "#7c3aed", "#d97706", "#f8fafc", "#cbd5e1"]
    static let highlighterColors = ["#fde68a", "#bbf7d0", "#bfdbfe",
                                    "#fecdd3", "#e9d5ff"]
    static let stickyColors = ["#fef3a5", "#bbf7d0", "#bfdbfe", "#fecdd3",
                                "#e9d5ff", "#fed7aa"]
    static let tapeColors = ["#f8d477", "#fda4af", "#93c5fd", "#86efac",
                             "#c4b5fd"]
    static let defaultSectionName = "Notes"
    /// Untrusted-bundle limits (Phase 0 follow-up 05 addendum).
    static let maxBundlePages = 2000
    static let maxElementsPerPage = 10000
    static let maxStrokeNumbers = 300000
    static let maxStoredImageDimension = 1600.0

    static func clampTemplateOpacity(_ value: Double?) -> Int {
        guard let value, value.isFinite else { return 100 }
        return min(100, max(0, Int(value.rounded())))
    }

    /// Relative luminance of a #rgb / #rrggbb hex colour, or nil.
    static func hexLuminance(_ hex: String) -> Double? {
        var raw = hex.trimmingCharacters(in: .whitespaces)
        guard raw.hasPrefix("#") else { return nil }
        raw.removeFirst()
        if raw.count == 3 { raw = raw.map { "\($0)\($0)" }.joined() }
        guard raw.count == 6, let value = UInt64(raw, radix: 16) else {
            return nil
        }
        let channels = [16, 8, 0].map { shift -> Double in
            let c = Double((value >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1]
            + 0.0722 * channels[2]
    }

    /// Near-black ink is the only colour nudged on dark paper (web rule).
    static func isDarkHex(_ hex: String) -> Bool {
        guard let luminance = hexLuminance(hex) else { return false }
        return luminance < 0.05
    }
}

enum NotebookIDs {
    /// Web-style id: `pg_<8 base36>_<time base36>`.
    static func new(_ prefix: String, now: Double = Date().timeIntervalSince1970 * 1000) -> String {
        let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        let random = String((0..<8).map { _ in alphabet.randomElement() ?? "0" })
        return "\(prefix)_\(random)_\(String(Int64(now), radix: 36))"
    }
}

// MARK: - Elements (7 variants, all editable)

struct NoteElementModel: Identifiable, Equatable {
    var payload: JSONValue

    var id: String { payload["id"]?.stringValue ?? "" }
    var type: String { payload["type"]?.stringValue ?? "" }
    var x: Double { payload["x"]?.numberValue ?? 0 }
    var y: Double { payload["y"]?.numberValue ?? 0 }
    var width: Double { payload["width"]?.numberValue ?? 0 }
    var height: Double { payload["height"]?.numberValue ?? 0 }
    var color: String { payload["color"]?.stringValue ?? "#1f2937" }
    var text: String { payload["text"]?.stringValue ?? "" }
    var src: String { payload["src"]?.stringValue ?? "" }
    var points: [Double] {
        (payload["points"]?.arrayValue ?? []).compactMap(\.numberValue)
    }
    var tool: StrokeTool {
        StrokeTool(rawValue: payload["tool"]?.stringValue ?? "pen") ?? .pen
    }
    var opacity: Double { payload["opacity"]?.numberValue ?? 1 }
    var fontSize: Double { payload["fontSize"]?.numberValue ?? 18 }
    var bold: Bool { payload["bold"]?.boolValue ?? false }
    var italic: Bool { payload["italic"]?.boolValue ?? false }
    var align: String { payload["align"]?.stringValue ?? "left" }
    var revealed: Bool { payload["revealed"]?.boolValue ?? false }
    var label: String { payload["label"]?.stringValue ?? "" }
    var shape: ShapeKind {
        ShapeKind(rawValue: payload["shape"]?.stringValue ?? "rect") ?? .rect
    }
    var strokeColor: String { payload["stroke"]?.stringValue ?? "#1f2937" }
    var fillColor: String? { payload["fill"]?.stringValue }
    var strokeWidth: Double { payload["strokeWidth"]?.numberValue ?? 2 }
    var alt: String { payload["alt"]?.stringValue ?? "" }
    var durationMs: Double? { payload["durationMs"]?.numberValue }
    var waveform: [Double] {
        (payload["waveform"]?.arrayValue ?? []).compactMap(\.numberValue)
    }
    var transcript: String { payload["transcript"]?.stringValue ?? "" }

    mutating func set(_ key: String, _ value: JSONValue?) {
        payload.set(key, value)
    }

    /// Human name for accessibility / Objects list.
    var accessibilityName: String {
        switch type {
        case "stroke": return "\(tool.rawValue.capitalized) stroke"
        case "text": return "Text: \(text.prefix(60))"
        case "sticky": return "Sticky note: \(text.prefix(60))"
        case "tape": return label.isEmpty ? "Study tape" : "Study tape: \(label)"
        case "shape": return "\(shape.rawValue.capitalized) shape"
        case "image": return alt.isEmpty ? "Image" : "Image: \(alt)"
        case "audio":
            return "Audio: \(label.isEmpty ? "Recording" : label)"
        default: return type
        }
    }

    /// Bounds with negative width/height normalized (line/arrow direction).
    var bounds: (x: Double, y: Double, width: Double, height: Double) {
        if type == "stroke" {
            let pts = points
            guard pts.count >= 2 else { return (0, 0, 0, 0) }
            var minX = Double.infinity, minY = Double.infinity
            var maxX = -Double.infinity, maxY = -Double.infinity
            var index = 0
            while index + 1 < pts.count {
                minX = min(minX, pts[index]); maxX = max(maxX, pts[index])
                minY = min(minY, pts[index + 1]); maxY = max(maxY, pts[index + 1])
                index += 3
            }
            return (minX, minY, maxX - minX, maxY - minY)
        }
        return (width < 0 ? x + width : x, height < 0 ? y + height : y,
                abs(width), abs(height))
    }

    /// Web hit rule: stroke segment distance <= tolerance + width/2.
    func hitTest(px: Double, py: Double, tolerance: Double = 10) -> Bool {
        if type == "stroke" {
            let pts = points
            guard pts.count >= 6 else { return false }
            var index = 0
            while index + 4 < pts.count {
                let distance = Self.distanceToSegment(
                    px, py, pts[index], pts[index + 1],
                    pts[index + 3], pts[index + 4])
                if distance <= tolerance + width / 2 { return true }
                index += 3
            }
            return false
        }
        let b = bounds
        return px >= b.x - tolerance && px <= b.x + b.width + tolerance
            && py >= b.y - tolerance && py <= b.y + b.height + tolerance
    }

    static func distanceToSegment(_ px: Double, _ py: Double,
                                  _ x1: Double, _ y1: Double,
                                  _ x2: Double, _ y2: Double) -> Double {
        let dx = x2 - x1, dy = y2 - y1
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else {
            return hypot(px - x1, py - y1)
        }
        let t = max(0, min(1, ((px - x1) * dx + (py - y1) * dy) / lengthSquared))
        return hypot(px - (x1 + t * dx), py - (y1 + t * dy))
    }

    // MARK: Constructors (editor defaults match web sanitize defaults)

    static func stroke(tool: StrokeTool, points: [Double], color: String,
                       width: Double, opacity: Double) -> NoteElementModel {
        NoteElementModel(payload: .object([
            "id": .string(NotebookIDs.new("el")), "type": .string("stroke"),
            "tool": .string(tool.rawValue),
            "points": .array(points.map(JSONValue.number)),
            "color": .string(color), "width": .number(width),
            "opacity": .number(opacity),
        ]))
    }

    static func text(x: Double, y: Double, text: String = "Text",
                     color: String = "#1f2937") -> NoteElementModel {
        NoteElementModel(payload: .object([
            "id": .string(NotebookIDs.new("el")), "type": .string("text"),
            "x": .number(x), "y": .number(y),
            "width": .number(320), "height": .number(90),
            "text": .string(text), "fontSize": .number(22),
            "color": .string(color),
        ]))
    }

    static func sticky(x: Double, y: Double) -> NoteElementModel {
        NoteElementModel(payload: .object([
            "id": .string(NotebookIDs.new("el")), "type": .string("sticky"),
            "x": .number(x), "y": .number(y),
            "width": .number(220), "height": .number(180),
            "text": .string("Note"), "color": .string("#fef3a5"),
        ]))
    }

    static func tape(x: Double, y: Double) -> NoteElementModel {
        NoteElementModel(payload: .object([
            "id": .string(NotebookIDs.new("el")), "type": .string("tape"),
            "x": .number(x), "y": .number(y),
            "width": .number(260), "height": .number(56),
            "color": .string("#f8d477"), "revealed": .bool(false),
        ]))
    }

    static func shape(kind: ShapeKind, x: Double, y: Double,
                      width: Double, height: Double,
                      stroke: String) -> NoteElementModel {
        NoteElementModel(payload: .object([
            "id": .string(NotebookIDs.new("el")), "type": .string("shape"),
            "shape": .string(kind.rawValue),
            "x": .number(x), "y": .number(y),
            "width": .number(width), "height": .number(height),
            "stroke": .string(stroke), "strokeWidth": .number(3),
        ]))
    }

    static func image(x: Double, y: Double, width: Double, height: Double,
                      src: String, alt: String = "") -> NoteElementModel {
        var object: [String: JSONValue] = [
            "id": .string(NotebookIDs.new("el")), "type": .string("image"),
            "x": .number(x), "y": .number(y),
            "width": .number(width), "height": .number(height),
            "src": .string(src),
        ]
        if !alt.isEmpty { object["alt"] = .string(alt) }
        return NoteElementModel(payload: .object(object))
    }

    static func audio(x: Double, y: Double, src: String, label: String,
                      durationMs: Double?, waveform: [Double]) -> NoteElementModel {
        var object: [String: JSONValue] = [
            "id": .string(NotebookIDs.new("el")), "type": .string("audio"),
            "x": .number(x), "y": .number(y),
            "width": .number(320), "height": .number(84),
            "src": .string(src), "label": .string(label),
        ]
        if let durationMs { object["durationMs"] = .number(durationMs) }
        if !waveform.isEmpty {
            object["waveform"] = .array(waveform.map(JSONValue.number))
        }
        return NoteElementModel(payload: .object(object))
    }
}

// MARK: - Page / section / notebook

struct NotePageModel: Identifiable, Equatable {
    var payload: JSONValue
    var sortIndex: Int = 0

    var id: String { payload["id"]?.stringValue ?? "" }
    var notebookId: String { payload["notebookId"]?.stringValue ?? "" }
    var template: PageTemplate {
        PageTemplate(rawValue: payload["template"]?.stringValue ?? "lined")
            ?? .lined
    }
    var width: Double { payload["width"]?.numberValue ?? 794 }
    var height: Double { payload["height"]?.numberValue ?? 1123 }
    var elements: [NoteElementModel] {
        (payload["elements"]?.arrayValue ?? []).map(NoteElementModel.init(payload:))
    }
    /// Legacy pages (no field) render light; ink is never bulk-rewritten.
    var paperMode: NotePaperMode {
        payload["paperMode"]?.stringValue == "dark" ? .dark : .light
    }
    var sectionId: String? { payload["sectionId"]?.stringValue }
    var background: String? { payload["background"]?.stringValue }
    var templateOpacity: Int {
        NotebookConstants.clampTemplateOpacity(
            payload["templateOpacity"]?.numberValue)
    }
    var searchText: String { payload["searchText"]?.stringValue ?? "" }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var updatedAt: Double { payload["updatedAt"]?.numberValue ?? 0 }

    mutating func set(_ key: String, _ value: JSONValue?) {
        payload.set(key, value)
    }
    mutating func setElements(_ elements: [NoteElementModel]) {
        payload.set("elements", .array(elements.map(\.payload)))
    }

    /// textFromPage (web types.ts): searchText, text, sticky, tape label,
    /// audio transcript.
    var studyText: String {
        var parts: [String] = []
        if !searchText.isEmpty { parts.append(searchText) }
        for element in elements {
            switch element.type {
            case "text", "sticky": parts.append(element.text)
            case "tape" where !element.label.isEmpty:
                parts.append(element.label)
            case "audio" where !element.transcript.isEmpty:
                parts.append(element.transcript)
            default: break
            }
        }
        return parts.joined(separator: "\n")
    }

    static func empty(notebookId: String, template: PageTemplate,
                      width: Double, height: Double,
                      paperMode: NotePaperMode = .light,
                      sectionId: String? = nil,
                      now: Double) -> NotePageModel {
        var object: [String: JSONValue] = [
            "id": .string(NotebookIDs.new("pg", now: now)),
            "notebookId": .string(notebookId),
            "template": .string(template.rawValue),
            "width": .number(width), "height": .number(height),
            "paperMode": .string(paperMode.rawValue),
            "templateOpacity": .number(100),
            "elements": .array([]),
            "createdAt": .number(now), "updatedAt": .number(now),
        ]
        if let sectionId { object["sectionId"] = .string(sectionId) }
        return NotePageModel(payload: .object(object))
    }
}

struct NotebookSectionModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var name: String { payload["name"]?.stringValue ?? "Notes" }
    var color: String { payload["color"]?.stringValue ?? "#6d8cff" }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    mutating func set(_ key: String, _ value: JSONValue?) {
        payload.set(key, value)
    }
}

struct NotebookModel: Identifiable, Equatable {
    var payload: JSONValue
    var sortIndex: Int = 0

    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Untitled notebook" }
    var subject: String { payload["subject"]?.stringValue ?? "General" }
    var color: String { payload["color"]?.stringValue ?? "#6d8cff" }
    var emoji: String { payload["emoji"]?.stringValue ?? "📓" }
    var tags: [String] { payload["tags"]?.stringArray ?? [] }
    var favorite: Bool { payload["favorite"]?.boolValue ?? false }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var updatedAt: Double { payload["updatedAt"]?.numberValue ?? 0 }
    var lastOpenedAt: Double { payload["lastOpenedAt"]?.numberValue ?? 0 }
    var pageIds: [String] { payload["pageIds"]?.stringArray ?? [] }
    var bookmarkedPageIds: [String] {
        payload["bookmarkedPageIds"]?.stringArray ?? []
    }
    var defaultTemplate: PageTemplate {
        PageTemplate(rawValue: payload["defaultTemplate"]?.stringValue ?? "lined")
            ?? .lined
    }
    var width: Double { payload["width"]?.numberValue ?? 794 }
    var height: Double { payload["height"]?.numberValue ?? 1123 }
    var sections: [NotebookSectionModel] {
        (payload["sections"]?.arrayValue ?? [])
            .map(NotebookSectionModel.init(payload:))
    }
    var isTextbook: Bool { payload["type"]?.stringValue == "textbook" }
    var moduleIds: [String] { payload["moduleIds"]?.stringArray ?? [] }
    var linkedCourseId: String? { payload["linkedCourseId"]?.stringValue }
    var linkedLessonId: String? { payload["linkedLessonId"]?.stringValue }
    var linkedDeckId: String? { payload["linkedDeckId"]?.stringValue }

    mutating func set(_ key: String, _ value: JSONValue?) {
        payload.set(key, value)
    }
    mutating func setSections(_ sections: [NotebookSectionModel]) {
        payload.set("sections", .array(sections.map(\.payload)))
    }

    /// withDefaultSection: guarantee at least one section tab.
    func ensuringDefaultSection() -> (notebook: NotebookModel, changed: Bool) {
        guard sections.isEmpty else { return (self, false) }
        var copy = self
        copy.setSections([NotebookSectionModel(payload: .object([
            "id": .string(NotebookIDs.new("sc", now: createdAt)),
            "name": .string(NotebookConstants.defaultSectionName),
            "color": .string(color),
            "createdAt": .number(createdAt),
        ]))])
        return (copy, true)
    }

    static func new(title: String, subject: String, color: String,
                    emoji: String, template: PageTemplate,
                    width: Double, height: Double,
                    now: Double) -> NotebookModel {
        let section = NotebookSectionModel(payload: .object([
            "id": .string(NotebookIDs.new("sc", now: now)),
            "name": .string(NotebookConstants.defaultSectionName),
            "color": .string(color), "createdAt": .number(now),
        ]))
        return NotebookModel(payload: .object([
            "id": .string(NotebookIDs.new("nb", now: now)),
            "title": .string(title), "subject": .string(subject),
            "color": .string(color), "emoji": .string(emoji),
            "tags": .array([]), "favorite": .bool(false),
            "createdAt": .number(now), "updatedAt": .number(now),
            "lastOpenedAt": .number(now),
            "pageIds": .array([]), "bookmarkedPageIds": .array([]),
            "defaultTemplate": .string(template.rawValue),
            "width": .number(width), "height": .number(height),
            "sections": .array([section.payload]),
            "type": .string("notebook"),
        ]))
    }
}

// MARK: - Sanitize on import (web db.ts sanitizeNoteElement, replicated)

enum NotebookSanitize {
    static let elementTypes: Set<String> = [
        "stroke", "text", "sticky", "tape", "shape", "image", "audio",
    ]

    private static func finite(_ value: JSONValue?) -> Double? {
        guard let number = value?.numberValue, number.isFinite else {
            return nil
        }
        return number
    }
    private static func stringOr(_ value: JSONValue?, _ fallback: String) -> String {
        value?.stringValue ?? fallback
    }

    /// Repair-or-drop exactly as web: unknown type dropped; boxed elements
    /// need finite x/y/width/height; stroke needs >= 6 numbers, len % 3 == 0,
    /// all finite; styling defaults pen/#1f2937/4/1, text 18, sticky
    /// #fef3a5, tape #f8d477/revealed false, shape #1f2937/2 (invalid shape
    /// dropped), image/audio without src dropped, audio label "Recording",
    /// duration clamped to 10 min, waveform/transcript normalized.
    static func element(_ raw: JSONValue) -> JSONValue? {
        guard let type = raw["type"]?.stringValue,
              elementTypes.contains(type) else { return nil }
        let rawID = raw["id"]?.stringValue ?? ""
        let id = rawID.isEmpty ? NotebookIDs.new("el") : rawID
        var box: (x: Double, y: Double, width: Double, height: Double)?
        if type != "stroke" {
            guard let x = finite(raw["x"]), let y = finite(raw["y"]),
                  let width = finite(raw["width"]),
                  let height = finite(raw["height"]) else { return nil }
            box = (x, y, width, height)
        }
        func boxed(_ extra: [String: JSONValue]) -> JSONValue {
            var object = extra
            object["id"] = .string(id)
            object["type"] = .string(type)
            object["x"] = .number(box!.x)
            object["y"] = .number(box!.y)
            object["width"] = .number(box!.width)
            object["height"] = .number(box!.height)
            return .object(object)
        }
        switch type {
        case "stroke":
            let rawPoints = raw["points"]?.arrayValue ?? []
            guard rawPoints.count >= 6, rawPoints.count % 3 == 0,
                  rawPoints.count <= NotebookConstants.maxStrokeNumbers,
                  rawPoints.allSatisfy({ finite($0) != nil }) else {
                return nil
            }
            let tool = ["pencil", "highlighter"].contains(
                raw["tool"]?.stringValue ?? "")
                ? raw["tool"]!.stringValue! : "pen"
            return .object([
                "id": .string(id), "type": .string("stroke"),
                "tool": .string(tool),
                "points": .array(rawPoints),
                "color": .string(stringOr(raw["color"], "#1f2937")),
                "width": .number(finite(raw["width"]) ?? 4),
                "opacity": .number(finite(raw["opacity"]) ?? 1),
            ])
        case "text":
            var extra: [String: JSONValue] = [
                "text": .string(raw["text"]?.stringValue ?? ""),
                "fontSize": .number(finite(raw["fontSize"]) ?? 18),
                "color": .string(stringOr(raw["color"], "#1f2937")),
            ]
            if raw["bold"]?.boolValue == true { extra["bold"] = .bool(true) }
            if raw["italic"]?.boolValue == true { extra["italic"] = .bool(true) }
            if let align = raw["align"]?.stringValue,
               align == "center" || align == "right" {
                extra["align"] = .string(align)
            }
            return boxed(extra)
        case "sticky":
            return boxed([
                "text": .string(raw["text"]?.stringValue ?? ""),
                "color": .string(stringOr(raw["color"], "#fef3a5")),
            ])
        case "tape":
            var extra: [String: JSONValue] = [
                "color": .string(stringOr(raw["color"], "#f8d477")),
                "revealed": .bool(raw["revealed"]?.boolValue ?? false),
            ]
            if let label = raw["label"]?.stringValue {
                extra["label"] = .string(label)
            }
            return boxed(extra)
        case "shape":
            guard let shape = raw["shape"]?.stringValue,
                  ShapeKind(rawValue: shape) != nil else { return nil }
            var extra: [String: JSONValue] = [
                "shape": .string(shape),
                "stroke": .string(stringOr(raw["stroke"], "#1f2937")),
                "strokeWidth": .number(finite(raw["strokeWidth"]) ?? 2),
            ]
            if let fill = raw["fill"]?.stringValue {
                extra["fill"] = .string(fill)
            }
            return boxed(extra)
        case "image":
            guard let src = raw["src"]?.stringValue, !src.isEmpty else {
                return nil
            }
            var extra: [String: JSONValue] = ["src": .string(src)]
            if let alt = raw["alt"]?.stringValue { extra["alt"] = .string(alt) }
            return boxed(extra)
        case "audio":
            guard let src = raw["src"]?.stringValue, !src.isEmpty else {
                return nil
            }
            var extra: [String: JSONValue] = [
                "src": .string(src),
                "label": .string(stringOr(raw["label"], "Recording")),
            ]
            if let duration = raw["durationMs"]?.numberValue, duration > 0 {
                extra["durationMs"] = .number(
                    min(duration, AudioRules.maxDurationMs))
            }
            if let waveform = AudioRules.normalizeWaveform(raw["waveform"]) {
                extra["waveform"] = .array(waveform.map(JSONValue.number))
            }
            if let transcript = AudioRules.normalizeTranscript(
                raw["transcript"]?.stringValue) {
                extra["transcript"] = .string(transcript)
            }
            return boxed(extra)
        default:
            return nil
        }
    }
}

// MARK: - Bundle import/export (Option A)

enum NotebookBundleCodec {

    /// Export in DISPLAY order: notebook.pageIds and pages[] both follow
    /// sortIndex. This differs from web export (pages[] createdAt order)
    /// as the approved intentional bug fix — web's own importer follows
    /// pages[], so a native bundle opens correctly in web.
    static func export(notebook: NotebookModel, pages: [NotePageModel],
                       exportedAt: Double) -> JSONValue {
        let ordered = pages.sorted { $0.sortIndex < $1.sortIndex }
        var meta = notebook
        meta.set("pageIds", .strings(ordered.map(\.id)))
        return .object([
            "format": .string("knowly-notebook"),
            "version": .number(1),
            "notebook": meta.payload,
            "pages": .array(ordered.map(\.payload)),
            "exportedAt": .number(exportedAt),
        ])
    }

    /// normalizeImportedBundle (web) + Option A seeding: re-id notebook
    /// and pages, title + " (imported)", favorite false, timestamps now,
    /// section ids kept, element ids kept unless missing/invalid,
    /// bookmarks remapped. Order seeded from notebook.pageIds (author's
    /// displayed order), unlisted pages appended in bundle order,
    /// duplicate pageIds keep first occurrence, dangling ids dropped.
    /// createdAt per page preserved verbatim. Returns nil for anything
    /// that is not a Knowly notebook bundle with a usable title.
    static func normalizeImported(
        _ parsed: JSONValue, now: Double
    ) -> (notebook: NotebookModel, pages: [NotePageModel])? {
        guard parsed["format"]?.stringValue == "knowly-notebook",
              let rawNotebook = parsed["notebook"],
              let rawPages = parsed["pages"]?.arrayValue,
              rawPages.count <= NotebookConstants.maxBundlePages,
              let title = rawNotebook["title"]?.stringValue,
              !title.trimmingCharacters(in: .whitespaces).isEmpty else {
            return nil
        }
        let sections: [JSONValue]? = rawNotebook["sections"]?.arrayValue?
            .compactMap { section -> JSONValue? in
                guard let id = section["id"]?.stringValue,
                      let name = section["name"]?.stringValue,
                      !name.trimmingCharacters(in: .whitespaces).isEmpty
                else { return nil }
                return .object([
                    "id": .string(id),
                    "name": .string(String(name.trimmingCharacters(
                        in: .whitespaces).prefix(40))),
                    "color": .string(section["color"]?.stringValue
                        ?? rawNotebook["color"]?.stringValue ?? "#6d8cff"),
                    "createdAt": .number(
                        section["createdAt"]?.numberValue ?? now),
                ])
            }
        let sectionIDs = Set((sections ?? []).compactMap {
            $0["id"]?.stringValue
        })
        func positive(_ value: JSONValue?, _ fallback: Double) -> Double {
            guard let number = value?.numberValue, number.isFinite,
                  number > 0 else { return fallback }
            return number
        }
        let notebookID = NotebookIDs.new("nb", now: now)
        var pageIDMap: [String: String] = [:]
        var pagesByOldID: [String: NotePageModel] = [:]
        var bundleOrder: [String] = []
        for (index, page) in rawPages.enumerated() {
            guard page.objectValue != nil else { continue }
            let id = NotebookIDs.new("pg", now: now)
            if let oldID = page["id"]?.stringValue {
                // Duplicate old ids: first wins for pageIds/bookmark map.
                if pageIDMap[oldID] == nil { pageIDMap[oldID] = id }
            }
            var object: [String: JSONValue] = [
                "id": .string(id),
                "notebookId": .string(notebookID),
                "template": .string(
                    PageTemplate(rawValue: page["template"]?.stringValue ?? "")
                        != nil ? page["template"]!.stringValue! : "lined"),
                "width": .number(positive(page["width"], 794)),
                "height": .number(positive(page["height"], 1123)),
                "elements": .array(
                    Array((page["elements"]?.arrayValue ?? [])
                        .prefix(NotebookConstants.maxElementsPerPage))
                        .compactMap(NotebookSanitize.element)),
                "createdAt": .number(page["createdAt"]?.numberValue
                    ?? now + Double(index)),
                "updatedAt": .number(page["updatedAt"]?.numberValue
                    ?? now + Double(index)),
            ]
            if let mode = page["paperMode"]?.stringValue,
               mode == "dark" || mode == "light" {
                object["paperMode"] = .string(mode)
            }
            if let opacity = page["templateOpacity"]?.numberValue,
               opacity.isFinite {
                object["templateOpacity"] = .number(Double(
                    NotebookConstants.clampTemplateOpacity(opacity)))
            }
            if let sectionID = page["sectionId"]?.stringValue,
               sectionIDs.contains(sectionID) {
                object["sectionId"] = .string(sectionID)
            }
            if let background = page["background"]?.stringValue {
                object["background"] = .string(background)
            }
            if let searchText = page["searchText"]?.stringValue {
                object["searchText"] = .string(searchText)
            }
            let model = NotePageModel(payload: .object(object))
            pagesByOldID[id] = model
            bundleOrder.append(id)
        }
        // Option A seeding from pageIds.
        var orderedIDs: [String] = []
        var seen = Set<String>()
        for oldID in rawNotebook["pageIds"]?.stringArray ?? [] {
            guard let newID = pageIDMap[oldID], !seen.contains(newID)
            else { continue }
            orderedIDs.append(newID)
            seen.insert(newID)
        }
        for id in bundleOrder where !seen.contains(id) {
            orderedIDs.append(id)
            seen.insert(id)
        }
        var pages: [NotePageModel] = []
        for (index, id) in orderedIDs.enumerated() {
            guard var page = pagesByOldID[id] else { continue }
            page.sortIndex = index
            pages.append(page)
        }
        var notebookObject: [String: JSONValue] = [
            "id": .string(notebookID),
            "title": .string(
                "\(title.trimmingCharacters(in: .whitespaces)) (imported)"),
            "subject": .string(rawNotebook["subject"]?.stringValue ?? "General"),
            "color": .string(rawNotebook["color"]?.stringValue ?? "#6d8cff"),
            "emoji": .string(rawNotebook["emoji"]?.stringValue ?? "📓"),
            "tags": .strings(rawNotebook["tags"]?.stringArray ?? []),
            "favorite": .bool(false),
            "createdAt": .number(now), "updatedAt": .number(now),
            "lastOpenedAt": .number(now),
            "pageIds": .strings(orderedIDs),
            "bookmarkedPageIds": .strings(
                (rawNotebook["bookmarkedPageIds"]?.stringArray ?? [])
                    .compactMap { pageIDMap[$0] }),
            "defaultTemplate": .string(
                PageTemplate(rawValue:
                    rawNotebook["defaultTemplate"]?.stringValue ?? "") != nil
                    ? rawNotebook["defaultTemplate"]!.stringValue! : "lined"),
            "type": .string(rawNotebook["type"]?.stringValue == "textbook"
                ? "textbook" : "notebook"),
            "width": .number(positive(rawNotebook["width"],
                                       pages.first?.width ?? 794)),
            "height": .number(positive(rawNotebook["height"],
                                        pages.first?.height ?? 1123)),
        ]
        if let sections { notebookObject["sections"] = .array(sections) }
        if rawNotebook["moduleIds"]?.arrayValue != nil {
            notebookObject["moduleIds"] = .strings(
                rawNotebook["moduleIds"]?.stringArray ?? [])
        }
        for key in ["linkedCourseId", "linkedLessonId", "linkedDeckId"] {
            if let value = rawNotebook[key]?.stringValue {
                notebookObject[key] = .string(value)
            }
        }
        return (NotebookModel(payload: .object(notebookObject)), pages)
    }
}

// MARK: - Search + study text

struct NoteSearchHit: Identifiable, Equatable {
    var notebookID: String
    var notebookTitle: String
    var pageID: String
    var pageNumber: Int
    var snippet: String
    var id: String { "\(notebookID)/\(pageID)" }
}

enum NotebookSearch {
    /// Page-text search (web searchNotesInMemory): notebook title/subject
    /// are NOT in the haystack. One documented fix vs web: audio
    /// transcripts ARE searched (web audio.ts promises searchable
    /// transcripts; db.ts haystack omitted them — Phase 0 doc 02 §10.6).
    static func search(notebooks: [NotebookModel], pages: [NotePageModel],
                       query: String, limit: Int = 80, offset: Int = 0)
        -> (hits: [NoteSearchHit], total: Int) {
        let term = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !term.isEmpty else { return ([], 0) }
        let titles = Dictionary(notebooks.map { ($0.id, $0.title) },
                                uniquingKeysWith: { first, _ in first })
        var pageNumbers: [String: Int] = [:]
        var counters: [String: Int] = [:]
        for page in pages.sorted(by: { $0.sortIndex < $1.sortIndex }) {
            counters[page.notebookId, default: 0] += 1
            pageNumbers[page.id] = counters[page.notebookId]
        }
        var hits: [NoteSearchHit] = []
        var total = 0
        for page in pages {
            guard let title = titles[page.notebookId] else { continue }
            let haystack = page.studyText
            guard let range = haystack.range(
                of: query.trimmingCharacters(in: .whitespaces),
                options: .caseInsensitive)
            else { continue }
            total += 1
            guard total > offset, hits.count < limit else { continue }
            let start = haystack.index(
                range.lowerBound, offsetBy: -45,
                limitedBy: haystack.startIndex) ?? haystack.startIndex
            let end = haystack.index(
                range.upperBound, offsetBy: 75,
                limitedBy: haystack.endIndex) ?? haystack.endIndex
            hits.append(NoteSearchHit(
                notebookID: page.notebookId, notebookTitle: title,
                pageID: page.id, pageNumber: pageNumbers[page.id] ?? 1,
                snippet: String(haystack[start..<end])
                    .trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return (hits, total)
    }

    /// collectNotebookText (web study.ts): display-order pages, empty
    /// pages skipped, "--- Page N ---" headers with true page numbers.
    static func collectNotebookText(pages: [NotePageModel]) -> String {
        pages.sorted { $0.sortIndex < $1.sortIndex }
            .enumerated()
            .compactMap { index, page -> String? in
                let text = page.studyText
                guard !text.trimmingCharacters(
                    in: .whitespacesAndNewlines).isEmpty else { return nil }
                return "--- Page \(index + 1) ---\n\(text)"
            }
            .joined(separator: "\n\n")
    }

    static func summaryPrompt(title: String, text: String) -> String {
        """
        You are a study coach. Turn the notebook below into a compact revision sheet.

        NOTEBOOK: \(title)

        RULES
        - Respond in markdown only.
        - Start with a 5-bullet big picture.
        - Then a "Key ideas" section with short definitions.
        - Then a "Connections" section showing how ideas relate.
        - Then a "Likely exam questions" section with 5 questions and brief answer skeletons.
        - Then a "Gaps to check" section naming anything unclear or missing.
        - Do not invent facts that are not supported by the notes. Flag uncertainty explicitly.

        NOTEBOOK TEXT
        \(text)
        """
    }

    static func flashcardPrompt(title: String, text: String,
                                count: Int = 15) -> String {
        """
        Create \(count) flashcards from the notebook "\(title) — Notebook" (subject: Notes).
        Base every question only on the supplied notebook text. Keep concepts faithful to the notes.
        Mix easy (20%), medium (60%) and hard (20%) questions.

        NOTEBOOK TEXT
        \(text)
        """
    }

    static func quizPrompt(title: String, text: String,
                           count: Int = 10) -> String {
        """
        Create a \(count)-question quiz from the notebook "\(title) — Notebook Quiz" (subject: Notes).
        Use only the notebook text. Prefer application and reasoning over recall of wording.
        Mix easy (25%), medium (50%) and hard (25%) questions.

        NOTEBOOK TEXT
        \(text)
        """
    }
}

// MARK: - Audio rules (web audio.ts)

enum AudioRules {
    static let maxDurationMs = 600_000.0
    static let waveformBars = 48
    static let waveformSampleMs = 100.0
    static let transcriptMaxLength = 10_000
    /// ~10 MB stored-size cap for a recording data URL / file.
    static let maxBytes = 10 * 1024 * 1024

    static func formatRecordingTime(_ elapsedMs: Double) -> String {
        let totalSeconds = max(0, Int(elapsedMs / 1000))
        return "\(totalSeconds / 60):\(String(format: "%02d", totalSeconds % 60))"
    }

    static func recordingCapProgress(_ elapsedMs: Double) -> Double {
        min(1, max(0, elapsedMs / maxDurationMs))
    }

    static func recordingHitCap(_ elapsedMs: Double) -> Bool {
        elapsedMs >= maxDurationMs
    }

    /// Peak-per-bucket downsample to exactly `bars` values in 0-1.
    static func downsampleWaveform(_ peaks: [Double],
                                   bars: Int = waveformBars) -> [Double] {
        guard bars > 0 else { return [] }
        guard !peaks.isEmpty else { return Array(repeating: 0, count: bars) }
        let bucket = Double(peaks.count) / Double(bars)
        return (0..<bars).map { index in
            let start = Int(Double(index) * bucket)
            let end = max(start + 1, Int(Double(index + 1) * bucket))
            var peak = 0.0
            for j in start..<min(end, peaks.count) {
                peak = max(peak, clampUnit(peaks[j]))
            }
            return peak
        }
    }

    static func normalizeWaveform(_ value: JSONValue?) -> [Double]? {
        guard let array = value?.arrayValue else { return nil }
        let bars = array.prefix(waveformBars * 4).map {
            clampUnit($0.numberValue ?? 0)
        }
        return bars.isEmpty ? nil : bars
    }

    /// Manual transcript only — no speech-to-text is invented. Trimmed,
    /// capped, empty becomes absent.
    static func normalizeTranscript(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(transcriptMaxLength))
    }

    static func durationLabel(_ durationMs: Double?) -> String? {
        guard let durationMs, durationMs.isFinite, durationMs > 0
        else { return nil }
        return formatRecordingTime(durationMs)
    }

    private static func clampUnit(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}

// MARK: - PDF rules (web pdf.ts)

enum PdfRules {
    static let maxFileSize = 50 * 1024 * 1024
    static let maxPages = 100
    static let renderScale = 1.5
    static let jpegQuality = 0.86

    static func importPlan(totalPages: Int, maxPages: Int = maxPages)
        -> (imported: Int, total: Int, truncated: Bool) {
        let total = max(0, totalPages)
        let imported = min(total, max(0, maxPages))
        return (imported, total, total > imported)
    }
}

// MARK: - Stroke geometry + undo

enum StrokeGeometry {
    /// Drop points closer than `minDistance` to the last kept point
    /// (keeps first/last). Triples stay triples; pressure preserved.
    static func simplify(points: [Double], minDistance: Double = 1.5)
        -> [Double] {
        guard points.count >= 9 else { return points }
        var kept: [Double] = Array(points.prefix(3))
        var index = 3
        while index + 2 < points.count {
            let isLast = index + 3 >= points.count
            let dx = points[index] - kept[kept.count - 3]
            let dy = points[index + 1] - kept[kept.count - 2]
            if isLast || hypot(dx, dy) >= minDistance {
                kept.append(contentsOf: points[index...index + 2])
            }
            index += 3
        }
        return kept
    }

    /// Simulated pressure for finger input (no force): slower = heavier,
    /// mirroring web simulatePressure for pen/pencil. Highlighter: flat.
    static func simulatedPressure(distance: Double, tool: StrokeTool) -> Double {
        guard tool != .highlighter else { return 0.5 }
        return min(0.9, max(0.25, 0.85 - distance / 60))
    }

    /// Rendered half-width at a point. Approximation of perfect-freehand
    /// thinning 0.55 (pen/pencil) / 0 (highlighter); stored triples are
    /// never altered by rendering.
    static func radius(width: Double, pressure: Double,
                       tool: StrokeTool) -> Double {
        guard tool != .highlighter else { return width / 2 }
        let thinning = 0.55
        return max(0.4, width / 2 * (1 - thinning * (0.5 - pressure)))
    }
}

/// Snapshot undo/redo over element arrays. Depth-capped; stores element
/// payloads, never bitmaps (UI draft A22).
struct UndoStack<Value: Equatable> {
    private(set) var undoStack: [Value] = []
    private(set) var redoStack: [Value] = []
    let depthCap: Int
    init(depthCap: Int = 50) { self.depthCap = depthCap }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    mutating func record(_ previous: Value) {
        undoStack.append(previous)
        if undoStack.count > depthCap {
            undoStack.removeFirst(undoStack.count - depthCap)
        }
        redoStack.removeAll()
    }

    mutating func undo(current: Value) -> Value? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return previous
    }

    mutating func redo(current: Value) -> Value? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }
}
