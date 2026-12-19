import SwiftUI

/// Draft UI components (UI draft v0.1 section 3). All data shown through
/// these screens is labelled demo/sample data; no backend is wired.
typealias K = DesignTokens.ColorToken

struct DemoBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
            Text("Demo data — draft UI, not your library")
                .font(.footnote.weight(.semibold))
            Spacer()
        }
        .foregroundStyle(K.grape.color)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

struct PrimaryButton: View {
    @Environment(\.appearancePolicy) private var appearance
    let title: String
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(K.coralInk.color)
                .foregroundStyle(K.onAccent.color)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.ink.color,
                            lineWidth: appearance.focusRingWidth))
        }
        .accessibilityLabel(title)
    }
}

struct SecondaryButton: View {
    @Environment(\.appearancePolicy) private var appearance
    let title: String
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.ink.color,
                            lineWidth: max(2, appearance.focusRingWidth)))
                .foregroundStyle(K.ink.color)
        }
    }
}

struct ErrorBanner: View {
    let message: String
    var actionTitle: String? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Rectangle().fill(K.coralInk.color).frame(width: 3)
            VStack(alignment: .leading, spacing: 6) {
                Text(message).font(.subheadline)
                if let actionTitle {
                    Button {} label: {
                        Text(actionTitle)
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            Spacer()
        }
        .foregroundStyle(K.ink.color)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Error: \(message)")
    }
}

struct EmptyStateView: View {
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(message).font(.subheadline).foregroundStyle(K.mutedInk.color)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

struct SkeletonBlock: View {
    var height: CGFloat = 20
    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(K.skeleton.color)
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

struct ProgressRule: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(K.hairline.color)
                Rectangle().fill(K.coralInk.color)
                    .frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        // Same clamp as the bar width, so VoiceOver can never announce
        // an out-of-range percent a caller computed.
        .accessibilityValue("\(Int(min(max(fraction, 0), 1) * 100)) percent")
    }
}

struct HeroCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return content
            .padding(16)
            .background(scheme == .dark ? K.paper.color : K.surface.color)
            .overlay(shape.stroke(scheme == .dark ? K.hairline.color : K.ink.color,
                                  lineWidth: 1))
            .background {
                if scheme != .dark {
                    shape.fill(K.ink.color).offset(x: 3, y: 3)
                }
            }
    }
}

/// Papers/prints: light paper in both modes, sheet palette only.
struct PaperSurface<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .foregroundStyle(K.paperInk.color)
            .background(K.paperSheet.color)
            .environment(\.colorScheme, .light)
    }
}

struct SectionHead: View {
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(DesignTokens.Typography.title()).accessibilityAddTraits(.isHeader)
            Rectangle().fill(K.coralInk.color).frame(width: 48, height: 3)
        }
        .foregroundStyle(K.ink.color)
    }
}

struct MonoCount: View {
    let text: String
    var size: Font.TextStyle = .subheadline
    var body: some View {
        Text(text)
            .font(DesignTokens.Typography.mono(pointSize, relativeTo: size))
            .foregroundStyle(K.mutedInk.color)
    }

    /// Base point size per text style, scaled by Dynamic Type via
    /// Typography.mono's relativeTo (PR #2 CodeRabbit follow-up: the
    /// requested size was previously ignored, always rendering 15pt).
    private var pointSize: CGFloat {
        switch size {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 15
        }
    }
}

/// Compact draft-state showcase: empty / loading / error / offline copy
/// from the draft, shown so Fred can eyeball every state in screenshots.
struct StatesShowcase: View {
    let empty: String
    let error: String
    var body: some View {
        DisclosureGroup("States (draft)") {
            VStack(alignment: .leading, spacing: 12) {
                EmptyStateView(title: "Empty", message: empty)
                VStack(spacing: 8) { SkeletonBlock(); SkeletonBlock(height: 14) }
                    .accessibilityLabel("Loading skeleton")
                ErrorBanner(message: error, actionTitle: "Retry")
                Label("Offline · saved on this device", systemImage: "wifi.slash")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
            .padding(.top, 8)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(K.ink.color)
    }
}

struct DraftScreen<Content: View>: View {
    @Environment(\.appearancePolicy) private var appearance
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        ScrollView {
            // Lazy: long screens materialise rows as they scroll
            // (A10 memory/perf, Phase 8). Density scales rhythm.
            LazyVStack(alignment: .leading,
                       spacing: 20 * appearance.spacingScale) {
                DemoBanner()
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .font(DesignTokens.Typography.body())
        .background(K.paper.color.ignoresSafeArea())
        .navigationTitle(title)
        .toolbarBackground(K.paper.color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

struct DraftRow: View {
    @Environment(\.appearancePolicy) private var appearance
    let title: String
    let detail: String
    var systemImage: String = "doc.text"
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage).foregroundStyle(K.coralInk.color)
                .frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(K.ink.color)
                MonoCount(text: detail, size: .footnote)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(K.mutedInk.color).accessibilityHidden(true)
        }
        .frame(minHeight: appearance.rowMinHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Homepage accent: visible dot-grid texture. Animated drift only when
/// neither Potato nor Reduce Motion is active; static otherwise.
/// Canvas-drawn dots, no blur/materials (A10-safe).
struct DotGridBackground: View {
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var tint: Color = K.coralInk.color

    var body: some View {
        Group {
            if deviceSettings.potatoMode || deviceSettings.inAppReduceMotion || reduceMotion {
                dots(offset: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    dots(offset: CGFloat(t.truncatingRemainder(dividingBy: 12)) / 12 * 18)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func dots(offset: CGFloat) -> some View {
        Canvas { context, size in
            let spacing: CGFloat = 18
            var x = -spacing + offset
            while x < size.width + spacing {
                var y: CGFloat = 6
                while y < size.height {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 3)),
                                 with: .color(tint.opacity(0.35)))
                    y += spacing
                }
                x += spacing
            }
        }
    }
}

/// Flat coral/grape accent block (homepage language), AA text pairing.
struct AccentBlock: View {
    let title: String
    let detail: String
    var grape: Bool = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(detail).font(.footnote.monospaced())
        }
        .foregroundStyle(K.onAccent.color)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(grape ? K.grape.color : K.coralInk.color)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
    }
}

/// Sticker-style library card: colored top rule + hard offset ink shadow
/// in light mode, hairline only in dark (no-box rule).
struct StickerCard: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let detail: String
    var grape: Bool = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(grape ? K.grape.color : K.coralInk.color)
                .frame(width: 56, height: 3)
            Text(title).font(.headline).foregroundStyle(K.ink.color)
            MonoCount(text: detail, size: .footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(scheme == .dark ? K.paper.color : K.surface.color)
        .overlay(shape.stroke(scheme == .dark ? K.hairline.color : K.ink.color, lineWidth: 1))
        .background {
            if scheme != .dark {
                shape.fill(grape ? K.grape.color : K.ink.color).offset(x: 3, y: 3)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
