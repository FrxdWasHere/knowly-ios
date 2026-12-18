import SwiftUI
import UIKit

/// Native Markdown rendering (Phase 4). Bound Edition + homepage
/// accents, Knowly fonts. `paper: true` renders on the light-paper
/// palette in both modes (Fred paper rule) for cheat sheets/prints.
/// Reading highlights render as marked spans; block `highlightedText`
/// phrases render marked too.
struct MarkdownView: View {
    let markdown: String
    var paper = false
    var highlights: [ReadingHighlightModel] = []
    var highlightedPhrases: [String] = []

    private var ink: Color { paper ? K.paperInk.color : K.ink.color }
    private var muted: Color { paper ? K.paperMuted.color : K.mutedInk.color }
    private var accent: Color { paper ? K.paperCoral.color : K.coralInk.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(MarkdownParser.parse(markdown).enumerated()),
                    id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let inline):
            VStack(alignment: .leading, spacing: 4) {
                inlineText(inline)
                    .font(level <= 2
                          ? DesignTokens.Typography.title(level == 1 ? 24 : 20)
                          : DesignTokens.Typography.headline(17))
                    .foregroundStyle(ink)
                    .accessibilityAddTraits(.isHeader)
                if level == 1 {
                    Rectangle().fill(accent).frame(width: 48, height: 3)
                }
            }
            .padding(.top, level <= 2 ? 8 : 4)
        case .paragraph(let inline):
            inlineText(inline)
                .font(DesignTokens.Typography.body())
                .foregroundStyle(ink)
                .lineSpacing(4)
        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 10) {
                        if let checked = item.checked {
                            Image(systemName: checked
                                  ? "checkmark.square.fill" : "square")
                                .foregroundStyle(checked ? accent : muted)
                                .accessibilityLabel(checked ? "Done" : "Not done")
                        } else {
                            Text(ordered ? "\(index + 1)." : "•")
                                .font(DesignTokens.Typography.mono(15))
                                .foregroundStyle(accent)
                                .frame(minWidth: 22, alignment: .trailing)
                                .accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            inlineText(item.inline)
                                .font(DesignTokens.Typography.body())
                                .foregroundStyle(ink)
                            ForEach(Array(item.children.enumerated()),
                                    id: \.offset) { _, child in
                                AnyView(blockView(child))
                            }
                        }
                    }
                }
            }
        case .blockquote(let inner):
            HStack(alignment: .top, spacing: 12) {
                Rectangle().fill(paper ? K.paperGrape.color : K.grape.color)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(inner.enumerated()), id: \.offset) { _, child in
                        AnyView(blockView(child))
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Quote")
        case .code(let body, let language):
            VStack(alignment: .leading, spacing: 6) {
                if let language {
                    MonoCount(text: language.uppercased(), size: .caption)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(body)
                        .font(DesignTokens.Typography.mono(14))
                        .foregroundStyle(ink)
                        .textSelection(.enabled)
                }
            }
            .padding(12)
            .background(paper ? K.paperSheet.color : K.paper.color)
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(K.hairline.color))
            .accessibilityLabel("Code\(language.map { ", \($0)" } ?? ""): \(body)")
        case .table(let header, let rows, let alignments):
            tableView(header: header, rows: rows, alignments: alignments)
        case .thematicBreak:
            Rectangle().fill(K.hairline.color).frame(height: 1)
                .padding(.vertical, 4)
                .accessibilityHidden(true)
        case .displayMath(let source):
            MathText(source: source, display: true, paper: paper)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 4)
        }
    }

    private func tableView(header: [[MarkdownInline]],
                           rows: [[[MarkdownInline]]],
                           alignments: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                tableRow(header, alignments: alignments, isHeader: true)
                Rectangle().fill(accent).frame(height: 2)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    tableRow(row, alignments: alignments, isHeader: false)
                    Rectangle().fill(K.hairline.color).frame(height: 1)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Table, \(header.count) columns, \(rows.count) rows")
    }

    private func tableRow(_ cells: [[MarkdownInline]],
                          alignments: [String], isHeader: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                inlineText(cell)
                    .font(isHeader
                          ? DesignTokens.Typography.headline(15)
                          : DesignTokens.Typography.body(15))
                    .foregroundStyle(ink)
                    .frame(minWidth: 110, alignment: alignment(
                        alignments.indices.contains(index)
                            ? alignments[index] : "left"))
                    .padding(.vertical, 8)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func alignment(_ value: String) -> Alignment {
        switch value {
        case "center": return .center
        case "right": return .trailing
        default: return .leading
        }
    }

    /// Inline runs as one AttributedString so wrapping, selection and
    /// VoiceOver see a single paragraph. Links keep only allowlisted
    /// URLs (parser already stripped blocked ones to text); images
    /// degrade to alt text (external blocked; relative/data images have
    /// no native file to load, disclosed in docs/phase4).
    func inlineText(_ inline: [MarkdownInline]) -> Text {
        Text(attributed(inline))
    }

    func attributed(_ inline: [MarkdownInline]) -> AttributedString {
        var result = AttributedString()
        for node in inline {
            result += attributed(node)
        }
        return applyingHighlights(result)
    }

    private func attributed(_ node: MarkdownInline) -> AttributedString {
        switch node {
        case .text(let value):
            return AttributedString(value)
        case .strong(let inner):
            var text = attributed(inner)
            text.inlinePresentationIntent = .stronglyEmphasized
            return text
        case .emphasis(let inner):
            var text = attributed(inner)
            text.inlinePresentationIntent = .emphasized
            return text
        case .strikethrough(let inner):
            var text = attributed(inner)
            text.strikethroughStyle = .single
            return text
        case .code(let value):
            var text = AttributedString(value)
            text.font = DesignTokens.Typography.mono(15)
            text.foregroundColor = paper ? K.paperGrape.color : K.grape.color
            return text
        case .link(let text, let url):
            var link = attributed(text)
            if let parsed = URL(string: url),
               url.lowercased().hasPrefix("https:")
                || url.lowercased().hasPrefix("mailto:")
                || url.lowercased().hasPrefix("tel:") {
                link.link = parsed
            }
            link.foregroundColor = accent
            link.underlineStyle = .single
            return link
        case .image(let alt, _):
            // Blocked/relative images degrade to alt text (web parity
            // for blocked; native has no same-site file store yet).
            var text = AttributedString(alt.isEmpty ? "[image]" : alt)
            text.inlinePresentationIntent = .emphasized
            text.foregroundColor = muted
            return text
        case .math(let source, _):
            var text = AttributedString(LatexText.render(source))
            text.font = DesignTokens.Typography.mono(16)
            return text
        case .lineBreak:
            return AttributedString("\n")
        }
    }

    private func applyingHighlights(
        _ input: AttributedString) -> AttributedString {
        var result = input
        let plain = String(result.characters)
        var phrases = highlightedPhrases
        for highlight in highlights {
            if let located = ReadingHighlights.locate(
                content: plain, quote: highlight.quote,
                prefix: highlight.prefix, suffix: highlight.suffix,
                startOffset: highlight.startOffset) {
                let characters = Array(plain)
                if located.end <= characters.count {
                    phrases.append(String(characters[located.start..<located.end]))
                }
            }
        }
        for phrase in phrases where !phrase.isEmpty {
            var searchRange = plain.startIndex..<plain.endIndex
            while let range = plain.range(of: phrase, range: searchRange) {
                let start = result.index(
                    result.startIndex,
                    offsetByCharacters: plain.distance(
                        from: plain.startIndex, to: range.lowerBound))
                let end = result.index(
                    result.startIndex,
                    offsetByCharacters: plain.distance(
                        from: plain.startIndex, to: range.upperBound))
                result[start..<end].backgroundColor =
                    Color.yellow.opacity(0.45)
                if range.upperBound >= plain.endIndex { break }
                searchRange = range.upperBound..<plain.endIndex
            }
        }
        return result
    }
}

/// Typeset math: Unicode rendering, mono Knowly font, original LaTeX as
/// the accessibility label. Never a WebView.
struct MathText: View {
    let source: String
    var display = false
    var paper = false

    var body: some View {
        Text(LatexText.render(source))
            .font(DesignTokens.Typography.mono(display ? 19 : 16))
            .foregroundStyle(paper ? K.paperInk.color : K.ink.color)
            .multilineTextAlignment(display ? .center : .leading)
            .textSelection(.enabled)
            .accessibilityLabel("Math: \(source)")
    }
}

/// Block plain text for highlight anchoring / editor previews.
enum BlockPlainText {
    static func text(for block: CourseBlockModel) -> String {
        switch block.type {
        case .markdown, .callout, .example:
            return MarkdownParser.plainText(
                blocks: MarkdownParser.parse(block.markdown ?? ""))
        case .readingPassage:
            return block.content?["passage"]?.stringValue ?? ""
        case .formula:
            return LatexText.render(block.content?["latex"]?.stringValue ?? "")
        default:
            if let title = block.title { return title }
            if let markdown = block.markdown {
                return MarkdownParser.plainText(
                    blocks: MarkdownParser.parse(markdown))
            }
            return block.type?.label ?? block.typeRaw
        }
    }
}
