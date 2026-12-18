import XCTest
@testable import Knowly

/// Phase 4 golden tests: expected values captured from web behavior
/// (content-blocks.ts, courses.ts, course/module-schema.ts,
/// module-markdown.tsx URL + line-break rules, reading-highlights.ts,
/// cheat-sheets.ts), plus a trimmed real CSanSci course fixture.
final class Phase4GoldenTests: XCTestCase {
    private let now: Double = 1_700_000_000_000

    private func fixtureData(_ name: String) throws -> Data {
        let bundle = Bundle(for: Phase4GoldenTests.self)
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

    // MARK: Block types

    func testSeventeenBlockTypes() {
        XCTAssertEqual(CourseBlockType.allCases.count, 17)
        XCTAssertEqual(ContentBlocks.structuredTypes.map(\.rawValue), [
            "timeline", "worked-problem", "comparison-table", "flowchart",
            "chart", "reading-passage", "vocabulary", "formula",
            "mind-map", "scenario",
        ])
        for type in ContentBlocks.structuredTypes {
            let block = CourseBlockModel.new(type: type)
            XCTAssertEqual(
                ContentBlocks.validationErrors(for: block.payload), [],
                "\(type.rawValue) default must validate")
        }
    }

    func testBlockValidationErrors() {
        let missing = JSONValue.object([
            "id": .string("b1"), "type": .string("timeline"),
        ])
        XCTAssertEqual(ContentBlocks.validationErrors(for: missing),
                       ["content: a \"timeline\" block needs a \"content\" object"])
        let chart = JSONValue.object([
            "id": .string("b2"), "type": .string("chart"),
            "content": .object([
                "chartType": .string("bar"),
                "labels": .strings(["A", "B"]),
                "values": .array([.number(1)]),
            ]),
        ])
        XCTAssertTrue(ContentBlocks.validationErrors(for: chart)
            .contains("content.values: chart labels and values must have the same length"))
        let unknown = JSONValue.object([
            "id": .string("b3"), "type": .string("hologram"),
            "content": .object(["x": .number(1)]),
        ])
        XCTAssertFalse(ContentBlocks.validationErrors(for: unknown).isEmpty)
        // Unknown types keep payload in the model (round-trip safe).
        XCTAssertEqual(CourseBlockModel(payload: unknown).content?["x"]?.numberValue, 1)
    }

    func testBuildContentNarrowing() {
        // Comparison rows pad to column count; stray fields drop.
        let built = ContentBlocks.buildContent(
            type: .comparisonTable,
            raw: .object([
                "columns": .strings(["A", "B"]),
                "rows": .array([.object([
                    "label": .string("Trait"), "cells": .strings(["only"]),
                ])]),
                "passage": .string("stray"),
            ]))
        XCTAssertEqual(built["rows"]?.arrayValue?.first?["cells"]?.stringArray,
                       ["only", ""])
        XCTAssertNil(built["passage"])
        // Chart questions drop line ranges.
        let chart = ContentBlocks.buildContent(
            type: .chart,
            raw: .object([
                "chartType": .string("bar"), "labels": .strings(["A", "B"]),
                "values": .array([.number(1), .number(2)]),
                "questions": .array([.object([
                    "question": .string("Q"), "options": .strings(["A", "B"]),
                    "answer": .string("A"), "lineStart": .number(2),
                ])]),
            ]))
        XCTAssertNil(chart["questions"]?.arrayValue?.first?["lineStart"])
        // Activity deck id rides in markdown.
        let blocks = ContentBlocks.buildBlocks([.object([
            "type": .string("activity"), "deckId": .string("deck-9"),
        ])])
        XCTAssertEqual(blocks.first?["markdown"]?.stringValue, "deck-9")
        XCTAssertNotNil(blocks.first?["id"]?.stringValue)
    }

    // MARK: Markdown

    func testSingleLineBreaksAreBreaks() {
        let blocks = MarkdownParser.parse("line one\nline two\n\nnew para")
        XCTAssertEqual(blocks.count, 2)
        guard case .paragraph(let inline) = blocks[0] else {
            return XCTFail("expected paragraph")
        }
        XCTAssertTrue(inline.contains(.lineBreak))
        XCTAssertEqual(MarkdownParser.plainText(inline),
                       "line one\nline two")
    }

    func testMarkdownStructures() {
        let blocks = MarkdownParser.parse(
            "# Title\n\n- one\n- [x] done\n- [ ] todo\n\n"
            + "> quoted\n\n```swift\nlet x = 1\n```\n\n---\n\n"
            + "| A | B |\n| :- | -: |\n| 1 | 2 |")
        XCTAssertEqual(blocks.count, 6)
        guard case .heading(1, _) = blocks[0],
              case .list(false, let items) = blocks[1],
              case .blockquote = blocks[2],
              case .code("let x = 1", "swift") = blocks[3],
              case .thematicBreak = blocks[4],
              case .table(let header, let rows, let alignments) = blocks[5]
        else { return XCTFail("unexpected blocks: \(blocks)") }
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[1].checked, true)
        XCTAssertEqual(items[2].checked, false)
        XCTAssertEqual(header.count, 2)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(alignments, ["left", "right"])
    }

    func testInlineFormattingAndHTMLStripping() {
        let inline = MarkdownParser.parseInline(
            "A **bold** and *italic* and `code` and ~~gone~~ "
            + "<script>alert(1)</script>end")
        let plain = MarkdownParser.plainText(inline)
        XCTAssertEqual(plain, "A bold and italic and code and gone alert(1)end")
        XCTAssertFalse(plain.contains("<"))
    }

    func testURLPolicyMatchesWeb() {
        // Links
        XCTAssertEqual(MarkdownURL.transform("https://example.com", isImage: false),
                       "https://example.com")
        XCTAssertEqual(MarkdownURL.transform("http://example.com", isImage: false), "")
        XCTAssertEqual(MarkdownURL.transform("javascript:alert(1)", isImage: false), "")
        XCTAssertEqual(MarkdownURL.transform("data:text/html,x", isImage: false), "")
        XCTAssertEqual(MarkdownURL.transform("//evil.example", isImage: false), "")
        XCTAssertEqual(MarkdownURL.transform("/\\evil.example", isImage: false), "")
        XCTAssertEqual(MarkdownURL.transform("mailto:a@b.c", isImage: false),
                       "mailto:a@b.c")
        XCTAssertEqual(MarkdownURL.transform("#anchor", isImage: false), "#anchor")
        XCTAssertEqual(MarkdownURL.transform("guide.md", isImage: false), "guide.md")
        // Images: external blocked entirely
        XCTAssertEqual(MarkdownURL.transform("https://evil.example/x.png", isImage: true), "")
        XCTAssertEqual(MarkdownURL.transform("images/cell.png", isImage: true),
                       "images/cell.png")
        XCTAssertEqual(MarkdownURL.transform("data:image/png;base64,AAAA", isImage: true),
                       "data:image/png;base64,AAAA")
        XCTAssertEqual(MarkdownURL.transform("data:image/svg+xml;base64,AAAA", isImage: true), "")
        // Blocked link degrades to text in the parser.
        let inline = MarkdownParser.parseInline(
            "[click](javascript:alert(1)) and [ok](https://example.com)")
        XCTAssertEqual(MarkdownParser.plainText(inline), "click and ok")
        let links = inline.filter {
            if case .link = $0 { return true }
            return false
        }
        XCTAssertEqual(links.count, 1)
    }

    func testMathDelimitersAndCurrencyGuard() {
        let inline = MarkdownParser.parseInline(
            "Pay $5 or $6 total, but $x^2$ is math and \\(y+1\\) too.")
        let maths = inline.compactMap { node -> String? in
            if case .math(let source, _) = node { return source }
            return nil
        }
        XCTAssertEqual(maths, ["x^2", "y+1"])
        let display = MarkdownParser.parse("$$E = mc^2$$")
        XCTAssertEqual(display, [.displayMath("E = mc^2")])
        // Unterminated opener stays literal.
        let literal = MarkdownParser.parseInline("cost is $5")
        XCTAssertEqual(MarkdownParser.plainText(literal), "cost is $5")
    }

    func testLatexUnicodeRendering() {
        XCTAssertEqual(LatexText.render("x^2 + y^2 = z^2"), "x² + y² = z²")
        XCTAssertEqual(LatexText.render("\\frac{d}{t}"), "(d)/(t)")
        XCTAssertEqual(LatexText.render("\\sqrt{b^2 - 4ac}"), "√(b² - 4ac)")
        XCTAssertEqual(LatexText.render("\\alpha + \\beta \\leq \\pi"),
                       "α + β ≤ π")
        XCTAssertEqual(LatexText.render("a_{n+1}"), "aₙ₊₁")
        XCTAssertEqual(LatexText.render("\\sin\\theta"), "sinθ")
        XCTAssertEqual(LatexText.render("v = \\frac{d}{t}"), "v = (d)/(t)")
        // Unknown commands keep their name, never silently dropped.
        XCTAssertTrue(LatexText.render("\\frobnicate{x}").contains("frobnicate"))
    }

    // MARK: Progress logic (courses.ts)

    func testReadFractionBucketAndThreshold() {
        XCTAssertEqual(CourseProgressLogic.bucketReadFraction(0), 0)
        XCTAssertEqual(CourseProgressLogic.bucketReadFraction(0.53), 0.5)
        XCTAssertEqual(CourseProgressLogic.bucketReadFraction(0.97), 0.95)
        XCTAssertEqual(CourseProgressLogic.bucketReadFraction(2), 1)
        XCTAssertEqual(CourseProgressLogic.readCompleteThreshold, 0.9)
        XCTAssertTrue(CourseProgressLogic.contentFitsViewport(
            contentHeight: 600, viewportHeight: 600))
        XCTAssertEqual(CourseProgressLogic.readFraction(
            viewportBottom: 500, elementTop: 0, elementHeight: 1000), 0.5)
    }

    func testCourseStatsReadingCredit() {
        let course = CourseModel(payload: .object([
            "id": .string("c1"), "title": .string("Course"),
            "modules": .array([.object([
                "id": .string("m1"), "title": .string("M"),
                "lessons": .array([
                    .object(["id": .string("l1"), "title": .string("L1"),
                             "blocks": .array([]),
                             "questions": .array([.object([
                                "id": .string("q1"),
                                "type": .string("flashcard"),
                                "question": .string("Q"),
                                "answer": .string("A"),
                             ])])]),
                    .object(["id": .string("l2"), "title": .string("L2"),
                             "blocks": .array([]), "questions": .array([])]),
                ]),
                "quiz": .object([
                    "id": .string("a1"), "title": .string("Quiz"),
                    "passingScore": .number(80), "questions": .array([]),
                ]),
            ])]),
        ]))
        let progress: JSONValue = .object([
            "lessons": .object([
                "l1": .object(["status": .string("completed"),
                               "readFraction": .number(1),
                               "srs": .object([:])]),
                "l2": .object(["status": .string("in-progress"),
                               "readFraction": .number(0.5),
                               "srs": .object([:])]),
            ]),
            "questionStats": .object([
                "q1": .object(["attempts": .number(2),
                               "correct": .number(1)]),
            ]),
            "assessments": .object([
                "a1": .array([.object(["passed": .bool(true)])]),
            ]),
        ])
        let stats = CourseProgressLogic.stats(course: course,
                                              progress: progress, now: now)
        XCTAssertEqual(stats.lessons, 2)
        XCTAssertEqual(stats.completedLessons, 1)
        XCTAssertEqual(stats.percent, 75) // (1 + 0.5) / 2
        XCTAssertEqual(stats.answered, 2)
        XCTAssertEqual(stats.due, 1) // no SRS card = new = due
        XCTAssertEqual(stats.passedAssessments, 1)
        XCTAssertEqual(CourseProgressLogic.nextLessonID(
            course: course, progress: progress), "l2")
    }

    // MARK: Highlights (reading-highlights.ts)

    func testHighlightAnchorAndLocate() {
        let text = "The cell is small. The cell holds parts. "
            + "Each part has a job in the cell."
        let anchor = ReadingHighlights.anchor(
            before: "The cell is small. The cell holds parts. ",
            selected: "Each part",
            after: " has a job in the cell.")
        XCTAssertEqual(anchor?.quote, "Each part")
        XCTAssertEqual(anchor?.startOffset, 40)
        let located = ReadingHighlights.locate(
            content: text, quote: "the cell",
            prefix: "small.", suffix: "holds parts", startOffset: 18)
        // Case-sensitive like web indexOf: "The cell" ≠ "the cell" here,
        // only the final lowercase occurrence matches.
        XCTAssertNotNil(located)
        let repeated = "cat dog cat bird cat"
        let best = ReadingHighlights.locate(
            content: repeated, quote: "cat", prefix: "dog",
            suffix: "bird", startOffset: 8)
        XCTAssertEqual(best?.start, 8)
        XCTAssertNil(ReadingHighlights.locate(
            content: repeated, quote: "zebra", prefix: "", suffix: "",
            startOffset: 0))
    }

    // MARK: Import builders

    func testBuildCourseFromSampleShape() {
        let json = """
        {"title":"Cell Biology","subject":"Biology","color":"red",
         "modules":[{"title":"M1","lessons":[{"title":"L1",
           "blocks":[{"type":"markdown","markdown":"# Hi\\nthere"},
                     {"type":"formula","content":{"latex":"v=\\\\frac{d}{t}",
                      "variables":[{"symbol":"v","meaning":"speed"}]}}],
           "questions":[{"type":"true-false","question":"Cells live?",
                         "answer":"true"}]}],
          "quiz":{"title":"Quiz","questions":[]}}],
         "finalExam":{"title":"Final","passingScore":70,"questions":[]}}
        """
        let (course, outcome) = CourseStore.buildCourse(fromJSON: json,
                                                        now: now)
        XCTAssertTrue(outcome.ok, outcome.errors.joined(separator: "; "))
        let built = try! XCTUnwrap(course)
        XCTAssertEqual(built.title, "Cell Biology")
        XCTAssertEqual(built.emoji, "📘") // web default
        XCTAssertNotEqual(built.color, "red") // unsafe colour dropped
        XCTAssertEqual(built.allLessons.count, 1)
        XCTAssertEqual(built.allLessons[0].lesson.blocks.count, 2)
        XCTAssertEqual(built.allLessons[0].lesson.questions[0].answer, "True")
        XCTAssertEqual(built.assessments.count, 2)
        XCTAssertFalse(built.id.isEmpty)
    }

    func testBuildCourseRejectsBadBlock() {
        let json = """
        {"title":"Bad","modules":[{"title":"M","lessons":[{"title":"L",
         "blocks":[{"type":"chart","content":{"chartType":"bar",
           "labels":["A"],"values":[1,2]}}],"questions":[]}]}]}
        """
        let (course, outcome) = CourseStore.buildCourse(fromJSON: json,
                                                        now: now)
        XCTAssertNil(course)
        XCTAssertTrue(outcome.errors.contains {
            $0.contains("chart labels and values")
        }, outcome.errors.joined(separator: "; "))
    }

    func testBuildModuleDefaults() {
        let json = """
        {"title":"Photosynthesis","subject":"Biology",
         "blocks":[{"type":"markdown","markdown":"Leaves."}],
         "questions":[]}
        """
        let (module, outcome) = CourseStore.buildModule(fromJSON: json,
                                                        now: now)
        XCTAssertTrue(outcome.ok, outcome.errors.joined(separator: "; "))
        let built = try! XCTUnwrap(module)
        XCTAssertEqual(built.difficulty, 2)
        XCTAssertEqual(built.estimatedMinutes, 15)
        XCTAssertEqual(built.emoji, "📘")
        XCTAssertTrue(outcome.warnings.contains {
            $0.contains("defaulting to Core")
        })
    }

    func testCSanSciFixtureImports() throws {
        let data = try fixtureData("csansci-science-trimmed")
        let json = String(decoding: data, as: UTF8.self)
        let (course, outcome) = CourseStore.buildCourse(fromJSON: json,
                                                        now: now)
        XCTAssertTrue(outcome.ok, outcome.errors.prefix(5)
            .joined(separator: "; "))
        let built = try XCTUnwrap(course)
        XCTAssertFalse(built.allLessons.isEmpty)
        let blockTypes = Set(built.allLessons.flatMap {
            $0.lesson.blocks.map(\.typeRaw)
        })
        XCTAssertTrue(blockTypes.contains("markdown"))
        XCTAssertTrue(blockTypes.contains("vocabulary"))
        // Every block in the real fixture renders through the parser.
        for entry in built.allLessons {
            for block in entry.lesson.blocks
            where block.type == .markdown {
                XCTAssertFalse(MarkdownParser.parse(
                    block.markdown ?? "").isEmpty)
            }
        }
    }

    // MARK: Cheat sheets

    func testCheatSheetBudgetAndDefaults() {
        let sheet = CheatSheetModel.new(title: "Trig", subject: "Math",
                                        now: now)
        XCTAssertEqual(sheet.sections.count, 3)
        XCTAssertFalse(sheet.exceedsPageBudget)
        var big = sheet
        big.setSections((0..<21).map {
            .init(id: "s\($0)", title: "S", points: [("p\($0)", "x")])
        })
        XCTAssertTrue(big.exceedsPageBudget)
    }

    // MARK: Real persistence

    @MainActor
    func testCourseStorePersistenceRoundTrip() async throws {
        let persistence = PersistenceController(inMemory: true)
        let store = CoreDataLibraryStore(persistence: persistence)
        let courses = CourseStore(store: store)
        await courses.load()

        let course = await courses.createCourse(title: "Bio",
                                                subject: "Science")
        let lessonID = try XCTUnwrap(course.allLessons.first?.lesson.id)
        await courses.openLesson(courseID: course.id, lessonID: lessonID)
        await courses.recordReadFraction(courseID: course.id,
                                         lessonID: lessonID, fraction: 0.53)
        // Fraction only grows: a smaller later value is ignored.
        await courses.recordReadFraction(courseID: course.id,
                                         lessonID: lessonID, fraction: 0.2)
        let question = QuestionModel(
            id: "q1", type: .multipleChoice, prompt: "Q?", answer: "A")
        await courses.recordCheckpoint(courseID: course.id,
                                       lessonID: lessonID,
                                       question: question, correct: true)
        let added = await courses.addHighlight(
            documentType: "course", documentID: course.id,
            locationID: "\(lessonID)/b1",
            blockPlainText: "Mitochondria make ATP in cells.",
            selected: "make ATP")
        XCTAssertTrue(added)

        let module = await courses.createModule(title: "Cells",
                                                subject: "Science")
        await courses.recordModuleQuestion(moduleID: module.id,
                                           question: question,
                                           correct: false)
        let sheet = await courses.createCheatSheet(title: "Trig",
                                                   subject: "Math")

        // Phase 3 residual keys must survive Phase 4 writes and vice versa.
        let learning = LearningStore(store: store)
        await learning.load()
        await learning.setDailyNewCardCap(9)

        let reloaded = CourseStore(store: store)
        await reloaded.load()
        XCTAssertEqual(reloaded.course(id: course.id)?.title, "Bio")
        let progress = try XCTUnwrap(reloaded.progress(courseID: course.id))
        XCTAssertEqual(progress["lessons"]?[lessonID]?["readFraction"]?
            .numberValue, 0.5)
        XCTAssertEqual(progress["questionStats"]?["q1"]?["attempts"]?
            .numberValue, 1)
        XCTAssertNotNil(progress["lessons"]?[lessonID]?["srs"]?["q1"])
        XCTAssertEqual(reloaded.highlights.count, 1)
        XCTAssertEqual(reloaded.highlights.first?.quote, "make ATP")
        XCTAssertEqual(reloaded.module(id: module.id)?.title, "Cells")
        XCTAssertEqual(reloaded.progress(moduleID: module.id)?
            ["questionStats"]?["q1"]?["correct"]?.numberValue, 0)
        XCTAssertEqual(reloaded.cheatSheet(id: sheet.id)?.title, "Trig")

        let reloadedLearning = LearningStore(store: store)
        await reloadedLearning.load()
        XCTAssertEqual(reloadedLearning.srsConfig.dailyNewCardCap, 9)

        // Snapshot (backup export) carries all three collections.
        let snapshot = try await store.snapshot()
        XCTAssertEqual(snapshot.state["courses"]?.arrayValue?.count, 1)
        XCTAssertEqual(snapshot.state["modules"]?.arrayValue?.count, 1)
        XCTAssertEqual(snapshot.state["cheatSheets"]?.arrayValue?.count, 1)
        XCTAssertEqual(snapshot.state["readingHighlights"]?
            .arrayValue?.count, 1)
    }

    @MainActor
    func testAssessmentRecordingCapsAndPasses() async throws {
        let persistence = PersistenceController(inMemory: true)
        let store = CoreDataLibraryStore(persistence: persistence)
        let courses = CourseStore(store: store)
        await courses.load()
        let course = await courses.createCourse(title: "Bio",
                                                subject: "Science")
        let assessment = CourseAssessmentModel(payload: .object([
            "id": .string("a1"), "title": .string("Quiz"),
            "passingScore": .number(50), "questions": .array([]),
        ]))
        let q1 = QuestionModel(id: "q1", type: .flashcard,
                               prompt: "Q", answer: "A")
        let q2 = QuestionModel(id: "q2", type: .flashcard,
                               prompt: "Q", answer: "A")
        let result = await courses.recordAssessment(
            courseID: course.id, assessment: assessment,
            answers: [(q1, true), (q2, false)], durationMs: 1000)
        XCTAssertEqual(result["percentage"]?.numberValue, 50)
        XCTAssertEqual(result["passed"]?.boolValue, true)
        for _ in 0..<25 {
            _ = await courses.recordAssessment(
                courseID: course.id, assessment: assessment,
                answers: [(q1, true)], durationMs: 1)
        }
        let attempts = courses.progress(courseID: course.id)?
            ["assessments"]?["a1"]?.arrayValue ?? []
        XCTAssertEqual(attempts.count, 20)
    }
}
