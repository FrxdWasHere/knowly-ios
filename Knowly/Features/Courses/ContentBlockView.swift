import Charts
import SwiftUI

/// Renderers for all 17 web block types (7 base + 10 structured).
/// Unknown future types render a labelled fallback and keep their
/// payload (never dropped). Interactive blocks (worked problem steps,
/// comparison hide/reveal, vocabulary, scenario, chart/passage choice
/// questions, checkpoint) keep reveal state locally; checkpoint
/// answers are reported to the caller for progress/SRS recording.
struct ContentBlockView: View {
    let block: CourseBlockModel
    var questions: [QuestionModel] = []
    var highlights: [ReadingHighlightModel] = []
    var onCheckpoint: ((QuestionModel, Bool) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = block.title, !title.isEmpty,
               block.type != .callout {
                SectionHead(title: title)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("block.\(block.id)")
    }

    @ViewBuilder
    private var content: some View {
        switch block.type {
        case .markdown:
            MarkdownView(markdown: block.markdown ?? "",
                         highlights: highlights,
                         highlightedPhrases: block.highlightedText)
        case .callout:
            callout
        case .example:
            VStack(alignment: .leading, spacing: 8) {
                Label(block.title ?? "Example", systemImage: "lightbulb")
                    .font(.headline).foregroundStyle(K.grape.color)
                MarkdownView(markdown: block.markdown ?? "",
                             highlights: highlights,
                             highlightedPhrases: block.highlightedText)
            }
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(K.grape.color, lineWidth: 1))
        case .image:
            imageBlock
        case .checkpoint:
            checkpoint
        case .divider:
            HStack(spacing: 8) {
                Rectangle().fill(K.coralInk.color).frame(width: 32, height: 3)
                Rectangle().fill(K.hairline.color).frame(height: 1)
            }
            .padding(.vertical, 6)
            .accessibilityHidden(true)
        case .activity:
            activity
        case .timeline:
            TimelineBlockView(content: block.content)
        case .workedProblem:
            WorkedProblemBlockView(content: block.content)
        case .comparisonTable:
            ComparisonBlockView(content: block.content)
        case .flowchart:
            FlowchartBlockView(content: block.content)
        case .chart:
            ChartBlockView(content: block.content)
        case .readingPassage:
            ReadingPassageBlockView(content: block.content,
                                    highlights: highlights)
        case .vocabulary:
            VocabularyBlockView(content: block.content)
        case .formula:
            FormulaBlockView(content: block.content)
        case .mindMap:
            MindMapBlockView(content: block.content)
        case .scenario:
            ScenarioBlockView(content: block.content)
        case .none:
            ErrorBanner(message: "This \"\(block.typeRaw)\" block is from a "
                + "newer Knowly. It is kept safely and will render after "
                + "an update; nothing was dropped.")
        }
    }

    private var callout: some View {
        let tone = block.tone ?? "info"
        let (icon, color): (String, Color) = switch tone {
        case "tip": ("lightbulb", K.grape.color)
        case "warning": ("exclamationmark.triangle", K.coralInk.color)
        case "definition": ("book", K.grape.color)
        default: ("info.circle", K.coralInk.color)
        }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                if let title = block.title, !title.isEmpty {
                    Text(title).font(.headline).foregroundStyle(K.ink.color)
                }
                MarkdownView(markdown: block.markdown ?? "",
                             highlights: highlights,
                             highlightedPhrases: block.highlightedText)
            }
        }
        .padding(14)
        .background(K.paper.color)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(color, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Callout, \(tone)")
    }

    private var imageBlock: some View {
        let allowed = MarkdownURL.transform(block.url ?? "", isImage: true)
        return VStack(alignment: .leading, spacing: 8) {
            if allowed.lowercased().hasPrefix("data:image/"),
               let image = Self.dataImage(allowed) {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .accessibilityLabel(block.alt ?? "Image")
            } else {
                // External images are blocked (web policy); relative
                // paths have no native file store yet. Alt text shows.
                HStack(spacing: 10) {
                    Image(systemName: "photo").foregroundStyle(K.mutedInk.color)
                    Text(block.alt ?? "Image")
                        .font(.subheadline).foregroundStyle(K.mutedInk.color)
                }
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.hairline.color))
                .accessibilityLabel("Image: \(block.alt ?? "no description"). "
                    + "External images are blocked.")
            }
            if let caption = block.caption, !caption.isEmpty {
                Text(caption).font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        }
    }

    private static func dataImage(_ url: String) -> UIImage? {
        guard let comma = url.firstIndex(of: ",") else { return nil }
        let payload = String(url[url.index(after: comma)...])
        guard let data = Data(base64Encoded: payload) else { return nil }
        return UIImage(data: data)
    }

    @ViewBuilder
    private var checkpoint: some View {
        if let question = questions.first(where: { $0.id == block.questionId })
            ?? questions.first(where: { _ in block.questionId == nil }) {
            CheckpointQuestionView(question: question) { correct in
                onCheckpoint?(question, correct)
            }
        } else {
            ErrorBanner(message: "This checkpoint's question is missing. "
                + "The rest of the lesson still works.")
        }
    }

    private var activity: some View {
        let deckID = (block.markdown ?? "")
            .trimmingCharacters(in: .whitespaces)
        return HStack(spacing: 12) {
            Image(systemName: "square.grid.2x2")
                .foregroundStyle(K.coralInk.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title ?? "Practice activity")
                    .font(.headline).foregroundStyle(K.ink.color)
                Text(deckID.isEmpty
                     ? "No deck linked yet — relink it in Edit mode."
                     : "Linked deck practice. Open it from the Deck Library.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
            Spacer()
        }
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.ink.color))
        .accessibilityElement(children: .combine)
    }
}

/// Inline checkpoint: full Phase 3 question presentation (answers
/// shuffled), check once, explanation shown. No grade bar — the caller
/// records stats/SRS (correct → good, wrong → again, like web).
struct CheckpointQuestionView: View {
    let question: QuestionModel
    var onAnswer: (Bool) -> Void

    @State private var given = ""
    @State private var flashcardRevealed = false
    @State private var checked: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Checkpoint", systemImage: "checkmark.circle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(K.coralInk.color)
            QuestionAnswerView(
                question: question,
                presentation: QuestionPresentation.make(
                    question: question, sessionSeed: "checkpoint-\(question.id)"),
                given: $given,
                revealed: checked != nil,
                correct: checked,
                flashcardRevealed: $flashcardRevealed)
            if checked == nil {
                if question.type == .flashcard {
                    HStack(spacing: 12) {
                        SecondaryButton(title: "I didn't know") { answer(false) }
                        PrimaryButton(title: "I knew it") { answer(true) }
                    }
                } else {
                    PrimaryButton(title: "Check answer") {
                        answer(Grading.check(question, given: given))
                    }
                    .disabled(given.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding(14)
        .background(K.paper.color)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(K.coralInk.color))
    }

    private func answer(_ correct: Bool) {
        guard checked == nil else { return }
        checked = correct
        onAnswer(correct)
    }
}

/// Choice question embedded in chart / reading-passage blocks.
/// Options shuffle per presentation (Fred rule); answer mapping by value.
struct BlockChoiceQuestionView: View {
    let question: JSONValue
    @State private var selected: String?

    private var options: [String] {
        Shuffling.shuffled(
            question["options"]?.stringArray ?? [],
            seed: Shuffling.seed(session: "block-choice",
                                 questionID: question["question"]?.stringValue ?? ""))
    }
    private var answer: String { question["answer"]?.stringValue ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(question["question"]?.stringValue ?? "")
                .font(.headline).foregroundStyle(K.ink.color)
            ForEach(options, id: \.self) { option in
                Button {
                    if selected == nil { selected = option }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: icon(for: option))
                            .foregroundStyle(color(for: option))
                        Text(option).foregroundStyle(K.ink.color)
                        Spacer()
                    }
                    .frame(minHeight: DesignTokens.minimumTouchTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option)
                .accessibilityValue(selected == nil ? ""
                    : option == answer ? "Correct answer"
                    : option == selected ? "Your answer, not correct" : "")
            }
            if selected != nil,
               let explanation = question["explanation"]?.stringValue {
                Text(explanation).font(.subheadline)
                    .foregroundStyle(K.mutedInk.color)
            }
        }
    }

    private func icon(for option: String) -> String {
        guard selected != nil else { return "circle" }
        if option == answer { return "checkmark.circle.fill" }
        return option == selected ? "xmark.circle.fill" : "circle"
    }
    private func color(for option: String) -> Color {
        guard selected != nil else { return K.mutedInk.color }
        if option == answer { return K.grape.color }
        return option == selected ? K.coralInk.color : K.mutedInk.color
    }
}

// MARK: - Structured blocks

private func blockLabel(_ text: String) -> some View {
    MonoCount(text: text.uppercased(), size: .caption)
}

struct TimelineBlockView: View {
    let content: JSONValue?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            blockLabel("Timeline")
            ForEach(Array((content?["events"]?.arrayValue ?? []).enumerated()),
                    id: \.offset) { index, event in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Circle().fill(K.coralInk.color)
                            .frame(width: 10, height: 10)
                            .padding(.top, 5)
                        if index < (content?["events"]?.arrayValue ?? []).count - 1 {
                            Rectangle().fill(K.hairline.color)
                                .frame(width: 2).frame(maxHeight: .infinity)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        MonoCount(text: event["date"]?.stringValue ?? "",
                                  size: .caption)
                        Text(event["label"]?.stringValue ?? "")
                            .font(.headline).foregroundStyle(K.ink.color)
                        if let detail = event["detail"]?.stringValue {
                            MarkdownView(markdown: detail)
                        }
                    }
                    .padding(.bottom, 16)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct WorkedProblemBlockView: View {
    let content: JSONValue?
    @State private var revealedSteps = 0
    @State private var showingHint = false
    @State private var showingAnswer = false

    private var steps: [JSONValue] { content?["steps"]?.arrayValue ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            blockLabel("Worked problem")
            MarkdownView(markdown: content?["problem"]?.stringValue ?? "")
            if let hint = content?["hint"]?.stringValue, !hint.isEmpty {
                if showingHint {
                    MarkdownView(markdown: hint)
                } else {
                    Button("Show hint") { showingHint = true }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                }
            }
            ForEach(Array(steps.prefix(revealedSteps).enumerated()),
                    id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 4) {
                    Text(step["title"]?.stringValue ?? "Step \(index + 1)")
                        .font(.headline).foregroundStyle(K.grape.color)
                    MarkdownView(markdown: step["body"]?.stringValue ?? "")
                }
            }
            HStack(spacing: 12) {
                if revealedSteps < steps.count {
                    PrimaryButton(title: revealedSteps == 0
                                  ? "Show first step" : "Show next step") {
                        revealedSteps += 1
                    }
                } else if let answer = content?["answer"]?.stringValue,
                          !answer.isEmpty, !showingAnswer {
                    PrimaryButton(title: "Show answer") { showingAnswer = true }
                }
                if revealedSteps > 0 {
                    SecondaryButton(title: "Hide steps") {
                        revealedSteps = 0
                        showingAnswer = false
                    }
                }
            }
            if showingAnswer, let answer = content?["answer"]?.stringValue {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(K.grape.color)
                    MarkdownView(markdown: answer)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Answer: \(answer)")
            }
        }
    }
}

struct ComparisonBlockView: View {
    let content: JSONValue?
    @State private var revealed: Set<String> = []
    @State private var revealAll = false

    private var columns: [String] { content?["columns"]?.stringArray ?? [] }
    private var rows: [JSONValue] { content?["rows"]?.arrayValue ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                blockLabel("Comparison table")
                Spacer()
                Button(revealAll ? "Hide all" : "Reveal all") {
                    revealAll.toggle()
                    if !revealAll { revealed = [] }
                }
                .frame(minHeight: DesignTokens.minimumTouchTarget)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 0) {
                        Text("").frame(width: 110)
                        ForEach(columns, id: \.self) { column in
                            Text(column).font(.headline)
                                .foregroundStyle(K.ink.color)
                                .frame(width: 150, alignment: .leading)
                                .padding(8)
                        }
                    }
                    Rectangle().fill(K.coralInk.color).frame(height: 2)
                    ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                        HStack(alignment: .top, spacing: 0) {
                            Text(row["label"]?.stringValue ?? "")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(K.ink.color)
                                .frame(width: 110, alignment: .leading)
                                .padding(8)
                            ForEach(Array((row["cells"]?.stringArray ?? [])
                                .enumerated()), id: \.offset) { cellIndex, cell in
                                cellView(cell, key: "\(rowIndex)-\(cellIndex)")
                            }
                        }
                        Rectangle().fill(K.hairline.color).frame(height: 1)
                    }
                }
            }
            Text("Tap a covered cell to reveal it.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }

    @ViewBuilder
    private func cellView(_ cell: String, key: String) -> some View {
        if revealAll || revealed.contains(key) || cell.isEmpty {
            MarkdownView(markdown: cell)
                .frame(width: 150, alignment: .leading)
                .padding(8)
        } else {
            Button {
                revealed.insert(key)
            } label: {
                Text("Tap to reveal")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(K.onAccent.color)
                    .frame(width: 134)
                    .frame(minHeight: 44)
                    .background(K.grape.color)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .padding(8)
            .accessibilityLabel("Covered cell. Tap to reveal.")
        }
    }
}

struct FlowchartBlockView: View {
    let content: JSONValue?
    private var steps: [JSONValue] { content?["steps"]?.arrayValue ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            blockLabel("Flowchart")
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(spacing: 0) {
                    stepCard(step)
                    if index < steps.count - 1 {
                        Image(systemName: "arrow.down")
                            .foregroundStyle(K.coralInk.color)
                            .frame(height: 28)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Flowchart, \(steps.count) steps. Read as steps in order.")
    }

    private func stepCard(_ step: JSONValue) -> some View {
        let kind = step["kind"]?.stringValue ?? "step"
        let shape = RoundedRectangle(
            cornerRadius: kind == "start" || kind == "end" ? 24 : 6)
        return VStack(spacing: 4) {
            MonoCount(text: kind.uppercased(), size: .caption)
            Text(step["label"]?.stringValue ?? "")
                .font(.headline).foregroundStyle(K.ink.color)
                .multilineTextAlignment(.center)
            if let detail = step["detail"]?.stringValue {
                Text(detail).font(.footnote)
                    .foregroundStyle(K.mutedInk.color)
                    .multilineTextAlignment(.center)
            }
            if let branch = step["branch"]?.stringValue {
                Text(branch).font(.footnote.weight(.semibold))
                    .foregroundStyle(K.grape.color)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(K.paper.color)
        .overlay(shape.stroke(kind == "decision"
                              ? K.grape.color : K.ink.color,
                              lineWidth: kind == "decision" ? 2 : 1))
        .accessibilityElement(children: .combine)
    }
}

struct ChartBlockView: View {
    let content: JSONValue?
    @State private var showingTable = false

    private var labels: [String] { content?["labels"]?.stringArray ?? [] }
    private var values: [Double] {
        (content?["values"]?.arrayValue ?? []).compactMap(\.numberValue)
    }
    private var unit: String { content?["unit"]?.stringValue ?? "" }
    private var chartType: String { content?["chartType"]?.stringValue ?? "bar" }
    private var points: [(label: String, value: Double)] {
        Array(zip(labels, values)).map { (label: $0.0, value: $0.1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                blockLabel("Chart\(unit.isEmpty ? "" : " · \(unit)")")
                Spacer()
                Button(showingTable ? "Show chart" : "Data table") {
                    showingTable.toggle()
                }
                .frame(minHeight: DesignTokens.minimumTouchTarget)
            }
            if showingTable {
                ForEach(points, id: \.label) { point in
                    HStack {
                        Text(point.label).foregroundStyle(K.ink.color)
                        Spacer()
                        MonoCount(text: "\(formatted(point.value))\(unit)")
                    }
                    .frame(minHeight: 32)
                    .accessibilityElement(children: .combine)
                }
            } else {
                chart
                    .frame(height: 200)
                    .accessibilityLabel(chartDescription)
            }
            ForEach(Array((content?["questions"]?.arrayValue ?? [])
                .enumerated()), id: \.offset) { _, question in
                BlockChoiceQuestionView(question: question)
            }
        }
    }

    @ViewBuilder
    private var chart: some View {
        switch chartType {
        case "line":
            Chart(points, id: \.label) { point in
                LineMark(x: .value("Label", point.label),
                         y: .value("Value", point.value))
                    .foregroundStyle(K.coralInk.color)
                PointMark(x: .value("Label", point.label),
                          y: .value("Value", point.value))
                    .foregroundStyle(K.grape.color)
            }
        case "pie":
            // SectorMark is iOS 17; pie shares render as proportion
            // bars on the iOS 16 floor (same data, accessible labels).
            let total = max(points.reduce(0) { $0 + $1.value }, 0.0001)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(points, id: \.label) { point in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(point.label).foregroundStyle(K.ink.color)
                            Spacer()
                            MonoCount(text: "\(Int((point.value / total * 100).rounded()))%")
                        }
                        ProgressRule(fraction: point.value / total)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        default:
            Chart(points, id: \.label) { point in
                BarMark(x: .value("Label", point.label),
                        y: .value("Value", point.value))
                    .foregroundStyle(K.grape.color)
            }
        }
    }

    private var chartDescription: String {
        "\(chartType) chart. " + points.map {
            "\($0.label): \(formatted($0.value))\(unit)"
        }.joined(separator: ", ")
    }

    private func formatted(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}

struct ReadingPassageBlockView: View {
    let content: JSONValue?
    var highlights: [ReadingHighlightModel] = []
    @State private var showingHighlights = true

    private var lines: [String] {
        (content?["passage"]?.stringValue ?? "")
            .components(separatedBy: "\n")
    }
    private var lineOffset: Int {
        Int(content?["lineOffset"]?.numberValue ?? 0)
    }
    private var questions: [JSONValue] {
        content?["questions"]?.arrayValue ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                blockLabel("Reading passage")
                Spacer()
                if !highlights.isEmpty {
                    Toggle("Highlights", isOn: $showingHighlights)
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                        .fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    HStack(alignment: .top, spacing: 10) {
                        MonoCount(text: "\(index + 1 + lineOffset)",
                                  size: .caption)
                            .frame(width: 28, alignment: .trailing)
                            .accessibilityHidden(true)
                        MarkdownView(
                            markdown: line,
                            highlights: showingHighlights ? highlights : [])
                    }
                    .background(isReferenced(line: index + 1 + lineOffset)
                                ? K.grape.color.opacity(0.12) : Color.clear)
                }
            }
            .padding(14)
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(K.hairline.color))
            ForEach(Array(questions.enumerated()), id: \.offset) { _, question in
                VStack(alignment: .leading, spacing: 6) {
                    if let start = question["lineStart"]?.numberValue {
                        MonoCount(text: "LINES \(Int(start))"
                            + (question["lineEnd"]?.numberValue
                                .map { "–\(Int($0))" } ?? ""),
                                  size: .caption)
                    }
                    BlockChoiceQuestionView(question: question)
                }
            }
        }
    }

    private func isReferenced(line: Int) -> Bool {
        questions.contains { question in
            guard let start = question["lineStart"]?.numberValue else {
                return false
            }
            let end = question["lineEnd"]?.numberValue ?? start
            return Double(line) >= start && Double(line) <= end
        }
    }
}

struct VocabularyBlockView: View {
    let content: JSONValue?
    @State private var revealed: Set<Int> = []

    private var entries: [JSONValue] { content?["entries"]?.arrayValue ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            blockLabel("Vocabulary")
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        if revealed.contains(index) {
                            revealed.remove(index)
                        } else {
                            revealed.insert(index)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Text(entry["word"]?.stringValue ?? "")
                                .font(.headline).foregroundStyle(K.ink.color)
                            if let pronunciation =
                                entry["pronunciation"]?.stringValue {
                                MonoCount(text: pronunciation, size: .caption)
                            }
                            Spacer()
                            Image(systemName: revealed.contains(index)
                                  ? "chevron.up" : "chevron.down")
                                .foregroundStyle(K.mutedInk.color)
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(revealed.contains(index)
                                       ? "Hide definition" : "Reveal definition")
                    if revealed.contains(index) {
                        MarkdownView(markdown:
                            entry["definition"]?.stringValue ?? "")
                        if let example = entry["example"]?.stringValue {
                            Text(example).font(.subheadline).italic()
                                .foregroundStyle(K.mutedInk.color)
                        }
                    }
                }
                Rectangle().fill(K.hairline.color).frame(height: 1)
            }
        }
    }
}

struct FormulaBlockView: View {
    let content: JSONValue?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            blockLabel("Formula")
            MathText(source: content?["latex"]?.stringValue ?? "",
                     display: true)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(16)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.coralInk.color))
            ForEach(Array((content?["variables"]?.arrayValue ?? [])
                .enumerated()), id: \.offset) { _, variable in
                HStack(spacing: 12) {
                    MathText(source: variable["symbol"]?.stringValue ?? "")
                        .frame(minWidth: 44, alignment: .leading)
                    Text(variable["meaning"]?.stringValue ?? "")
                        .foregroundStyle(K.ink.color)
                    Spacer()
                }
                .accessibilityElement(children: .combine)
            }
            if let example = content?["example"]?.stringValue, !example.isEmpty {
                MarkdownView(markdown: example)
            }
        }
    }
}

struct MindMapBlockView: View {
    let content: JSONValue?
    @State private var collapsed: Set<Int> = []

    private var branches: [JSONValue] {
        content?["branches"]?.arrayValue ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            blockLabel("Mind map")
            AccentBlock(title: content?["center"]?.stringValue ?? "",
                        detail: "\(branches.count) BRANCHES", grape: true)
            ForEach(Array(branches.enumerated()), id: \.offset) { index, branch in
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        if collapsed.contains(index) {
                            collapsed.remove(index)
                        } else {
                            collapsed.insert(index)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Rectangle().fill(K.coralInk.color)
                                .frame(width: 24, height: 3)
                            Text(branch["label"]?.stringValue ?? "")
                                .font(.headline).foregroundStyle(K.ink.color)
                            Spacer()
                            Image(systemName: collapsed.contains(index)
                                  ? "chevron.right" : "chevron.down")
                                .foregroundStyle(K.mutedInk.color)
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if !collapsed.contains(index) {
                        ForEach(branch["children"]?.stringArray ?? [],
                                id: \.self) { child in
                            HStack(alignment: .top, spacing: 10) {
                                Text("•").foregroundStyle(K.grape.color)
                                    .accessibilityHidden(true)
                                MarkdownView(markdown: child)
                            }
                            .padding(.leading, 34)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mind map: \(content?["center"]?.stringValue ?? "")")
    }
}

struct ScenarioBlockView: View {
    let content: JSONValue?
    @State private var chosen: Int?

    private var choices: [JSONValue] { content?["choices"]?.arrayValue ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            blockLabel("Scenario")
            MarkdownView(markdown: content?["situation"]?.stringValue ?? "")
            ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        if chosen == nil { chosen = index }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: chosen == index
                                  ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(chosen == index
                                                 ? K.coralInk.color
                                                 : K.mutedInk.color)
                            Text(choice["label"]?.stringValue ?? "")
                                .font(.headline).foregroundStyle(K.ink.color)
                            Spacer()
                            if chosen != nil,
                               let verdict = choice["verdict"]?.stringValue {
                                MonoCount(text: verdict.uppercased(),
                                          size: .caption)
                            }
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(chosen == index ? "Chosen" : "")
                    if chosen == index {
                        MarkdownView(markdown:
                            choice["outcome"]?.stringValue ?? "")
                            .padding(.leading, 34)
                    }
                }
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(chosen == index ? K.coralInk.color
                            : K.hairline.color))
            }
            if chosen != nil {
                SecondaryButton(title: "Try again") { chosen = nil }
            }
        }
    }
}
