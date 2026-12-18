import SwiftUI

/// Custom notebook canvas renderer. Stored `[x, y, pressure]` triples
/// are the source of truth (no PencilKit); this draws them directly.
/// Paint order replicates web render.ts: highlighter strokes hoist
/// under everything (multiply on light paper, screen on dark), the
/// rest paint in element array (z) order. Paper colour comes from the
/// page's recorded paperMode, never the app theme — a dark page stays
/// dark in a light app and vice versa. Committed elements render in
/// one Canvas; the live stroke is a separate overlay Canvas in the
/// editor, so finger drawing never re-renders the whole page
/// (incremental rendering for A10-class devices).
struct NotebookPageCanvas: View {
    let page: NotePageModel
    let files: FileStorageService
    /// Live in-progress stroke triples, drawn above committed ink.
    var liveStroke: (tool: StrokeTool, points: [Double], color: String,
                     width: Double, opacity: Double)? = nil
    var selectedElementID: String? = nil

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / page.width,
                            size.height / page.height)
            var context = context
            context.scaleBy(x: scale, y: scale)
            Self.draw(page: page, files: files, in: &context)
            if let liveStroke {
                Self.drawStroke(
                    tool: liveStroke.tool, points: liveStroke.points,
                    color: liveStroke.color, width: liveStroke.width,
                    opacity: liveStroke.opacity, paperMode: page.paperMode,
                    in: &context)
            }
            if let selectedElementID,
               let element = page.elements.first(
                   where: { $0.id == selectedElementID }) {
                let b = element.bounds
                let rect = CGRect(x: b.x - 6, y: b.y - 6,
                                  width: b.width + 12, height: b.height + 12)
                context.stroke(
                    Path(roundedRect: rect, cornerRadius: 6),
                    with: .color(K.coralInk.color),
                    style: StrokeStyle(lineWidth: 2 / scale, dash: [8, 6]))
            }
        }
        .aspectRatio(page.width / page.height, contentMode: .fit)
    }

    static func draw(page: NotePageModel, files: FileStorageService,
                     in context: inout GraphicsContext) {
        let mode = page.paperMode
        // Paper + template pattern.
        context.fill(
            Path(CGRect(x: 0, y: 0, width: page.width, height: page.height)),
            with: .color(Color(UIColor(hex: mode.paperHex))))
        drawTemplate(page: page, in: &context)
        // PDF/image background over paper, under all ink (web order).
        if let background = page.background,
           let image = NotebookImageCache.shared.image(
               forSrc: background, files: files) {
            context.draw(
                Image(uiImage: image),
                in: CGRect(x: 0, y: 0, width: page.width,
                           height: page.height))
        }
        let highlighters = page.elements.filter {
            $0.type == "stroke" && $0.tool == .highlighter
        }
        let rest = page.elements.filter {
            !($0.type == "stroke" && $0.tool == .highlighter)
        }
        for element in highlighters {
            drawElement(element, page: page, files: files, in: &context)
        }
        for element in rest {
            drawElement(element, page: page, files: files, in: &context)
        }
    }

    private static func drawTemplate(page: NotePageModel,
                                     in context: inout GraphicsContext) {
        let opacity = Double(page.templateOpacity) / 100
        guard opacity > 0, page.template != .blank else { return }
        let ink = Color(UIColor(hex: page.paperMode.inkHex))
            .opacity(0.28 * opacity)
        let margin = 48.0
        let width = page.width, height = page.height
        func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double,
                  lineWidth: Double = 1) {
            var path = Path()
            path.move(to: CGPoint(x: x1, y: y1))
            path.addLine(to: CGPoint(x: x2, y: y2))
            context.stroke(path, with: .color(ink), lineWidth: lineWidth)
        }
        switch page.template {
        case .blank:
            break
        case .lined:
            var y = margin + 44
            while y < height - margin { line(margin, y, width - margin, y); y += 44 }
        case .grid, .graph:
            let step = page.template == .graph ? 22.0 : 44.0
            var x = margin
            while x < width - margin { line(x, margin, x, height - margin); x += step }
            var y = margin
            while y < height - margin { line(margin, y, width - margin, y); y += step }
        case .dotted:
            var x = margin
            while x < width - margin {
                var y = margin
                while y < height - margin {
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - 2, y: y - 2,
                                               width: 4, height: 4)),
                        with: .color(ink))
                    y += 44
                }
                x += 44
            }
        case .cornell:
            line(width * 0.32, margin, width * 0.32, height - margin - 140)
            line(margin, height - margin - 140, width - margin,
                 height - margin - 140)
            var y = margin + 44
            while y < height - margin - 140 {
                line(width * 0.32, y, width - margin, y)
                y += 44
            }
        case .checklist:
            var y = margin + 34
            while y < height - margin {
                context.stroke(
                    Path(CGRect(x: margin, y: y - 11, width: 16, height: 16)),
                    with: .color(ink), lineWidth: 1)
                line(margin + 36, y, width - margin, y)
                y += 44
            }
        case .music:
            var y = margin + 48
            while y < height - margin {
                for offset in 0..<5 {
                    line(margin, y + Double(offset) * 10,
                         width - margin, y + Double(offset) * 10)
                }
                y += 52
            }
        }
    }

    static func drawStroke(tool: StrokeTool, points: [Double],
                           color: String, width: Double, opacity: Double,
                           paperMode: NotePaperMode,
                           in context: inout GraphicsContext) {
        guard points.count >= 6 else { return }
        var context = context
        context.opacity = opacity
        if tool == .highlighter {
            context.blendMode = paperMode == .dark ? .screen : .multiply
        }
        let strokeColor = Color(UIColor(hex: color))
        var index = 0
        while index + 5 < points.count {
            let pressure = points[index + 5]
            let radius = StrokeGeometry.radius(
                width: width, pressure: pressure, tool: tool)
            var path = Path()
            path.move(to: CGPoint(x: points[index], y: points[index + 1]))
            path.addLine(to: CGPoint(x: points[index + 3],
                                     y: points[index + 4]))
            context.stroke(
                path, with: .color(strokeColor),
                style: StrokeStyle(lineWidth: radius * 2, lineCap: .round,
                                   lineJoin: .round))
            index += 3
        }
        // Single dot for a tap-length stroke.
        if points.count == 6 {
            let radius = StrokeGeometry.radius(
                width: width, pressure: points[2], tool: tool)
            context.fill(
                Path(ellipseIn: CGRect(
                    x: points[0] - radius, y: points[1] - radius,
                    width: radius * 2, height: radius * 2)),
                with: .color(strokeColor))
        }
    }

    private static func drawElement(_ element: NoteElementModel,
                                    page: NotePageModel,
                                    files: FileStorageService,
                                    in context: inout GraphicsContext) {
        let b = element.bounds
        let rect = CGRect(x: b.x, y: b.y, width: b.width, height: b.height)
        switch element.type {
        case "stroke":
            drawStroke(tool: element.tool, points: element.points,
                       color: element.color, width: element.width,
                       opacity: element.opacity, paperMode: page.paperMode,
                       in: &context)
        case "text":
            let alignment: TextAlignment = element.align == "center"
                ? .center : element.align == "right" ? .trailing : .leading
            let text = Text(element.text)
                .font(.system(size: element.fontSize,
                              weight: element.bold ? .bold : .regular))
                .italic(element.italic)
                .foregroundColor(Color(UIColor(hex: element.color)))
                .multilineTextAlignment(alignment)
            var clipped = context
            clipped.clip(to: Path(rect))
            let resolved = clipped.resolve(text)
            _ = resolved.measure(in: CGSize(width: rect.width,
                                            height: rect.height))
            clipped.draw(resolved, at: rect.origin, anchor: .topLeading)
        case "sticky":
            context.fill(
                Path(roundedRect: rect, cornerRadius: 4),
                with: .color(Color(UIColor(hex: element.color))))
            var clipped = context
            let inset = rect.insetBy(dx: 10, dy: 10)
            clipped.clip(to: Path(inset))
            let resolved = clipped.resolve(
                Text(element.text).font(.system(size: 20))
                    .foregroundColor(Color(UIColor(hex: "#1f2937"))))
            _ = resolved.measure(in: CGSize(width: inset.width,
                                            height: inset.height))
            clipped.draw(resolved, at: inset.origin, anchor: .topLeading)
        case "tape":
            // Hidden tape covers the answer; revealed tape is translucent
            // and shows its label.
            let tapeColor = Color(UIColor(hex: element.color))
            context.fill(
                Path(roundedRect: rect, cornerRadius: 3),
                with: .color(tapeColor.opacity(element.revealed ? 0.35 : 0.95)))
            if element.revealed, !element.label.isEmpty {
                context.draw(
                    Text(element.label).font(.system(size: 20, weight: .medium))
                        .foregroundColor(Color(UIColor(hex: "#1f2937"))),
                    at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            }
        case "shape":
            let stroke = Color(UIColor(hex: element.strokeColor))
            let fill = element.fillColor.map {
                Color(UIColor(hex: $0))
            }
            switch element.shape {
            case .rect, .ellipse:
                let path = element.shape == .rect
                    ? Path(roundedRect: rect, cornerRadius: 4)
                    : Path(ellipseIn: rect)
                if let fill { context.fill(path, with: .color(fill)) }
                context.stroke(path, with: .color(stroke),
                               lineWidth: element.strokeWidth)
            case .line, .arrow:
                let start = CGPoint(x: element.x, y: element.y)
                let end = CGPoint(x: element.x + element.width,
                                  y: element.y + element.height)
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                context.stroke(
                    path, with: .color(stroke),
                    style: StrokeStyle(lineWidth: element.strokeWidth,
                                       lineCap: .round))
                if element.shape == .arrow {
                    let angle = atan2(end.y - start.y, end.x - start.x)
                    let head = 16.0
                    var arrow = Path()
                    arrow.move(to: end)
                    arrow.addLine(to: CGPoint(
                        x: end.x - head * cos(angle - 0.45),
                        y: end.y - head * sin(angle - 0.45)))
                    arrow.move(to: end)
                    arrow.addLine(to: CGPoint(
                        x: end.x - head * cos(angle + 0.45),
                        y: end.y - head * sin(angle + 0.45)))
                    context.stroke(
                        arrow, with: .color(stroke),
                        style: StrokeStyle(lineWidth: element.strokeWidth,
                                           lineCap: .round))
                }
            }
        case "image":
            if let image = NotebookImageCache.shared.image(
                forSrc: element.src, files: files) {
                context.draw(Image(uiImage: image), in: rect)
            } else {
                context.stroke(Path(rect), with: .color(K.hairlineStrong.color),
                               lineWidth: 1)
                context.draw(
                    Text(element.alt.isEmpty ? "Image unavailable"
                         : element.alt)
                        .font(.system(size: 16))
                        .foregroundColor(K.paperMuted.color),
                    at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
            }
        case "audio":
            context.fill(
                Path(roundedRect: rect, cornerRadius: 10),
                with: .color(Color(UIColor(hex: page.paperMode.inkHex))
                    .opacity(0.08)))
            context.draw(
                Text("▶ \(element.label.isEmpty ? "Recording" : element.label)"
                     + (AudioRules.durationLabel(element.durationMs)
                        .map { " · \($0)" } ?? ""))
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(Color(UIColor(hex: page.paperMode.inkHex))),
                at: CGPoint(x: rect.minX + 14, y: rect.minY + 12),
                anchor: .topLeading)
            let bars = element.waveform
            if !bars.isEmpty {
                let barWidth = max(2, (rect.width - 28) / Double(bars.count) - 2)
                for (index, peak) in bars.enumerated() {
                    let barHeight = max(3, peak * 26)
                    let x = rect.minX + 14
                        + Double(index) * (barWidth + 2)
                    context.fill(
                        Path(roundedRect: CGRect(
                            x: x, y: rect.maxY - 10 - barHeight,
                            width: barWidth, height: barHeight),
                            cornerRadius: 1),
                        with: .color(K.coralInk.color))
                }
            }
        default:
            break
        }
    }
}

/// Page thumbnail for grids: same renderer, no live ink. Rendering is
/// lazy per visible cell (LazyVGrid), images via the shared cache.
struct NotebookPageThumbnail: View {
    let page: NotePageModel
    let files: FileStorageService
    var body: some View {
        NotebookPageCanvas(page: page, files: files)
            .background(Color(UIColor(hex: page.paperMode.paperHex)))
            .overlay(RoundedRectangle(cornerRadius: 4)
                .stroke(K.hairline.color))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}
