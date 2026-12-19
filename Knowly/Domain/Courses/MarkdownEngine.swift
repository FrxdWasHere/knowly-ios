import Foundation

/// Native Markdown + math engine (Phase 4). Web renders with
/// react-markdown + remark-gfm + remark-math + rehype-katex and a custom
/// remark-breaks equivalent (module-markdown.tsx). iOS 16 approach,
/// chosen and documented in docs/phase4: a small native parser (no
/// WebView, no third-party package — offline, zero-spending CI, A10
/// memory) covering headings, paragraphs, lists (incl. task items),
/// blockquotes, fenced/indented code, GFM tables, thematic breaks,
/// inline emphasis/strong/strikethrough/code/links/images, single
/// newlines as line breaks, and $…$ / $$…$$ / \(…\) / \[…\] math
/// typeset to Unicode (see LatexText). Raw HTML is never executed: tags
/// are stripped to their text. URL policy is an exact port of web
/// `markdownUrlTransform`: links https/mailto/tel/anchors/relative only
/// (http dropped, backslash/whitespace/control rejected); images
/// relative/blob/raster-data only — external images are blocked and
/// degrade to alt text, exactly like web.

enum MarkdownURL {
    /// Exact port of web markdownUrlTransform. Returns "" when blocked.
    static func transform(_ url: String, isImage: Bool) -> String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasForbidden = trimmed.unicodeScalars.contains {
            $0 == "\\" || CharacterSet.whitespacesAndNewlines.contains($0)
                || $0.value <= 0x1F || $0.value == 0x7F
        }
        if trimmed.isEmpty || hasForbidden { return "" }
        let hasScheme = trimmed.range(
            of: "^[a-z][a-z0-9+.-]*:", options: [.regularExpression, .caseInsensitive]
        ) != nil
        let relative = !hasScheme && !trimmed.hasPrefix("//")
            && !trimmed.hasPrefix("#")
        if isImage {
            if relative { return trimmed }
            if trimmed.lowercased().hasPrefix("blob:") { return trimmed }
            if trimmed.range(
                of: "^data:image/(?:png|jpe?g|gif|webp|avif)[;,]",
                options: [.regularExpression, .caseInsensitive]) != nil {
                return trimmed
            }
            return ""
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("https:") || lower.hasPrefix("mailto:")
            || lower.hasPrefix("tel:") {
            return trimmed
        }
        if trimmed.hasPrefix("#") || relative { return trimmed }
        return ""
    }
}

enum MarkdownInline: Equatable {
    case text(String)
    case strong([MarkdownInline])
    case emphasis([MarkdownInline])
    case strikethrough([MarkdownInline])
    case code(String)
    case link(text: [MarkdownInline], url: String)
    case image(alt: String, url: String)
    case math(String, display: Bool)
    case lineBreak
}

enum MarkdownBlock: Equatable {
    case heading(level: Int, inline: [MarkdownInline])
    case paragraph([MarkdownInline])
    case list(ordered: Bool, items: [ListItem])
    case blockquote([MarkdownBlock])
    case code(String, language: String?)
    case table(header: [[MarkdownInline]], rows: [[[MarkdownInline]]],
               alignments: [String])
    case thematicBreak
    case displayMath(String)

    struct ListItem: Equatable {
        var inline: [MarkdownInline]
        var checked: Bool?
        var children: [MarkdownBlock] = []
    }
}

enum MarkdownParser {
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        return parseLines(lines)
    }

    private static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func parseLines(_ lines: [String]) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if isBlank(line) { index += 1; continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = String(trimmed.prefix(3))
                let language = String(trimmed.dropFirst(3))
                    .trimmingCharacters(in: .whitespaces)
                var body: [String] = []
                index += 1
                while index < lines.count,
                      !lines[index].trimmingCharacters(in: .whitespaces)
                        .hasPrefix(fence) {
                    body.append(lines[index])
                    index += 1
                }
                index += 1 // closing fence (or EOF)
                blocks.append(.code(body.joined(separator: "\n"),
                                    language: language.isEmpty ? nil : language))
                continue
            }
            // Display math $$…$$ / \[…\]
            if trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[") {
                let closer = trimmed.hasPrefix("$$") ? "$$" : "\\]"
                var body = String(trimmed.dropFirst(2))
                if body.hasSuffix(closer), body.count >= 2 {
                    blocks.append(.displayMath(String(body.dropLast(2))))
                    index += 1
                    continue
                }
                index += 1
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    if current.hasSuffix(closer) {
                        body += "\n" + String(current.dropLast(2))
                        index += 1
                        break
                    }
                    body += "\n" + lines[index]
                    index += 1
                }
                blocks.append(.displayMath(body))
                continue
            }
            // ATX heading
            if let heading = atxHeading(trimmed) {
                blocks.append(heading)
                index += 1
                continue
            }
            // Thematic break
            if isThematicBreak(trimmed) {
                blocks.append(.thematicBreak)
                index += 1
                continue
            }
            // Blockquote
            if trimmed.hasPrefix(">") {
                var quoted: [String] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard current.hasPrefix(">") else { break }
                    var stripped = String(current.dropFirst())
                    if stripped.hasPrefix(" ") { stripped = String(stripped.dropFirst()) }
                    quoted.append(stripped)
                    index += 1
                }
                blocks.append(.blockquote(parseLines(quoted)))
                continue
            }
            // GFM table: header line + delimiter line
            if trimmed.contains("|"), index + 1 < lines.count,
               let alignments = tableAlignments(lines[index + 1]) {
                let header = splitTableRow(trimmed).map { parseInline($0) }
                var rows: [[[MarkdownInline]]] = []
                index += 2
                while index < lines.count, !isBlank(lines[index]),
                      lines[index].contains("|") {
                    var cells = splitTableRow(
                        lines[index].trimmingCharacters(in: .whitespaces))
                    while cells.count < header.count { cells.append("") }
                    rows.append(cells.prefix(header.count).map { parseInline($0) })
                    index += 1
                }
                blocks.append(.table(header: header, rows: rows,
                                     alignments: alignments))
                continue
            }
            // List
            if listMarker(line) != nil {
                let (list, next) = parseList(lines, start: index)
                blocks.append(list)
                index = next
                continue
            }
            // Paragraph (setext heading check on second line)
            var paragraphLines = [line]
            index += 1
            var setextLevel: Int?
            while index < lines.count, !isBlank(lines[index]) {
                let current = lines[index].trimmingCharacters(in: .whitespaces)
                if paragraphLines.count == 1,
                   current.range(of: "^=+$", options: .regularExpression) != nil {
                    setextLevel = 1
                    index += 1
                    break
                }
                if paragraphLines.count == 1,
                   current.range(of: "^-+$", options: .regularExpression) != nil {
                    setextLevel = 2
                    index += 1
                    break
                }
                if atxHeading(current) != nil || isThematicBreak(current)
                    || current.hasPrefix(">") || current.hasPrefix("```")
                    || listMarker(lines[index]) != nil {
                    break
                }
                paragraphLines.append(lines[index])
                index += 1
            }
            let text = paragraphLines.joined(separator: "\n")
            if let setextLevel {
                blocks.append(.heading(level: setextLevel,
                                       inline: parseInline(text)))
            } else {
                blocks.append(.paragraph(parseInline(text)))
            }
        }
        return blocks
    }

    private static func atxHeading(_ trimmed: String) -> MarkdownBlock? {
        var hashes = 0
        for character in trimmed {
            if character == "#" { hashes += 1 } else { break }
        }
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.hasPrefix(" ") || rest.isEmpty else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text = String(text.dropLast()) }
        return .heading(level: hashes,
                        inline: parseInline(text.trimmingCharacters(in: .whitespaces)))
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        return compact.allSatisfy { $0 == "-" }
            || compact.allSatisfy { $0 == "*" }
            || compact.allSatisfy { $0 == "_" }
    }

    private static func tableAlignments(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") else { return nil }
        let cells = splitTableRow(trimmed)
        guard !cells.isEmpty else { return nil }
        var alignments: [String] = []
        for cell in cells {
            let value = cell.trimmingCharacters(in: .whitespaces)
            guard value.range(of: "^:?-{1,}:?$", options: .regularExpression) != nil
            else { return nil }
            if value.hasPrefix(":"), value.hasSuffix(":") {
                alignments.append("center")
            } else if value.hasSuffix(":") {
                alignments.append("right")
            } else {
                alignments.append("left")
            }
        }
        return alignments
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text = String(text.dropFirst()) }
        if text.hasSuffix("|"), !text.hasSuffix("\\|") { text = String(text.dropLast()) }
        return text.components(separatedBy: "|").map {
            $0.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "\\|", with: "|")
        }
    }

    private struct Marker { var indent: Int; var ordered: Bool; var content: String }

    private static func listMarker(_ line: String) -> Marker? {
        let indent = line.prefix(while: { $0 == " " }).count
        guard indent <= 6 else { return nil }
        let rest = String(line.dropFirst(indent))
        if let first = rest.first, "-*+".contains(first),
           rest.dropFirst().hasPrefix(" ") {
            return Marker(indent: indent, ordered: false,
                          content: String(rest.dropFirst(2)))
        }
        // Ordered: 1. or 1)
        var digits = ""
        for character in rest {
            if character.isNumber { digits.append(character) } else { break }
        }
        if !digits.isEmpty, digits.count <= 9 {
            let after = rest.dropFirst(digits.count)
            if (after.hasPrefix(". ") || after.hasPrefix(") ")) {
                return Marker(indent: indent, ordered: true,
                              content: String(after.dropFirst(2)))
            }
        }
        return nil
    }

    private static func parseList(_ lines: [String], start: Int)
        -> (MarkdownBlock, Int) {
        guard let first = listMarker(lines[start]) else {
            return (.paragraph([]), start + 1)
        }
        var items: [MarkdownBlock.ListItem] = []
        var index = start
        while index < lines.count {
            guard let marker = listMarker(lines[index]),
                  marker.indent == first.indent,
                  marker.ordered == first.ordered else { break }
            var contentLines = [marker.content]
            index += 1
            // Continuation / nested lines indented past the marker.
            while index < lines.count, !isBlank(lines[index]) {
                let indent = lines[index].prefix(while: { $0 == " " }).count
                if let next = listMarker(lines[index]),
                   next.indent == first.indent, next.ordered == first.ordered {
                    break
                }
                guard indent > first.indent else { break }
                contentLines.append(String(lines[index].dropFirst(
                    min(indent, first.indent + 2))))
                index += 1
            }
            var text = contentLines[0]
            var checked: Bool?
            if text.hasPrefix("[ ] ") {
                checked = false
                text = String(text.dropFirst(4))
            } else if text.lowercased().hasPrefix("[x] ") {
                checked = true
                text = String(text.dropFirst(4))
            }
            let children = contentLines.count > 1
                ? parseLines(Array(contentLines.dropFirst())) : []
            items.append(.init(inline: parseInline(text), checked: checked,
                               children: children))
            // Blank line between items keeps the list going.
            var lookahead = index
            while lookahead < lines.count, isBlank(lines[lookahead]) {
                lookahead += 1
            }
            if lookahead < lines.count, let next = listMarker(lines[lookahead]),
               next.indent == first.indent, next.ordered == first.ordered {
                index = lookahead
            }
        }
        return (.list(ordered: first.ordered, items: items), index)
    }

    // MARK: Inline

    static func parseInline(_ text: String) -> [MarkdownInline] {
        var result: [MarkdownInline] = []
        var plain = ""
        let chars = Array(text)
        var index = 0

        func flush() {
            if !plain.isEmpty {
                result.append(.text(stripHTML(plain)))
                plain = ""
            }
        }
        func find(_ needle: String, from: Int) -> Int? {
            let needleChars = Array(needle)
            guard from + needleChars.count <= chars.count else { return nil }
            for start in from...(chars.count - needleChars.count)
            where Array(chars[start..<(start + needleChars.count)]) == needleChars {
                return start
            }
            return nil
        }

        while index < chars.count {
            let character = chars[index]
            let rest = String(chars[index...])

            // Single newline = line break (web remarkLineBreaks).
            if character == "\n" {
                flush()
                result.append(.lineBreak)
                index += 1
                continue
            }
            // Inline code (one or more backticks)
            if character == "`" {
                var ticks = 0
                while index + ticks < chars.count, chars[index + ticks] == "`" {
                    ticks += 1
                }
                let fence = String(repeating: "`", count: ticks)
                if let end = find(fence, from: index + ticks) {
                    flush()
                    result.append(.code(String(chars[(index + ticks)..<end])))
                    index = end + ticks
                    continue
                }
            }
            // Escaped punctuation / escaped dollar (never a delimiter).
            // Parentheses/brackets are excluded: \(…\) and \[…\] are math.
            if character == "\\", index + 1 < chars.count,
               "\\`*_{}#+-.!$|".contains(chars[index + 1]) {
                plain.append(chars[index + 1])
                index += 2
                continue
            }
            // Math: $$…$$, \[…\], \(…\), $…$ (web math.ts delimiters).
            if let math = matchMath(chars, at: index) {
                flush()
                result.append(.math(math.source, display: math.display))
                index = math.end
                continue
            }
            // Image ![alt](url)
            if rest.hasPrefix("!["), let parsed = parseLink(chars, at: index + 1) {
                flush()
                result.append(.image(
                    alt: parsed.text,
                    url: MarkdownURL.transform(parsed.url, isImage: true)))
                index = parsed.end
                continue
            }
            // Link [text](url) — blocked URLs degrade to plain text.
            if character == "[", let parsed = parseLink(chars, at: index) {
                flush()
                let url = MarkdownURL.transform(parsed.url, isImage: false)
                if url.isEmpty {
                    result.append(contentsOf: parseInline(parsed.text))
                } else {
                    result.append(.link(text: parseInline(parsed.text), url: url))
                }
                index = parsed.end
                continue
            }
            // Autolink <https://…>
            if character == "<", let end = find(">", from: index + 1) {
                let inside = String(chars[(index + 1)..<end])
                let url = MarkdownURL.transform(inside, isImage: false)
                if !url.isEmpty, inside.contains(":") {
                    flush()
                    result.append(.link(text: [.text(inside)], url: url))
                    index = end + 1
                    continue
                }
            }
            // Strong / emphasis / strikethrough
            var matched = false
            for (marker, wrap) in [
                ("**", 0), ("__", 0), ("~~", 2), ("*", 1), ("_", 1),
            ] where rest.hasPrefix(marker) {
                // Underscore emphasis does not trigger inside words.
                if marker.hasPrefix("_"), index > 0,
                   chars[index - 1].isLetter || chars[index - 1].isNumber {
                    continue
                }
                guard let end = find(marker, from: index + marker.count),
                      end > index + marker.count else { continue }
                let inner = String(chars[(index + marker.count)..<end])
                if inner.contains("\n\n") { continue }
                flush()
                let parsed = parseInline(inner)
                switch wrap {
                case 0: result.append(.strong(parsed))
                case 2: result.append(.strikethrough(parsed))
                default: result.append(.emphasis(parsed))
                }
                index = end + marker.count
                matched = true
                break
            }
            if matched { continue }

            plain.append(character)
            index += 1
        }
        flush()
        // Trim stray edge breaks (web remarkLineBreaks edge rule).
        while result.first == .lineBreak { result.removeFirst() }
        while result.last == .lineBreak { result.removeLast() }
        return result
    }

    private static func parseLink(_ chars: [Character], at start: Int)
        -> (text: String, url: String, end: Int)? {
        guard chars[start] == "[" else { return nil }
        var depth = 0
        var index = start
        var textEnd: Int?
        while index < chars.count {
            if chars[index] == "[" { depth += 1 }
            if chars[index] == "]" {
                depth -= 1
                if depth == 0 { textEnd = index; break }
            }
            index += 1
        }
        guard let textEnd, textEnd + 1 < chars.count,
              chars[textEnd + 1] == "(" else { return nil }
        var cursor = textEnd + 2
        var url = ""
        if cursor < chars.count, chars[cursor] == "<" {
            cursor += 1
            while cursor < chars.count, chars[cursor] != ">" {
                url.append(chars[cursor])
                cursor += 1
            }
            guard cursor < chars.count else { return nil }
            cursor += 1
        } else {
            var parens = 0
            while cursor < chars.count {
                let character = chars[cursor]
                if character == "(" { parens += 1 }
                if character == ")" {
                    if parens == 0 { break }
                    parens -= 1
                }
                if character == " ", parens == 0 { break }
                url.append(character)
                cursor += 1
            }
        }
        // Optional title, then closing paren.
        while cursor < chars.count, chars[cursor] != ")" { cursor += 1 }
        guard cursor < chars.count else { return nil }
        return (String(chars[(start + 1)..<textEnd]), url, cursor + 1)
    }

    private static func matchMath(_ chars: [Character], at index: Int)
        -> (source: String, display: Bool, end: Int)? {
        let delimiters: [(open: String, close: String, display: Bool)] = [
            ("$$", "$$", true), ("\\[", "\\]", true),
            ("$", "$", false), ("\\(", "\\)", false),
        ]
        let rest = String(chars[index...])
        for delimiter in delimiters where rest.hasPrefix(delimiter.open) {
            // A lone $ followed by space is currency, not math.
            if delimiter.open == "$" {
                let after = index + 1
                guard after < chars.count, !chars[after].isWhitespace,
                      chars[after] != "$" else { continue }
            }
            let bodyStart = index + delimiter.open.count
            var cursor = bodyStart
            while cursor + delimiter.close.count <= chars.count {
                if chars[cursor] == "\\", cursor + 1 < chars.count,
                   chars[cursor + 1] == "$" {
                    cursor += 2
                    continue
                }
                if String(chars[cursor..<(cursor + delimiter.close.count)])
                    == delimiter.close {
                    let body = String(chars[bodyStart..<cursor])
                    if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return nil
                    }
                    // Inline $…$ must not end on a space (currency guard).
                    if delimiter.open == "$",
                       body.last?.isWhitespace == true { return nil }
                    return (body, delimiter.display,
                            cursor + delimiter.close.count)
                }
                cursor += 1
            }
            return nil // unterminated: literal text, like web splitMath
        }
        return nil
    }

    /// Raw HTML never renders: strip tags, keep inner text.
    static func stripHTML(_ text: String) -> String {
        guard text.contains("<") else { return text }
        var result = ""
        var inTag = false
        for character in text {
            if character == "<" { inTag = true; continue }
            if character == ">" { inTag = false; continue }
            if !inTag { result.append(character) }
        }
        return result
    }

    /// Plain-text form (highlight anchoring, search, accessibility).
    static func plainText(_ inline: [MarkdownInline]) -> String {
        inline.map { node in
            switch node {
            case .text(let value), .code(let value): return value
            case .strong(let inner), .emphasis(let inner),
                 .strikethrough(let inner):
                return plainText(inner)
            case .link(let text, _): return plainText(text)
            case .image(let alt, _): return alt
            case .math(let source, _): return LatexText.render(source)
            case .lineBreak: return "\n"
            }
        }.joined()
    }

    static func plainText(blocks: [MarkdownBlock]) -> String {
        blocks.map { block in
            switch block {
            case .heading(_, let inline), .paragraph(let inline):
                return plainText(inline)
            case .list(_, let items):
                return items.map { plainText($0.inline) }.joined(separator: "\n")
            case .blockquote(let inner):
                return plainText(blocks: inner)
            case .code(let body, _): return body
            case .table(let header, let rows, _):
                return ([header] + rows).map {
                    $0.map { plainText($0) }.joined(separator: " | ")
                }.joined(separator: "\n")
            case .thematicBreak: return ""
            case .displayMath(let source): return LatexText.render(source)
            }
        }.joined(separator: "\n")
    }
}

/// LaTeX → Unicode typesetting. Web uses KaTeX (trust:false, maxSize 20,
/// maxExpand 500). Native iOS 16 has no KaTeX; bundling a JS engine +
/// WebView would break the native/offline/A10 constraints, and no
/// zero-cost SPM math package was adopted (docs/phase4). This renderer
/// covers the school-math subset Prompt Forge emits — fractions, roots,
/// powers/indices, Greek, operators, functions, binomials, text —
/// deterministically and offline. Unknown commands degrade to their
/// name in plain text (never silently dropped); the original LaTeX is
/// always exposed as the accessibility label. Expansion is capped like
/// KaTeX's maxExpand so hostile input cannot blow up layout.
enum LatexText {
    private static let greek: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ",
        "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ", "eta": "η",
        "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π",
        "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ",
        "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ",
        "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ",
        "Omega": "Ω",
    ]
    private static let symbols: [String: String] = [
        "times": "×", "div": "÷", "pm": "±", "mp": "∓", "cdot": "·",
        "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥", "neq": "≠",
        "ne": "≠", "approx": "≈", "equiv": "≡", "propto": "∝",
        "infty": "∞", "partial": "∂", "nabla": "∇", "sum": "∑",
        "prod": "∏", "int": "∫", "oint": "∮", "sqrt": "√",
        "rightarrow": "→", "to": "→", "leftarrow": "←",
        "Rightarrow": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔",
        "leftrightarrow": "↔", "mapsto": "↦", "in": "∈", "notin": "∉",
        "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "cup": "∪",
        "cap": "∩", "emptyset": "∅", "forall": "∀", "exists": "∃",
        "angle": "∠", "perp": "⊥", "parallel": "∥", "triangle": "△",
        "degree": "°", "circ": "∘", "ast": "∗", "star": "★",
        "ldots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱",
        "prime": "′", "therefore": "∴", "because": "∵",
        "sin": "sin", "cos": "cos", "tan": "tan", "sec": "sec",
        "csc": "csc", "cot": "cot", "arcsin": "arcsin",
        "arccos": "arccos", "arctan": "arctan", "sinh": "sinh",
        "cosh": "cosh", "tanh": "tanh", "log": "log", "ln": "ln",
        "exp": "exp", "lim": "lim", "max": "max", "min": "min",
        "det": "det", "gcd": "gcd", "lcm": "lcm", "mod": "mod",
        "mathbb{R}": "ℝ", "mathbb{Z}": "ℤ", "mathbb{N}": "ℕ",
        "mathbb{Q}": "ℚ", "mathbb{C}": "ℂ",
    ]
    private static let superscripts: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵",
        "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "+": "⁺", "-": "⁻",
        "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ", "x": "ˣ",
        "y": "ʸ", "a": "ᵃ", "b": "ᵇ", "c": "ᶜ", "d": "ᵈ", "e": "ᵉ",
        "k": "ᵏ", "m": "ᵐ", "p": "ᵖ", "t": "ᵗ",
    ]
    private static let subscripts: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅",
        "6": "₆", "7": "₇", "8": "₈", "9": "₉", "+": "₊", "-": "₋",
        "=": "₌", "(": "₍", ")": "₎", "a": "ₐ", "e": "ₑ", "h": "ₕ",
        "i": "ᵢ", "j": "ⱼ", "k": "ₖ", "l": "ₗ", "m": "ₘ", "n": "ₙ",
        "o": "ₒ", "p": "ₚ", "r": "ᵣ", "s": "ₛ", "t": "ₜ", "u": "ᵤ",
        "v": "ᵥ", "x": "ₓ",
    ]

    static func render(_ source: String) -> String {
        var budget = 500 // KaTeX maxExpand analogue
        return render(source, budget: &budget)
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func render(_ source: String, budget: inout Int) -> String {
        guard budget > 0 else { return "…" }
        budget -= 1
        var result = ""
        let chars = Array(source)
        var index = 0

        func readGroup() -> String {
            // At '{' or a single token.
            guard index < chars.count else { return "" }
            if chars[index] == "{" {
                var depth = 0
                var body = ""
                while index < chars.count {
                    let character = chars[index]
                    index += 1
                    if character == "{" {
                        depth += 1
                        if depth > 1 { body.append(character) }
                    } else if character == "}" {
                        depth -= 1
                        if depth == 0 { break }
                        body.append(character)
                    } else {
                        body.append(character)
                    }
                }
                return body
            }
            if chars[index] == "\\" {
                var command = "\\"
                index += 1
                while index < chars.count, chars[index].isLetter {
                    command.append(chars[index])
                    index += 1
                }
                return command
            }
            defer { index += 1 }
            return String(chars[index])
        }

        while index < chars.count {
            let character = chars[index]
            switch character {
            case "\\":
                var command = ""
                index += 1
                while index < chars.count, chars[index].isLetter {
                    command.append(chars[index])
                    index += 1
                }
                if command.isEmpty {
                    // Escaped symbol: \% \{ \} \, \; \  etc.
                    if index < chars.count {
                        let escaped = chars[index]
                        index += 1
                        result += ",;: ".contains(escaped) ? " " : String(escaped)
                    }
                    continue
                }
                switch command {
                case "frac", "dfrac", "tfrac":
                    let numerator = render(readGroup(), budget: &budget)
                    let denominator = render(readGroup(), budget: &budget)
                    result += "(\(numerator))/(\(denominator))"
                case "sqrt":
                    var root = ""
                    if index < chars.count, chars[index] == "[" {
                        var body = ""
                        index += 1
                        while index < chars.count, chars[index] != "]" {
                            body.append(chars[index])
                            index += 1
                        }
                        index += 1
                        root = render(body, budget: &budget)
                    }
                    let radicand = render(readGroup(), budget: &budget)
                    result += root.isEmpty || root == "2"
                        ? "√(\(radicand))" : "\(script(root, superscripts))√(\(radicand))"
                case "binom":
                    let top = render(readGroup(), budget: &budget)
                    let bottom = render(readGroup(), budget: &budget)
                    result += "C(\(top), \(bottom))"
                case "text", "textbf", "textit", "mathrm", "mathbf",
                     "mathit", "operatorname", "boxed":
                    result += render(readGroup(), budget: &budget)
                case "mathbb", "mathcal", "mathfrak", "boldsymbol":
                    let inner = readGroup()
                    if let mapped = symbols["\(command){\(inner)}"] {
                        result += mapped
                    } else {
                        result += render(inner, budget: &budget)
                    }
                case "left", "right", "big", "Big", "bigg", "Bigg",
                     "displaystyle", "limits", "nolimits", "quad", "qquad":
                    if command == "quad" || command == "qquad" { result += " " }
                    // Delimiter sizing commands: the delimiter itself follows.
                case "overline", "bar":
                    result += render(readGroup(), budget: &budget) + "\u{0305}"
                case "hat":
                    result += render(readGroup(), budget: &budget) + "\u{0302}"
                case "vec":
                    result += render(readGroup(), budget: &budget) + "\u{20D7}"
                case "begin", "end":
                    _ = readGroup() // environment name; rows render as text
                default:
                    if let mapped = greek[command] ?? symbols[command] {
                        result += mapped
                    } else {
                        // Unknown command: keep its name, never drop silently.
                        result += command
                    }
                }
            case "^", "_":
                index += 1
                let group = render(readGroup(), budget: &budget)
                let map = character == "^" ? superscripts : subscripts
                let scripted = script(group, map)
                result += scripted == group
                    ? "\(character)(\(group))" : scripted
            case "{", "}":
                index += 1 // grouping only
            case "&":
                result += "  "
                index += 1
            case "~":
                result += " "
                index += 1
            default:
                result.append(character)
                index += 1
            }
        }
        return result
    }

    private static func script(_ text: String,
                               _ map: [Character: Character]) -> String {
        var result = ""
        for character in text {
            guard let mapped = map[character] else { return text }
            result.append(mapped)
        }
        return result.isEmpty ? text : result
    }
}
