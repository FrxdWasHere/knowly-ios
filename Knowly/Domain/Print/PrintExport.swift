import Foundation
import UIKit

/// Vector PDF export + DOCX export from the shared print page model.
/// PDF text is drawn as real text (UIGraphicsPDFRenderer + NSString
/// drawing), never rasterized, so exports stay selectable/searchable
/// and small — the native equivalent of web's vector-PDF print.
/// Papers render light in both app modes (paper palette only).
enum PrintExport {

    // MARK: PDF

    static func pdfData(pages: [PrintPage], options: PrintOptions,
                        title: String,
                        progress: ((Int, Int) -> Bool)? = nil) -> Data? {
        let bounds = CGRect(origin: .zero, size: options.pageSize)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: title,
            kCGPDFContextCreator as String: "Knowly",
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: bounds,
                                             format: format)
        var cancelled = false
        let data = renderer.pdfData { context in
            for (index, page) in pages.enumerated() {
                if let progress, !progress(index, pages.count) {
                    cancelled = true
                    return
                }
                context.beginPage()
                draw(page: page, options: options,
                     in: context.cgContext)
                drawFooter(page: page.number, total: pages.count,
                           options: options)
            }
        }
        return cancelled ? nil : data
    }

    private static var paperInk: UIColor { UIColor(hex: "#1B1610") }
    private static var paperMuted: UIColor { UIColor(hex: "#5C554B") }
    private static var paperCoral: UIColor { UIColor(hex: "#C1282E") }

    private static func font(size: Double, bold: Bool = false,
                             mono: Bool = false) -> UIFont {
        let name = mono ? "JetBrainsMono-Medium"
            : bold ? "SpaceGrotesk-Bold" : "DMSans-Regular"
        return UIFont(name: name, size: CGFloat(size))
            ?? (bold ? UIFont.boldSystemFont(ofSize: CGFloat(size))
                : UIFont.systemFont(ofSize: CGFloat(size)))
    }

    private static func draw(page: PrintPage, options: PrintOptions,
                             in cg: CGContext) {
        // Light paper always, whatever the app mode.
        cg.setFillColor(UIColor.white.cgColor)
        cg.fill(CGRect(origin: .zero, size: options.pageSize))
        switch page.content {
        case .flow(let blocks):
            drawFlow(blocks: blocks, options: options, in: cg)
        case .cards(let cells):
            drawCards(cells: cells, options: options, in: cg)
        }
    }

    private static func drawFooter(page: Int, total: Int,
                                   options: PrintOptions) {
        let text = "Page \(page) / \(total)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font(size: 8, mono: true),
            .foregroundColor: paperMuted,
        ]
        let size = text.size(withAttributes: attributes)
        let rect = CGRect(
            x: (options.pageSize.width - size.width) / 2,
            y: options.pageSize.height - options.marginPoints / 2
                - size.height / 2,
            width: size.width, height: size.height)
        text.draw(in: rect, withAttributes: attributes)
    }

    private static func drawFlow(blocks: [PrintBlock],
                                 options: PrintOptions,
                                 in cg: CGContext) {
        let content = options.contentRect
        var y = content.minY
        for block in blocks {
            let height = block.height(contentWidth: content.width,
                                      fontSize: options.fontSizePt)
            let rect = CGRect(x: content.minX, y: y,
                              width: content.width, height: height)
            switch block {
            case .title(let text):
                drawText(text, in: rect,
                         font: font(size: options.fontSizePt * 1.8,
                                    bold: true), color: paperInk)
            case .heading(let text):
                drawText(text, in: rect,
                         font: font(size: options.fontSizePt * 1.25,
                                    bold: true), color: paperCoral)
            case .paragraph(let text):
                drawText(text, in: rect,
                         font: font(size: options.fontSizePt),
                         color: paperInk)
            case .bullet(let text):
                drawText("•  \(text)",
                         in: rect.insetBy(dx: 8, dy: 0),
                         font: font(size: options.fontSizePt),
                         color: paperInk)
            case .question(let number, let prompt, let optionsLines,
                           let answerLines):
                var cursor = rect.minY
                let promptHeight = PrintBlock.paragraph(prompt).height(
                    contentWidth: content.width,
                    fontSize: options.fontSizePt)
                drawText("\(number). \(prompt)",
                         in: CGRect(x: rect.minX, y: cursor,
                                    width: rect.width,
                                    height: promptHeight),
                         font: font(size: options.fontSizePt, bold: true),
                         color: paperInk)
                cursor += promptHeight
                for line in optionsLines {
                    let lineHeight = PrintBlock.paragraph(line).height(
                        contentWidth: content.width - 16,
                        fontSize: options.fontSizePt)
                    drawText(line,
                             in: CGRect(x: rect.minX + 16, y: cursor,
                                        width: rect.width - 16,
                                        height: lineHeight),
                             font: font(size: options.fontSizePt),
                             color: paperInk)
                    cursor += lineHeight
                }
                // Ruled answer lines.
                cg.setStrokeColor(paperMuted.withAlphaComponent(0.5)
                    .cgColor)
                cg.setLineWidth(0.5)
                for line in 0..<answerLines {
                    let lineY = cursor
                        + CGFloat(line + 1)
                            * CGFloat(options.fontSizePt * 1.35 * 1.6)
                        - 4
                    cg.move(to: CGPoint(x: rect.minX + 16, y: lineY))
                    cg.addLine(to: CGPoint(x: rect.maxX, y: lineY))
                    cg.strokePath()
                }
            case .answerKeyLine(let number, let answer):
                drawText("\(number). \(answer)", in: rect,
                         font: font(size: options.fontSizePt),
                         color: paperInk)
            case .rule:
                cg.setStrokeColor(paperCoral.cgColor)
                cg.setLineWidth(1.5)
                cg.move(to: CGPoint(x: rect.minX, y: rect.minY + 4))
                cg.addLine(to: CGPoint(x: rect.minX + 48,
                                       y: rect.minY + 4))
                cg.strokePath()
            }
            y += height
        }
    }

    private static func drawCards(cells: [PrintCardCell],
                                  options: PrintOptions,
                                  in cg: CGContext) {
        if options.cutGuides {
            cg.setStrokeColor(paperMuted.withAlphaComponent(0.6).cgColor)
            cg.setLineWidth(0.5)
            cg.setLineDash(phase: 0, lengths: [4, 4])
            for segment in PrintLayoutEngine.cutGuideSegments(
                options: options) {
                cg.move(to: segment.from)
                cg.addLine(to: segment.to)
                cg.strokePath()
            }
            cg.setLineDash(phase: 0, lengths: [])
            for cell in cells {
                cg.stroke(cell.rect)
            }
        }
        for cell in cells {
            let inset = cell.rect.insetBy(dx: 10, dy: 10)
            drawText(cell.text, in: inset,
                     font: font(size: options.fontSizePt + 1,
                                bold: !cell.isBack),
                     color: paperInk, centered: true)
            let label = (cell.isBack ? "BACK" : "FRONT") as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font(size: 7, mono: true),
                .foregroundColor: paperMuted,
            ]
            let size = label.size(withAttributes: attributes)
            label.draw(at: CGPoint(x: cell.rect.maxX - size.width - 6,
                                   y: cell.rect.minY + 4),
                       withAttributes: attributes)
        }
    }

    private static func drawText(_ text: String, in rect: CGRect,
                                 font: UIFont, color: UIColor,
                                 centered: Bool = false) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = centered ? .center : .left
        paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        (text as NSString).draw(with: rect,
                                options: [.usesLineFragmentOrigin],
                                attributes: attributes, context: nil)
    }

    // MARK: DOCX (Office Open XML, stored-zip writer)

    /// Minimal valid .docx: [Content_Types].xml, _rels, word/document.xml
    /// with heading/paragraph styles. No third-party zip dependency:
    /// entries are stored uncompressed with CRC-32, which Word,
    /// Pages and LibreOffice all accept.
    static func docxData(document: PrintDocument,
                         options: PrintOptions) -> Data {
        let body = document.blocks.map { block -> String in
            switch block {
            case .title(let text):
                return paragraphXML(text, style: "Title",
                                    sizePt: options.fontSizePt * 1.8,
                                    bold: true)
            case .heading(let text):
                return paragraphXML(text, style: "Heading1",
                                    sizePt: options.fontSizePt * 1.25,
                                    bold: true)
            case .paragraph(let text):
                return paragraphXML(text, style: nil,
                                    sizePt: options.fontSizePt,
                                    bold: false)
            case .bullet(let text):
                return paragraphXML("•  \(text)", style: nil,
                                    sizePt: options.fontSizePt,
                                    bold: false)
            case .question(let number, let prompt, let lines, _):
                var xml = paragraphXML("\(number). \(prompt)",
                                       style: nil,
                                       sizePt: options.fontSizePt,
                                       bold: true)
                for line in lines {
                    xml += paragraphXML("    \(line)", style: nil,
                                        sizePt: options.fontSizePt,
                                        bold: false)
                }
                return xml
            case .answerKeyLine(let number, let answer):
                return paragraphXML("\(number). \(answer)", style: nil,
                                    sizePt: options.fontSizePt,
                                    bold: false)
            case .rule:
                return paragraphXML("", style: nil,
                                    sizePt: options.fontSizePt,
                                    bold: false)
            }
        }.joined()
        let marginTwips = Int(options.marginMM / 25.4 * 1440)
        let widthTwips = Int(options.pageSize.width / 72 * 1440)
        let heightTwips = Int(options.pageSize.height / 72 * 1440)
        let documentXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(body)<w:sectPr><w:pgSz w:w="\(widthTwips)" w:h="\(heightTwips)"/><w:pgMar w:top="\(marginTwips)" w:right="\(marginTwips)" w:bottom="\(marginTwips)" w:left="\(marginTwips)"/></w:sectPr></w:body></w:document>
        """
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
        """
        return zipStored(entries: [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rels.utf8)),
            ("word/document.xml", Data(documentXML.utf8)),
        ])
    }

    /// Flashcard DOCX: a two-column table (front | back), the
    /// cut-apart friendly shape.
    static func flashcardDocxData(
        cards: [(front: String, back: String)], title: String,
        options: PrintOptions) -> Data {
        let rows = cards.map { card in
            "<w:tr><w:tc>\(paragraphXML(card.front, style: nil, sizePt: options.fontSizePt, bold: true))</w:tc>"
                + "<w:tc>\(paragraphXML(card.back, style: nil, sizePt: options.fontSizePt, bold: false))</w:tc></w:tr>"
        }.joined()
        let document = PrintDocument(title: title, blocks: [.title(title)])
        _ = document
        let marginTwips = Int(options.marginMM / 25.4 * 1440)
        let widthTwips = Int(options.pageSize.width / 72 * 1440)
        let heightTwips = Int(options.pageSize.height / 72 * 1440)
        let documentXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(paragraphXML(title, style: "Title", sizePt: options.fontSizePt * 1.8, bold: true))<w:tbl><w:tblPr><w:tblBorders><w:top w:val="single" w:sz="4"/><w:left w:val="single" w:sz="4"/><w:bottom w:val="single" w:sz="4"/><w:right w:val="single" w:sz="4"/><w:insideH w:val="single" w:sz="4"/><w:insideV w:val="single" w:sz="4"/></w:tblBorders></w:tblPr>\(rows)</w:tbl><w:sectPr><w:pgSz w:w="\(widthTwips)" w:h="\(heightTwips)"/><w:pgMar w:top="\(marginTwips)" w:right="\(marginTwips)" w:bottom="\(marginTwips)" w:left="\(marginTwips)"/></w:sectPr></w:body></w:document>
        """
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
        """
        return zipStored(entries: [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rels.utf8)),
            ("word/document.xml", Data(documentXML.utf8)),
        ])
    }

    private static func escapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func paragraphXML(_ text: String, style: String?,
                                     sizePt: Double,
                                     bold: Bool) -> String {
        let styleXML = style.map {
            "<w:pStyle w:val=\"\($0)\"/>"
        } ?? ""
        let halfPoints = Int((sizePt * 2).rounded())
        let runs = text.split(separator: "\n",
                              omittingEmptySubsequences: false)
            .map { line in
                "<w:r><w:rPr>\(bold ? "<w:b/>" : "")"
                    + "<w:sz w:val=\"\(halfPoints)\"/></w:rPr>"
                    + "<w:t xml:space=\"preserve\">"
                    + "\(escapeXML(String(line)))</w:t></w:r>"
            }
            .joined(separator: "<w:r><w:br/></w:r>")
        return "<w:p><w:pPr>\(styleXML)</w:pPr>\(runs)</w:p>"
    }

    // MARK: Stored zip writer

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc >> 1) ^ (0xEDB8_8320 & (0 &- (crc & 1)))
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    static func zipStored(entries: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var central = Data()
        func append16(_ value: UInt16, to data: inout Data) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func append32(_ value: UInt32, to data: inout Data) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let offset = UInt32(archive.count)
            append32(0x0403_4B50, to: &archive)  // local file header
            append16(20, to: &archive)           // version needed
            append16(0x0800, to: &archive)       // UTF-8 names
            append16(0, to: &archive)            // stored
            append16(0, to: &archive)            // mod time
            append16(0x21, to: &archive)         // mod date 1980-01-01
            append32(crc, to: &archive)
            append32(UInt32(entry.data.count), to: &archive)
            append32(UInt32(entry.data.count), to: &archive)
            append16(UInt16(name.count), to: &archive)
            append16(0, to: &archive)
            archive.append(name)
            archive.append(entry.data)

            append32(0x0201_4B50, to: &central)  // central directory
            append16(20, to: &central)
            append16(20, to: &central)
            append16(0x0800, to: &central)
            append16(0, to: &central)
            append16(0, to: &central)
            append16(0x21, to: &central)
            append32(crc, to: &central)
            append32(UInt32(entry.data.count), to: &central)
            append32(UInt32(entry.data.count), to: &central)
            append16(UInt16(name.count), to: &central)
            append16(0, to: &central)  // extra
            append16(0, to: &central)  // comment
            append16(0, to: &central)  // disk
            append16(0, to: &central)  // internal attrs
            append32(0, to: &central)  // external attrs
            append32(offset, to: &central)
            central.append(name)
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        append32(0x0605_4B50, to: &archive)  // end of central directory
        append16(0, to: &archive)
        append16(0, to: &archive)
        append16(UInt16(entries.count), to: &archive)
        append16(UInt16(entries.count), to: &archive)
        append32(UInt32(central.count), to: &archive)
        append32(centralOffset, to: &archive)
        append16(0, to: &archive)
        return archive
    }
}
