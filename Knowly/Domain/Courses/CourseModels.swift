import Foundation

/// Phase 4 domain models: courses, standalone modules, cheat sheets,
/// progress and reading highlights. Payload-preserving like Phase 3:
/// typed accessors read known web fields, mutations edit known keys,
/// unknown fields (including unknown block types) survive untouched.
/// Field names/shapes are the web `types.ts` / `cheat-sheets.ts` shapes
/// (Phase 0 doc 01). Times are epoch milliseconds.

/// All 17 web block types: 7 base + 10 structured content blocks
/// (`CONTENT_BLOCK_TYPES` in web content-blocks.ts, verified by reading
/// the source). Unknown future types keep their raw string and payload.
enum CourseBlockType: String, CaseIterable {
    case markdown, callout, example, image, checkpoint, divider, activity
    case timeline
    case workedProblem = "worked-problem"
    case comparisonTable = "comparison-table"
    case flowchart, chart
    case readingPassage = "reading-passage"
    case vocabulary, formula
    case mindMap = "mind-map"
    case scenario

    var isStructured: Bool {
        switch self {
        case .timeline, .workedProblem, .comparisonTable, .flowchart,
             .chart, .readingPassage, .vocabulary, .formula, .mindMap,
             .scenario:
            return true
        default:
            return false
        }
    }

    /// Web CONTENT_BLOCK_LABELS + base labels.
    var label: String {
        switch self {
        case .markdown: return "Text"
        case .callout: return "Callout"
        case .example: return "Example"
        case .image: return "Image"
        case .checkpoint: return "Checkpoint"
        case .divider: return "Divider"
        case .activity: return "Activity"
        case .timeline: return "Timeline"
        case .workedProblem: return "Worked problem"
        case .comparisonTable: return "Comparison table"
        case .flowchart: return "Flowchart"
        case .chart: return "Chart"
        case .readingPassage: return "Reading passage"
        case .vocabulary: return "Vocabulary"
        case .formula: return "Formula"
        case .mindMap: return "Mind map"
        case .scenario: return "Scenario"
        }
    }
}

struct CourseBlockModel: Identifiable, Equatable {
    var payload: JSONValue
    init(payload: JSONValue) { self.payload = payload }

    static func new(type: CourseBlockType) -> CourseBlockModel {
        var object: [String: JSONValue] = [
            "id": .string(UUID().uuidString),
            "type": .string(type.rawValue),
        ]
        if type.isStructured {
            object["content"] = ContentBlocks.defaultContent(for: type)
        } else if type == .markdown || type == .callout || type == .example {
            object["markdown"] = .string("")
            if type == .callout { object["tone"] = .string("info") }
        }
        return CourseBlockModel(payload: .object(object))
    }

    var id: String { payload["id"]?.stringValue ?? "" }
    var typeRaw: String { payload["type"]?.stringValue ?? "" }
    var type: CourseBlockType? { CourseBlockType(rawValue: typeRaw) }
    var markdown: String? { payload["markdown"]?.stringValue }
    var title: String? { payload["title"]?.stringValue }
    var tone: String? { payload["tone"]?.stringValue }
    var url: String? { payload["url"]?.stringValue }
    var alt: String? { payload["alt"]?.stringValue }
    var caption: String? { payload["caption"]?.stringValue }
    var questionId: String? { payload["questionId"]?.stringValue }
    var highlightedText: [String] { payload["highlightedText"]?.stringArray ?? [] }
    var content: JSONValue? { payload["content"] }

    mutating func set(_ key: String, _ value: JSONValue?) { payload.set(key, value) }
}

/// Structured-block defaults + required-field rules, ported from web
/// content-blocks.ts (`defaultContentFor`, `REQUIRED_FIELDS`,
/// `buildContentData` narrowing).
enum ContentBlocks {
    static let structuredTypes: [CourseBlockType] =
        CourseBlockType.allCases.filter(\.isStructured)

    static func requiredFields(for type: CourseBlockType) -> [String] {
        switch type {
        case .timeline: return ["events"]
        case .workedProblem: return ["problem", "steps"]
        case .comparisonTable: return ["columns", "rows"]
        case .flowchart: return ["steps"]
        case .chart: return ["chartType", "labels", "values"]
        case .readingPassage: return ["passage"]
        case .vocabulary: return ["entries"]
        case .formula: return ["latex"]
        case .mindMap: return ["center", "branches"]
        case .scenario: return ["situation", "choices"]
        default: return []
        }
    }

    /// Import validation errors for one block (web courseBlockSchema
    /// superRefine wording).
    static func validationErrors(for block: JSONValue) -> [String] {
        let typeRaw = block["type"]?.stringValue ?? ""
        guard let type = CourseBlockType(rawValue: typeRaw) else {
            return ["type: invalid block type \"\(typeRaw)\""]
        }
        guard type.isStructured else { return [] }
        guard let content = block["content"], content.objectValue != nil else {
            return ["content: a \"\(typeRaw)\" block needs a \"content\" object"]
        }
        var errors: [String] = []
        for field in requiredFields(for: type) where content[field] == nil {
            errors.append("content.\(field): a \"\(typeRaw)\" block needs content.\(field)")
        }
        if type == .chart,
           let labels = content["labels"]?.arrayValue,
           let values = content["values"]?.arrayValue,
           labels.count != values.count {
            errors.append("content.values: chart labels and values must have the same length")
        }
        if type == .comparisonTable, let columns = content["columns"]?.arrayValue {
            for (index, row) in (content["rows"]?.arrayValue ?? []).enumerated() {
                let cells = row["cells"]?.arrayValue ?? []
                if cells.count > columns.count {
                    errors.append("content.rows.\(index).cells: row "
                        + "\"\(row["label"]?.stringValue ?? "")\" has \(cells.count) "
                        + "cells for \(columns.count) columns")
                }
            }
        }
        if type == .workedProblem {
            for (index, step) in (content["steps"]?.arrayValue ?? []).enumerated()
            where (step["body"]?.stringValue ?? "").isEmpty {
                errors.append("content.steps.\(index).body: each worked-problem step needs a body")
            }
        }
        if type == .flowchart {
            for (index, step) in (content["steps"]?.arrayValue ?? []).enumerated()
            where (step["label"]?.stringValue ?? "").isEmpty {
                errors.append("content.steps.\(index).label: each flowchart step needs a label")
            }
        }
        for question in content["questions"]?.arrayValue ?? [] {
            let options = question["options"]?.stringArray ?? []
            let answer = question["answer"]?.stringValue ?? ""
            if !options.contains(answer) {
                errors.append("content.questions: answer \"\(answer)\" must exactly "
                    + "match one of its options")
            }
        }
        return errors
    }

    /// Narrow imported content to the stored shape (web buildContentData):
    /// only the fields that type owns survive; comparison rows pad to the
    /// column count; chart questions drop line ranges.
    static func buildContent(type: CourseBlockType, raw: JSONValue) -> JSONValue {
        func pick(_ keys: [String]) -> JSONValue {
            var object: [String: JSONValue] = [:]
            for key in keys { if let value = raw[key] { object[key] = value } }
            return .object(object)
        }
        switch type {
        case .timeline: return pick(["events"])
        case .workedProblem:
            var content = pick(["problem", "hint", "answer"])
            let steps = (raw["steps"]?.arrayValue ?? []).map { step -> JSONValue in
                var object: [String: JSONValue] = [
                    "body": .string(step["body"]?.stringValue ?? ""),
                ]
                if let title = step["title"] { object["title"] = title }
                return .object(object)
            }
            content.set("steps", .array(steps))
            return content
        case .comparisonTable:
            let columns = raw["columns"]?.stringArray ?? []
            let rows = (raw["rows"]?.arrayValue ?? []).map { row -> JSONValue in
                let cells = row["cells"]?.stringArray ?? []
                return .object([
                    "label": .string(row["label"]?.stringValue ?? ""),
                    "cells": .strings(columns.indices.map {
                        cells.indices.contains($0) ? cells[$0] : ""
                    }),
                ])
            }
            return .object(["columns": .strings(columns), "rows": .array(rows)])
        case .flowchart:
            let steps = (raw["steps"]?.arrayValue ?? []).map { step -> JSONValue in
                var object: [String: JSONValue] = [
                    "label": .string(step["label"]?.stringValue ?? ""),
                ]
                for key in ["kind", "detail", "branch"] {
                    if let value = step[key] { object[key] = value }
                }
                return .object(object)
            }
            return .object(["steps": .array(steps)])
        case .chart:
            var content = pick(["chartType", "labels", "values", "unit"])
            if let questions = raw["questions"]?.arrayValue {
                content.set("questions", .array(questions.map { question in
                    var object: [String: JSONValue] = [:]
                    for key in ["question", "options", "answer", "explanation"] {
                        if let value = question[key] { object[key] = value }
                    }
                    return .object(object)
                }))
            }
            return content
        case .readingPassage: return pick(["passage", "lineOffset", "questions"])
        case .vocabulary: return pick(["entries"])
        case .formula:
            var content = pick(["latex", "example"])
            content.set("variables", raw["variables"] ?? .array([]))
            return content
        case .mindMap: return pick(["center", "branches"])
        case .scenario: return pick(["situation", "choices"])
        default: return raw
        }
    }

    /// Build stored blocks from validated import input (web
    /// buildCourseBlocks). Activity squares carry the deck id in
    /// `markdown` internally.
    static func buildBlocks(_ raw: [JSONValue]) -> [JSONValue] {
        raw.map { block in
            var built: [String: JSONValue] = [
                "id": .string(block["id"]?.stringValue ?? UUID().uuidString),
                "type": .string(block["type"]?.stringValue ?? "markdown"),
            ]
            for key in ["markdown", "highlightedText", "tone", "title", "url",
                        "alt", "caption", "questionId"] {
                if let value = block[key] { built[key] = value }
            }
            if block["type"]?.stringValue == "activity" {
                built["markdown"] = block["deckId"] ?? block["markdown"]
            }
            if let type = CourseBlockType(rawValue: block["type"]?.stringValue ?? ""),
               type.isStructured, let content = block["content"] {
                built["content"] = buildContent(type: type, raw: content)
            }
            return .object(built)
        }
    }

    static func defaultContent(for type: CourseBlockType) -> JSONValue {
        switch type {
        case .timeline:
            return .object(["events": .array([
                .object(["date": .string("1900"), "label": .string("First event"),
                         "detail": .string("What happened")]),
                .object(["date": .string("1950"), "label": .string("Second event"),
                         "detail": .string("What changed")]),
            ])])
        case .workedProblem:
            return .object([
                "problem": .string("State the problem here."),
                "hint": .string("A nudge that does not give the answer away."),
                "steps": .array([
                    .object(["title": .string("Step 1"),
                             "body": .string("First move, and why.")]),
                    .object(["title": .string("Step 2"),
                             "body": .string("Next move, and why.")]),
                ]),
                "answer": .string("The final answer."),
            ])
        case .comparisonTable:
            return .object([
                "columns": .strings(["First thing", "Second thing"]),
                "rows": .array([
                    .object(["label": .string("Trait"),
                             "cells": .strings(["How the first does it",
                                                 "How the second does it"])]),
                    .object(["label": .string("Another trait"),
                             "cells": .strings(["", ""])]),
                ]),
            ])
        case .flowchart:
            return .object(["steps": .array([
                .object(["label": .string("Start"), "kind": .string("start")]),
                .object(["label": .string("Do the step"), "kind": .string("step"),
                         "detail": .string("What happens here")]),
                .object(["label": .string("Did it work?"), "kind": .string("decision"),
                         "branch": .string("Yes → finish · No → try again")]),
                .object(["label": .string("Finish"), "kind": .string("end")]),
            ])])
        case .chart:
            return .object([
                "chartType": .string("bar"),
                "labels": .strings(["A", "B", "C"]),
                "values": .array([.number(3), .number(7), .number(5)]),
                "unit": .string(""), "questions": .array([]),
            ])
        case .readingPassage:
            return .object([
                "passage": .string("Write the passage here.\n"
                    + "One line per row so questions can point at lines."),
                "questions": .array([]),
            ])
        case .vocabulary:
            return .object(["entries": .array([
                .object(["word": .string("word"),
                         "pronunciation": .string("WURD"),
                         "definition": .string("What it means."),
                         "example": .string("A sentence using it.")]),
            ])])
        case .formula:
            return .object([
                "latex": .string("v = \\frac{d}{t}"),
                "variables": .array([
                    .object(["symbol": .string("v"), "meaning": .string("speed")]),
                    .object(["symbol": .string("d"), "meaning": .string("distance")]),
                    .object(["symbol": .string("t"), "meaning": .string("time")]),
                ]),
                "example": .string("A worked example using the formula."),
            ])
        case .mindMap:
            return .object([
                "center": .string("Main idea"),
                "branches": .array([
                    .object(["label": .string("Branch one"),
                             "children": .strings(["Detail", "Detail"])]),
                    .object(["label": .string("Branch two"),
                             "children": .strings(["Detail"])]),
                ]),
            ])
        case .scenario:
            return .object([
                "situation": .string("Describe the situation the learner faces."),
                "choices": .array([
                    .object(["label": .string("First choice"),
                             "outcome": .string("What happens if they pick this."),
                             "verdict": .string("best")]),
                    .object(["label": .string("Second choice"),
                             "outcome": .string("What happens instead."),
                             "verdict": .string("poor")]),
                ]),
            ])
        default:
            return .object([:])
        }
    }
}

// MARK: - Course tree (payload accessors)

struct CourseLessonModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Untitled lesson" }
    var summary: String? { payload["summary"]?.stringValue }
    var objectives: [String] { payload["objectives"]?.stringArray ?? [] }
    var estimatedMinutes: Double? { payload["estimatedMinutes"]?.numberValue }
    var blocks: [CourseBlockModel] {
        (payload["blocks"]?.arrayValue ?? []).map(CourseBlockModel.init(payload:))
    }
    var questions: [QuestionModel] {
        (payload["questions"]?.arrayValue ?? []).map(QuestionModel.init(payload:))
    }
    var linkedDeckIds: [String] { payload["linkedDeckIds"]?.stringArray ?? [] }
}

struct CourseAssessmentModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Assessment" }
    var passingScore: Double { payload["passingScore"]?.numberValue ?? 80 }
    var timeLimitMinutes: Double? { payload["timeLimitMinutes"]?.numberValue }
    var questions: [QuestionModel] {
        (payload["questions"]?.arrayValue ?? []).map(QuestionModel.init(payload:))
    }
}

struct CourseModuleModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Untitled module" }
    var summary: String? { payload["summary"]?.stringValue }
    var objectives: [String] { payload["objectives"]?.stringArray ?? [] }
    var lessons: [CourseLessonModel] {
        (payload["lessons"]?.arrayValue ?? []).map(CourseLessonModel.init(payload:))
    }
    var quiz: CourseAssessmentModel? {
        payload["quiz"].map(CourseAssessmentModel.init(payload:))
    }
    var linkedDeckIds: [String] { payload["linkedDeckIds"]?.stringArray ?? [] }
}

struct CourseModel: Identifiable, Equatable {
    var payload: JSONValue
    var sortIndex: Int = 0

    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Untitled course" }
    var subject: String { payload["subject"]?.stringValue ?? "" }
    var courseDescription: String? { payload["description"]?.stringValue }
    var level: String? { payload["level"]?.stringValue }
    var color: String { payload["color"]?.stringValue ?? "#C1282E" }
    var emoji: String? { payload["emoji"]?.stringValue }
    var tags: [String] { payload["tags"]?.stringArray ?? [] }
    var objectives: [String] { payload["objectives"]?.stringArray ?? [] }
    var estimatedMinutes: Double? { payload["estimatedMinutes"]?.numberValue }
    var favorite: Bool { payload["favorite"]?.boolValue ?? false }
    var archived: Bool { payload["archived"]?.boolValue ?? false }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var updatedAt: Double { payload["updatedAt"]?.numberValue ?? 0 }
    var modules: [CourseModuleModel] {
        (payload["modules"]?.arrayValue ?? []).map(CourseModuleModel.init(payload:))
    }
    var finalExam: CourseAssessmentModel? {
        payload["finalExam"].map(CourseAssessmentModel.init(payload:))
    }
    var linkedDeckIds: [String] { payload["linkedDeckIds"]?.stringArray ?? [] }
    var sources: [(id: String, title: String, content: String)] {
        (payload["sources"]?.arrayValue ?? []).map {
            ($0["id"]?.stringValue ?? "", $0["title"]?.stringValue ?? "Reference",
             $0["content"]?.stringValue ?? "")
        }
    }

    var allLessons: [(module: CourseModuleModel, lesson: CourseLessonModel)] {
        modules.flatMap { module in module.lessons.map { (module, $0) } }
    }
    func lesson(id: String) -> (module: CourseModuleModel, lesson: CourseLessonModel)? {
        allLessons.first { $0.lesson.id == id }
    }
    var assessments: [CourseAssessmentModel] {
        modules.compactMap(\.quiz) + (finalExam.map { [$0] } ?? [])
    }
    var questionCount: Int {
        allLessons.reduce(0) { $0 + $1.lesson.questions.count }
            + assessments.reduce(0) { $0 + $1.questions.count }
    }

    static func new(title: String, subject: String, now: Double) -> CourseModel {
        CourseModel(payload: .object([
            "id": .string(UUID().uuidString), "title": .string(title),
            "subject": .string(subject), "color": .string("#C1282E"),
            "emoji": .string("📘"), "tags": .array([]),
            "objectives": .array([]), "sources": .array([]),
            "modules": .array([.object([
                "id": .string(UUID().uuidString), "title": .string("Module 1"),
                "objectives": .array([]), "linkedDeckIds": .array([]),
                "lessons": .array([.object([
                    "id": .string(UUID().uuidString),
                    "title": .string("Lesson 1"), "objectives": .array([]),
                    "blocks": .array([]), "questions": .array([]),
                    "linkedDeckIds": .array([]),
                ])]),
            ])]),
            "linkedDeckIds": .array([]), "favorite": .bool(false),
            "createdAt": .number(now), "updatedAt": .number(now),
        ]))
    }

    mutating func set(_ key: String, _ value: JSONValue?) { payload.set(key, value) }
}

/// Standalone module (web `Module`; note required booleans/emoji and
/// difficulty 1–3, unlike Course).
struct ModuleModel: Identifiable, Equatable {
    var payload: JSONValue
    var sortIndex: Int = 0

    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Untitled module" }
    var subject: String { payload["subject"]?.stringValue ?? "" }
    var color: String { payload["color"]?.stringValue ?? "#C1282E" }
    var emoji: String { payload["emoji"]?.stringValue ?? "📘" }
    var tags: [String] { payload["tags"]?.stringArray ?? [] }
    var objectives: [String] { payload["objectives"]?.stringArray ?? [] }
    var blocks: [CourseBlockModel] {
        (payload["blocks"]?.arrayValue ?? []).map(CourseBlockModel.init(payload:))
    }
    var questions: [QuestionModel] {
        (payload["questions"]?.arrayValue ?? []).map(QuestionModel.init(payload:))
    }
    var linkedDeckIds: [String] { payload["linkedDeckIds"]?.stringArray ?? [] }
    var estimatedMinutes: Double { payload["estimatedMinutes"]?.numberValue ?? 15 }
    var difficulty: Int { Int(payload["difficulty"]?.numberValue ?? 2) }
    var notes: String? { payload["notes"]?.stringValue }
    var favorite: Bool { payload["favorite"]?.boolValue ?? false }
    var archived: Bool { payload["archived"]?.boolValue ?? false }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var updatedAt: Double { payload["updatedAt"]?.numberValue ?? 0 }

    static func new(title: String, subject: String, now: Double) -> ModuleModel {
        ModuleModel(payload: .object([
            "id": .string(UUID().uuidString), "title": .string(title),
            "subject": .string(subject), "color": .string("#C1282E"),
            "emoji": .string("📘"), "tags": .array([]),
            "isSTEM": .bool(false), "needsEquations": .bool(false),
            "needsGraphs": .bool(false), "objectives": .array([]),
            "blocks": .array([]), "questions": .array([]),
            "linkedDeckIds": .array([]), "estimatedMinutes": .number(15),
            "difficulty": .number(2), "favorite": .bool(false),
            "createdAt": .number(now), "updatedAt": .number(now),
        ]))
    }

    mutating func set(_ key: String, _ value: JSONValue?) { payload.set(key, value) }
}

// MARK: - Cheat sheet (web cheat-sheets.ts)

struct CheatSheetModel: Identifiable, Equatable {
    var payload: JSONValue
    var sortIndex: Int = 0

    static let colors = ["#6d8cff", "#35c2a1", "#f2a65a", "#e06c9f",
                         "#9b7bf7", "#e35d6a", "#42a5f5", "#8aa35a"]
    static let starterSections = 3
    static let maxSections = 20
    static let maxPointsPerSection = 15

    var id: String { payload["id"]?.stringValue ?? "" }
    var title: String { payload["title"]?.stringValue ?? "Untitled cheat sheet" }
    var subject: String { payload["subject"]?.stringValue ?? "" }
    var color: String { payload["color"]?.stringValue ?? Self.colors[0] }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
    var updatedAt: Double { payload["updatedAt"]?.numberValue ?? 0 }

    struct Section: Identifiable, Equatable {
        var id: String
        var title: String
        var points: [(id: String, text: String)]
        static func == (lhs: Section, rhs: Section) -> Bool {
            lhs.id == rhs.id && lhs.title == rhs.title
                && lhs.points.map(\.id) == rhs.points.map(\.id)
                && lhs.points.map(\.text) == rhs.points.map(\.text)
        }
    }

    var sections: [Section] {
        (payload["sections"]?.arrayValue ?? []).map { section in
            Section(
                id: section["id"]?.stringValue ?? "",
                title: section["title"]?.stringValue ?? "",
                points: (section["points"]?.arrayValue ?? []).map { point in
                    // LLM/import shape may carry bare strings.
                    if let text = point.stringValue { return (UUID().uuidString, text) }
                    return (point["id"]?.stringValue ?? "",
                            point["text"]?.stringValue ?? "")
                })
        }
    }

    var pointCount: Int { sections.reduce(0) { $0 + $1.points.count } }
    var filledPointCount: Int {
        sections.reduce(0) {
            $0 + $1.points.filter {
                !$0.text.trimmingCharacters(in: .whitespaces).isEmpty
            }.count
        }
    }
    /// Web cheatSheetExceedsPageBudget.
    var exceedsPageBudget: Bool {
        sections.count > Self.maxSections
            || pointCount > Self.maxSections * Self.maxPointsPerSection
            || sections.contains { $0.points.count > Self.maxPointsPerSection }
    }

    static func new(title: String, subject: String, now: Double) -> CheatSheetModel {
        func section() -> JSONValue {
            .object([
                "id": .string(UUID().uuidString), "title": .string(""),
                "points": .array([.object([
                    "id": .string(UUID().uuidString), "text": .string(""),
                ])]),
            ])
        }
        return CheatSheetModel(payload: .object([
            "id": .string(UUID().uuidString),
            "title": .string(title.trimmingCharacters(in: .whitespaces).isEmpty
                             ? "Untitled cheat sheet" : title),
            "subject": .string(subject), "color": .string(colors[0]),
            "sections": .array((0..<starterSections).map { _ in section() }),
            "createdAt": .number(now), "updatedAt": .number(now),
        ]))
    }

    mutating func set(_ key: String, _ value: JSONValue?) { payload.set(key, value) }
    mutating func setSections(_ sections: [Section]) {
        payload.set("sections", .array(sections.map { section in
            .object([
                "id": .string(section.id), "title": .string(section.title),
                "points": .array(section.points.map {
                    .object(["id": .string($0.id), "text": .string($0.text)])
                }),
            ])
        }))
    }
}

// MARK: - Progress (web CourseProgress / ModuleProgress shapes)

enum CourseProgressLogic {
    /// Web READ_COMPLETE_THRESHOLD / bucketReadFraction (courses.ts).
    static let readCompleteThreshold = 0.9
    static let shortContentDwellMs: Double = 3000

    static func bucketReadFraction(_ fraction: Double) -> Double {
        (min(1, max(0, fraction)) * 20).rounded(.down) / 20
    }
    static func contentFitsViewport(contentHeight: Double,
                                    viewportHeight: Double) -> Bool {
        contentHeight <= viewportHeight + 1
    }
    static func readFraction(viewportBottom: Double, elementTop: Double,
                             elementHeight: Double) -> Double {
        guard elementHeight > 0 else { return 0 }
        return min(1, max(0, (viewportBottom - elementTop) / elementHeight))
    }

    struct Stats: Equatable {
        var lessons = 0
        var completedLessons = 0
        var questions = 0
        var answered = 0
        var percent = 0
        var due = 0
        var assessments = 0
        var passedAssessments = 0
    }

    /// Port of web courseStats: reading credit (completed = 1,
    /// in-progress = readFraction) drives percent, not question count.
    static func stats(course: CourseModel, progress: JSONValue?,
                      now: Double) -> Stats {
        var stats = Stats()
        var readingCredit = 0.0
        let lessonProgress = progress?["lessons"]?.objectValue ?? [:]
        let questionStats = progress?["questionStats"]?.objectValue ?? [:]
        for entry in course.allLessons {
            stats.lessons += 1
            let state = lessonProgress[entry.lesson.id]
            let status = state?["status"]?.stringValue ?? "not-started"
            if status == "completed" {
                stats.completedLessons += 1
                readingCredit += 1
            } else if status == "in-progress" {
                readingCredit += min(1, max(0, state?["readFraction"]?.numberValue ?? 0))
            }
            stats.questions += entry.lesson.questions.count
            for question in entry.lesson.questions {
                stats.answered += Int(questionStats[question.id]?["attempts"]?
                    .numberValue ?? 0)
                let card = state?["srs"]?[question.id]
                if card == nil || (card?["due"]?.numberValue ?? 0) <= now {
                    stats.due += 1
                }
            }
        }
        for assessment in course.assessments {
            stats.assessments += 1
            let attempts = progress?["assessments"]?[assessment.id]?.arrayValue ?? []
            if attempts.contains(where: { $0["passed"]?.boolValue == true }) {
                stats.passedAssessments += 1
            }
        }
        stats.percent = Int((readingCredit / Double(max(stats.lessons, 1)) * 100).rounded())
        return stats
    }

    static func nextLessonID(course: CourseModel, progress: JSONValue?) -> String? {
        let lessonProgress = progress?["lessons"]?.objectValue ?? [:]
        return course.allLessons.first {
            lessonProgress[$0.lesson.id]?["status"]?.stringValue != "completed"
        }?.lesson.id
    }
}

// MARK: - Reading highlights (web reading-highlights.ts)

struct ReadingHighlightModel: Identifiable, Equatable {
    var payload: JSONValue
    var id: String { payload["id"]?.stringValue ?? "" }
    var documentType: String { payload["documentType"]?.stringValue ?? "" }
    var documentId: String { payload["documentId"]?.stringValue ?? "" }
    var locationId: String { payload["locationId"]?.stringValue ?? "" }
    var quote: String { payload["quote"]?.stringValue ?? "" }
    var prefix: String { payload["prefix"]?.stringValue ?? "" }
    var suffix: String { payload["suffix"]?.stringValue ?? "" }
    var startOffset: Int { Int(payload["startOffset"]?.numberValue ?? 0) }
    var createdAt: Double { payload["createdAt"]?.numberValue ?? 0 }
}

enum ReadingHighlights {
    static func normalize(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Web createReadingHighlightAnchor: 80-char context either side.
    static func anchor(before: String, selected: String, after: String)
        -> (quote: String, prefix: String, suffix: String, startOffset: Int)? {
        let quote = normalize(selected)
        guard !quote.isEmpty else { return nil }
        return (quote,
                String(normalize(before).suffix(80)),
                String(normalize(after).prefix(80)),
                normalize(before).count)
    }

    /// Web locateReadingHighlight: best context score wins, distance to
    /// the recorded offset breaks ties. Offsets are character offsets in
    /// the normalized text.
    static func locate(content: String, quote rawQuote: String, prefix: String,
                       suffix: String, startOffset: Int) -> (start: Int, end: Int)? {
        let text = Array(normalize(content))
        let quote = Array(normalize(rawQuote))
        guard !quote.isEmpty, quote.count <= text.count else { return nil }
        var candidates: [Int] = []
        for start in 0...(text.count - quote.count)
        where Array(text[start..<(start + quote.count)]) == quote {
            candidates.append(start)
        }
        guard !candidates.isEmpty else { return nil }
        func contextScore(_ start: Int) -> Int {
            let before = String(text[max(0, start - 80)..<start])
            let after = String(text[(start + quote.count)..<min(text.count, start + quote.count + 80)])
            return commonSuffixLength(prefix, normalize(before))
                + commonPrefixLength(suffix, normalize(after))
        }
        let best = candidates.reduce(candidates[0]) { best, candidate in
            let candidateScore = contextScore(candidate)
            let bestScore = contextScore(best)
            if candidateScore != bestScore {
                return candidateScore > bestScore ? candidate : best
            }
            return abs(candidate - startOffset) < abs(best - startOffset)
                ? candidate : best
        }
        return (best, best + quote.count)
    }

    private static func commonSuffixLength(_ a: String, _ b: String) -> Int {
        var length = 0
        let aChars = Array(a), bChars = Array(b)
        while length < aChars.count, length < bChars.count,
              aChars[aChars.count - length - 1] == bChars[bChars.count - length - 1] {
            length += 1
        }
        return length
    }
    private static func commonPrefixLength(_ a: String, _ b: String) -> Int {
        var length = 0
        let aChars = Array(a), bChars = Array(b)
        while length < aChars.count, length < bChars.count,
              aChars[length] == bChars[length] {
            length += 1
        }
        return length
    }
}
