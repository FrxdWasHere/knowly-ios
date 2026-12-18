import CoreGraphics
import Foundation

/// Print Studio layout engine (Phase 6). Pure geometry + pagination,
/// golden-tested (Phase6GoldenTests): the same page model drives the
/// light-paper preview, the vector PDF, the system print dialog and
/// the DOCX export, so what Fred previews is what prints.
/// Papers are ALWAYS light (Fred rule), in preview and export alike;
/// only the chrome around the sheet follows app mode.
///
/// Paper geometry mirrors web print-options.ts PAPER_MM (the single
/// source of truth there): A4 210x297, Letter 215.9x279.4 (8.5x11in),
/// A5 148x210, Legal 215.9x355.6. Points = mm * 72 / 25.4.
enum PrintPaper: String, CaseIterable, Identifiable {
    case a4, letter, a5, legal
    var id: String { rawValue }
    var label: String {
        switch self {
        case .a4: return "A4"
        case .letter: return "US Letter"
        case .a5: return "A5"
        case .legal: return "Legal"
        }
    }
    var sizeMM: (width: Double, height: Double) {
        switch self {
        case .a4: return (210, 297)
        case .letter: return (215.9, 279.4)
        case .a5: return (148, 210)
        case .legal: return (215.9, 355.6)
        }
    }
    var sizePoints: CGSize {
        CGSize(width: sizeMM.width * 72 / 25.4,
               height: sizeMM.height * 72 / 25.4)
    }
}

enum PrintLayoutKind: String, CaseIterable, Identifiable {
    case flashcards, exam, cheatSheet, course, module
    var id: String { rawValue }
    var label: String {
        switch self {
        case .flashcards: return "Flashcard sheets"
        case .exam: return "Exam"
        case .cheatSheet: return "Cheat sheet"
        case .course: return "Course"
        case .module: return "Module"
        }
    }
}

enum FlashcardBackMode: String, CaseIterable, Identifiable {
    /// Fronts and backs on separate pages, backs mirrored
    /// horizontally so long-edge duplex flip aligns each back
    /// behind its front.
    case duplex
    /// Fronts page, then backs page in reading order (single-sided
    /// printing / cutting apart).
    case separate
    /// Front and back side by side on the same sheet.
    case sideBySide
    var id: String { rawValue }
    var label: String {
        switch self {
        case .duplex: return "Duplex (long-edge flip)"
        case .separate: return "Separate front/back pages"
        case .sideBySide: return "Front and back side by side"
        }
    }
}

struct PrintOptions: Equatable {
    var paper: PrintPaper = .a4
    var landscape = false
    /// Margin in millimetres, web default 12.7 (half inch), 0...50.
    var marginMM: Double = 12.7
    var cardsPerPage = 8
    var backMode: FlashcardBackMode = .duplex
    var cutGuides = true
    var includeAnswerKey = true
    var fontSizePt: Double = 11
    var columns = 1

    var pageSize: CGSize {
        let size = paper.sizePoints
        return landscape ? CGSize(width: size.height, height: size.width)
            : size
    }
    var marginPoints: CGFloat {
        CGFloat(min(max(marginMM, 0), 50) * 72 / 25.4)
    }
    var contentRect: CGRect {
        let size = pageSize
        let margin = marginPoints
        return CGRect(x: margin, y: margin,
                      width: max(0, size.width - margin * 2),
                      height: max(0, size.height - margin * 2))
    }
}

/// One printable block. Text is plain (Markdown already flattened by
/// the document builders); the PDF renderer draws it as vector text.
enum PrintBlock: Equatable {
    case title(String)
    case heading(String)
    case paragraph(String)
    case bullet(String)
    case question(number: Int, prompt: String, options: [String],
                  answerLines: Int)
    case answerKeyLine(number: Int, answer: String)
    case rule

    var text: String {
        switch self {
        case .title(let text), .heading(let text),
             .paragraph(let text), .bullet(let text):
            return text
        case .question(let number, let prompt, let options, _):
            return (["\(number). \(prompt)"] + options).joined(
                separator: "\n")
        case .answerKeyLine(let number, let answer):
            return "\(number). \(answer)"
        case .rule:
            return ""
        }
    }

    /// Deterministic height estimate in points at the given content
    /// width/font size. Deliberately font-metric-free so pagination
    /// is golden-testable off-device; the renderer wraps with the
    /// same character budget.
    func height(contentWidth: CGFloat, fontSize: Double) -> CGFloat {
        let lineHeight = CGFloat(fontSize * 1.35)
        func wrappedLines(_ text: String, size: Double) -> Int {
            let charsPerLine = max(
                8, Int(contentWidth / CGFloat(size * 0.52)))
            return text.split(separator: "\n", omittingEmptySubsequences: false)
                .reduce(0) { total, paragraph in
                    total + max(1, Int(ceil(
                        Double(paragraph.count) / Double(charsPerLine))))
                }
        }
        switch self {
        case .title(let text):
            return CGFloat(wrappedLines(text, size: fontSize * 1.8))
                * CGFloat(fontSize * 1.8 * 1.3) + 10
        case .heading(let text):
            return CGFloat(wrappedLines(text, size: fontSize * 1.25))
                * CGFloat(fontSize * 1.25 * 1.3) + 8
        case .paragraph(let text), .bullet(let text):
            return CGFloat(wrappedLines(text, size: fontSize))
                * lineHeight + 4
        case .question(_, let prompt, let options, let answerLines):
            var height = CGFloat(wrappedLines(prompt, size: fontSize))
                * lineHeight + 4
            for option in options {
                height += CGFloat(wrappedLines(option, size: fontSize))
                    * lineHeight
            }
            height += CGFloat(answerLines) * lineHeight * 1.6
            return height + 8
        case .answerKeyLine(_, let answer):
            return CGFloat(wrappedLines(answer, size: fontSize))
                * lineHeight + 2
        case .rule:
            return 10
        }
    }
}

struct PrintDocument: Equatable {
    var title: String
    var blocks: [PrintBlock]
}

/// A laid-out page: either flowed blocks or a flashcard grid.
struct PrintPage: Equatable, Identifiable {
    enum Content: Equatable {
        case flow([PrintBlock])
        case cards([PrintCardCell])
    }
    var number: Int
    var content: Content
    var id: Int { number }
}

struct PrintCardCell: Equatable, Identifiable {
    var index: Int
    var rect: CGRect
    var text: String
    var isBack: Bool
    var id: String { "\(index)-\(isBack ? "back" : "front")" }
}

enum PrintLayoutEngine {

    /// Flow pagination: greedy fit, a block taller than a whole page
    /// gets its own page (renderer clips/wraps inside it).
    static func paginate(document: PrintDocument,
                         options: PrintOptions) -> [PrintPage] {
        let content = options.contentRect
        var pages: [[PrintBlock]] = []
        var current: [PrintBlock] = []
        var used: CGFloat = 0
        for block in document.blocks {
            let height = block.height(contentWidth: content.width,
                                      fontSize: options.fontSizePt)
            if !current.isEmpty, used + height > content.height {
                pages.append(current)
                current = []
                used = 0
            }
            current.append(block)
            used += height
        }
        if !current.isEmpty || pages.isEmpty { pages.append(current) }
        return pages.enumerated().map {
            PrintPage(number: $0.offset + 1, content: .flow($0.element))
        }
    }

    /// Flashcard grid geometry. Columns derive from cardsPerPage:
    /// 1 -> 1x1, 2 -> 1x2, 4 -> 2x2, 6 -> 2x3, 8 -> 2x4,
    /// 9 -> 3x3, 12 -> 3x4, 16 -> 4x4 (portrait; landscape swaps).
    static func gridDimensions(cardsPerPage: Int,
                               landscape: Bool) -> (cols: Int, rows: Int) {
        let table: [Int: (Int, Int)] = [
            1: (1, 1), 2: (1, 2), 4: (2, 2), 6: (2, 3), 8: (2, 4),
            9: (3, 3), 12: (3, 4), 16: (4, 4),
        ]
        let dims = table[cardsPerPage] ?? (2, 4)
        return landscape ? (dims.1, dims.0) : dims
    }

    static let cardsPerPageOptions = [1, 2, 4, 6, 8, 9, 12, 16]

    /// Cell rects for one sheet, row-major from the content rect.
    static func cellRects(options: PrintOptions) -> [CGRect] {
        let content = options.contentRect
        let dims = gridDimensions(cardsPerPage: options.cardsPerPage,
                                  landscape: options.landscape)
        let cellWidth = content.width / CGFloat(dims.cols)
        let cellHeight = content.height / CGFloat(dims.rows)
        return (0..<(dims.cols * dims.rows)).map { index in
            let col = index % dims.cols
            let row = index / dims.cols
            return CGRect(x: content.minX + CGFloat(col) * cellWidth,
                          y: content.minY + CGFloat(row) * cellHeight,
                          width: cellWidth, height: cellHeight)
        }
    }

    /// Duplex mirroring: on the back sheet, the card that sat at
    /// column c sits at column (cols-1-c) so a long-edge flip puts
    /// it directly behind its front. Rows are unchanged.
    static func mirroredIndex(_ index: Int, cols: Int) -> Int {
        let col = index % cols
        let row = index / cols
        return row * cols + (cols - 1 - col)
    }

    /// Flashcard sheets from front/back text pairs.
    static func flashcardPages(cards: [(front: String, back: String)],
                               options: PrintOptions) -> [PrintPage] {
        let perPage = max(1, options.cardsPerPage)
        let rects = cellRects(options: options)
        let dims = gridDimensions(cardsPerPage: perPage,
                                  landscape: options.landscape)
        var pages: [PrintPage] = []
        var start = 0
        while start < cards.count || pages.isEmpty {
            let slice = Array(cards[start..<min(start + perPage,
                                                cards.count)])
            let fronts = slice.enumerated().map { offset, card in
                PrintCardCell(index: start + offset,
                              rect: rects[offset],
                              text: card.front, isBack: false)
            }
            switch options.backMode {
            case .sideBySide:
                // Front left half, back right half of each cell.
                let cells = slice.enumerated().flatMap { offset, card in
                    let rect = rects[offset]
                    let half = CGRect(x: rect.minX, y: rect.minY,
                                      width: rect.width / 2,
                                      height: rect.height)
                    let other = CGRect(x: rect.midX, y: rect.minY,
                                       width: rect.width / 2,
                                       height: rect.height)
                    return [
                        PrintCardCell(index: start + offset, rect: half,
                                      text: card.front, isBack: false),
                        PrintCardCell(index: start + offset, rect: other,
                                      text: card.back, isBack: true),
                    ]
                }
                pages.append(PrintPage(number: pages.count + 1,
                                       content: .cards(cells)))
            case .separate:
                pages.append(PrintPage(number: pages.count + 1,
                                       content: .cards(fronts)))
                let backs = slice.enumerated().map { offset, card in
                    PrintCardCell(index: start + offset,
                                  rect: rects[offset],
                                  text: card.back, isBack: true)
                }
                pages.append(PrintPage(number: pages.count + 1,
                                       content: .cards(backs)))
            case .duplex:
                pages.append(PrintPage(number: pages.count + 1,
                                       content: .cards(fronts)))
                let backs = slice.enumerated().map { offset, card in
                    PrintCardCell(
                        index: start + offset,
                        rect: rects[mirroredIndex(offset, cols: dims.cols)],
                        text: card.back, isBack: true)
                }
                pages.append(PrintPage(number: pages.count + 1,
                                       content: .cards(backs)))
            }
            start += perPage
            if cards.isEmpty { break }
        }
        return pages
    }

    /// Cut-guide segments: the grid lines extended 12pt past the
    /// content rect on each side (crop-mark style), plus cell
    /// borders are drawn by the renderer when guides are on.
    static func cutGuideSegments(options: PrintOptions)
        -> [(from: CGPoint, to: CGPoint)] {
        let content = options.contentRect
        let dims = gridDimensions(cardsPerPage: options.cardsPerPage,
                                  landscape: options.landscape)
        let bleed: CGFloat = 12
        var segments: [(CGPoint, CGPoint)] = []
        for col in 0...dims.cols {
            let x = content.minX
                + content.width * CGFloat(col) / CGFloat(dims.cols)
            segments.append((CGPoint(x: x, y: content.minY - bleed),
                             CGPoint(x: x, y: content.minY)))
            segments.append((CGPoint(x: x, y: content.maxY),
                             CGPoint(x: x, y: content.maxY + bleed)))
        }
        for row in 0...dims.rows {
            let y = content.minY
                + content.height * CGFloat(row) / CGFloat(dims.rows)
            segments.append((CGPoint(x: content.minX - bleed, y: y),
                             CGPoint(x: content.minX, y: y)))
            segments.append((CGPoint(x: content.maxX, y: y),
                             CGPoint(x: content.maxX + bleed, y: y)))
        }
        return segments
    }
}

// MARK: - Document builders (deck/course/module/cheat sheet -> paper)

enum PrintDocuments {

    /// Answers shuffle everywhere they are shown (Fred rule),
    /// including print: options are shuffled with a per-question
    /// deterministic seed so preview/PDF/DOCX agree.
    static func shuffledOptions(_ question: QuestionModel) -> [String] {
        var options = question.options
        guard options.count > 1 else { return options }
        var seed = UInt64(question.id.utf8.reduce(5381) {
            ($0 &* 33) &+ UInt64($1)
        })
        for index in stride(from: options.count - 1, through: 1,
                            by: -1) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let swap = Int(seed >> 33) % (index + 1)
            options.swapAt(index, swap)
        }
        return options
    }

    static func optionLines(_ question: QuestionModel) -> [String] {
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]
        switch question.type {
        case .multipleChoice, .multipleSelect:
            return shuffledOptions(question).enumerated().map {
                "\(letters[min($0.offset, letters.count - 1)]). \($0.element)"
            }
        case .trueFalse:
            return ["A. True", "B. False"]
        case .ordering:
            return shuffledOptions(
                QuestionModel(payload: {
                    var payload = question.payload
                    payload.set("options",
                                .strings(question.items ?? []))
                    return payload
                }())).enumerated().map {
                    "\(letters[min($0.offset, letters.count - 1)]). \($0.element)"
                }
        case .matching:
            let pairs = question.pairs ?? []
            let rights = pairs.map(\.right).sorted()
            return pairs.enumerated().map { offset, pair in
                "\(offset + 1). \(pair.left)    "
                    + "\(letters[min(offset, letters.count - 1)]). "
                    + (rights.indices.contains(offset)
                        ? rights[offset] : "")
            }
        case .wordBank:
            return ["Word bank: "
                    + (question.wordBank ?? []).joined(separator: " · ")]
        default:
            return []
        }
    }

    static func answerLines(for question: QuestionModel) -> Int {
        switch question.type {
        case .shortAnswer, .fillBlank, .flashcard: return 2
        default: return 0
        }
    }

    /// Exam paper + optional answer key section (web exam-print:
    /// name/date lines, instructions, points, shuffled options).
    static func exam(deck: DeckModel, options: PrintOptions,
                     studentName: String = "",
                     instructions: String = "") -> PrintDocument {
        var blocks: [PrintBlock] = [
            .title(deck.title),
            .paragraph([deck.subject,
                        "Name: \(studentName.isEmpty ? "________________" : studentName)",
                        "Date: ________________"]
                .filter { !$0.isEmpty }.joined(separator: "    ")),
        ]
        if !instructions.isEmpty {
            blocks.append(.paragraph(instructions))
        }
        blocks.append(.rule)
        for (index, question) in deck.questions.enumerated() {
            blocks.append(.question(
                number: index + 1, prompt: question.prompt,
                options: optionLines(question),
                answerLines: answerLines(for: question)))
        }
        if options.includeAnswerKey {
            blocks.append(.rule)
            blocks.append(.heading("Answer key"))
            for (index, question) in deck.questions.enumerated() {
                blocks.append(.answerKeyLine(
                    number: index + 1, answer: question.answer))
            }
        }
        return PrintDocument(title: deck.title, blocks: blocks)
    }

    static func flashcards(deck: DeckModel)
        -> [(front: String, back: String)] {
        deck.questions.map { question in
            let front = question.prompt
            var back = question.answer
            if let explanation = question.explanation,
               !explanation.isEmpty {
                back += "\n\n\(explanation)"
            }
            return (front, back)
        }
    }

    static func cheatSheet(_ sheet: CheatSheetModel) -> PrintDocument {
        var blocks: [PrintBlock] = [.title(sheet.title)]
        if !sheet.subject.isEmpty {
            blocks.append(.paragraph(sheet.subject))
        }
        for section in sheet.sections {
            if !section.title.isEmpty {
                blocks.append(.heading(section.title))
            }
            for point in section.points
            where !point.text.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty {
                blocks.append(.bullet(point.text))
            }
        }
        return PrintDocument(title: sheet.title, blocks: blocks)
    }

    /// Flatten a content block to paper text. Structured blocks
    /// render their essential text (formula latex, vocabulary
    /// entries, timeline events, table rows); media blocks name
    /// their caption/alt instead of embedding raster data, so the
    /// PDF stays vector (disclosed in docs/phase6).
    static func blockText(_ block: CourseBlockModel) -> [PrintBlock] {
        if let markdown = block.markdown, !markdown.isEmpty {
            return markdownBlocks(markdown)
        }
        let content = block.content
        switch block.typeRaw {
        case "callout":
            var blocks: [PrintBlock] = []
            if let title = block.title, !title.isEmpty {
                blocks.append(.heading(title))
            }
            if let markdown = content?["markdown"]?.stringValue {
                blocks += markdownBlocks(markdown)
            }
            return blocks
        case "formula":
            let latex = content?["latex"]?.stringValue ?? ""
            var blocks: [PrintBlock] = [.paragraph(latex)]
            for variable in content?["variables"]?.arrayValue ?? [] {
                blocks.append(.bullet(
                    "\(variable["symbol"]?.stringValue ?? "") — "
                    + "\(variable["meaning"]?.stringValue ?? "")"))
            }
            return blocks
        case "vocabulary":
            return (content?["entries"]?.arrayValue ?? []).map { entry in
                .bullet("\(entry["word"]?.stringValue ?? "") — "
                        + "\(entry["definition"]?.stringValue ?? "")")
            }
        case "timeline":
            return (content?["events"]?.arrayValue ?? []).map { event in
                .bullet("\(event["date"]?.stringValue ?? "") — "
                        + "\(event["label"]?.stringValue ?? "")")
            }
        case "comparison-table":
            var blocks: [PrintBlock] = []
            let headers = content?["headers"]?.stringArray ?? []
            if !headers.isEmpty {
                blocks.append(.paragraph(headers.joined(separator: " | ")))
            }
            for row in content?["rows"]?.arrayValue ?? [] {
                let cells = row["cells"]?.stringArray ?? []
                blocks.append(.bullet(
                    ([row["label"]?.stringValue ?? ""] + cells)
                        .joined(separator: " | ")))
            }
            return blocks
        case "worked-problem":
            var blocks: [PrintBlock] = []
            if let problem = content?["problem"]?.stringValue {
                blocks.append(.paragraph(problem))
            }
            for step in content?["steps"]?.arrayValue ?? [] {
                blocks.append(.bullet(
                    "\(step["title"]?.stringValue ?? "") "
                    + "\(step["body"]?.stringValue ?? "")"))
            }
            if let answer = content?["answer"]?.stringValue {
                blocks.append(.paragraph("Answer: \(answer)"))
            }
            return blocks
        case "image", "video", "audio", "embed":
            let caption = block.caption ?? block.alt ?? block.title ?? ""
            return caption.isEmpty ? []
                : [.paragraph("[\(block.typeRaw)] \(caption)")]
        default:
            if let title = block.title, !title.isEmpty {
                return [.heading(title)]
            }
            return []
        }
    }

    /// Minimal Markdown flattening for paper: headings, bullets,
    /// paragraphs; inline markers stripped. The on-screen reader
    /// keeps the full Markdown engine; paper is text-first.
    static func markdownBlocks(_ markdown: String) -> [PrintBlock] {
        var blocks: [PrintBlock] = []
        for rawLine in markdown.split(separator: "\n",
                                      omittingEmptySubsequences: false) {
            let line = String(rawLine)
                .trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                let text = line.drop(while: { $0 == "#" || $0 == " " })
                blocks.append(.heading(stripInline(String(text))))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                blocks.append(.bullet(stripInline(String(line.dropFirst(2)))))
            } else if line == "---" || line == "***" {
                blocks.append(.rule)
            } else {
                blocks.append(.paragraph(stripInline(line)))
            }
        }
        return blocks
    }

    static func stripInline(_ text: String) -> String {
        var result = text
        for marker in ["**", "__", "`", "*"] {
            result = result.replacingOccurrences(of: marker, with: "")
        }
        return result
    }

    static func course(_ course: CourseModel,
                       options: PrintOptions) -> PrintDocument {
        var blocks: [PrintBlock] = [.title(course.title)]
        if let description = course.courseDescription,
           !description.isEmpty {
            blocks.append(.paragraph(description))
        }
        for module in course.modules {
            blocks.append(.heading(module.title))
            for lesson in module.lessons {
                blocks.append(.heading(lesson.title))
                for block in lesson.blocks {
                    blocks += blockText(block)
                }
                for (index, question) in lesson.questions.enumerated() {
                    blocks.append(.question(
                        number: index + 1, prompt: question.prompt,
                        options: optionLines(question),
                        answerLines: answerLines(for: question)))
                }
            }
            if let quiz = module.quiz {
                blocks.append(.heading(quiz.title))
                for (index, question) in quiz.questions.enumerated() {
                    blocks.append(.question(
                        number: index + 1, prompt: question.prompt,
                        options: optionLines(question),
                        answerLines: answerLines(for: question)))
                }
            }
        }
        if let finalExam = course.finalExam {
            blocks.append(.heading(finalExam.title))
            for (index, question) in finalExam.questions.enumerated() {
                blocks.append(.question(
                    number: index + 1, prompt: question.prompt,
                    options: optionLines(question),
                    answerLines: answerLines(for: question)))
            }
        }
        return PrintDocument(title: course.title, blocks: blocks)
    }

    static func module(_ module: ModuleModel,
                       options: PrintOptions) -> PrintDocument {
        var blocks: [PrintBlock] = [.title(module.title)]
        if !module.objectives.isEmpty {
            blocks.append(.heading("Objectives"))
            blocks += module.objectives.map(PrintBlock.bullet)
        }
        for block in module.blocks {
            blocks += blockText(block)
        }
        if !module.questions.isEmpty {
            blocks.append(.heading("Checkpoint questions"))
            for (index, question) in module.questions.enumerated() {
                blocks.append(.question(
                    number: index + 1, prompt: question.prompt,
                    options: optionLines(question),
                    answerLines: answerLines(for: question)))
            }
            if options.includeAnswerKey {
                blocks.append(.heading("Answer key"))
                for (index, question) in module.questions.enumerated() {
                    blocks.append(.answerKeyLine(
                        number: index + 1, answer: question.answer))
                }
            }
        }
        return PrintDocument(title: module.title, blocks: blocks)
    }
}
