import SwiftUI

/// Shared question presentation for Study / Quiz / Cram (UI draft 2.6/2.7).
/// Answers shuffle everywhere: options, ordering items, both matching
/// columns independently, word-bank pool, true/false order — shuffled
/// once per presentation (seeded) and stable through re-renders.
/// `given` is the web-serialized response string, so grading is exact.
struct QuestionAnswerView: View {
    let question: QuestionModel
    let presentation: QuestionPresentation
    @Binding var given: String
    /// Study reveals correctness; quiz passes false (no instant feedback).
    var revealed: Bool = false
    var correct: Bool? = nil
    /// Flashcard self-grade state lives with the session.
    @Binding var flashcardRevealed: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var deviceSettings: DeviceLocalSettings
    @State private var selectedLeft: String?
    @State private var matchingPairs: [MatchPair] = []
    @State private var ordering: [String] = []
    @State private var wordBankFills: [String] = []
    @State private var selectedBlank: Int?

    private var motionOff: Bool {
        reduceMotion || deviceSettings.inAppReduceMotion || deviceSettings.potatoMode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                if let type = question.type {
                    Label(type.label, systemImage: type.systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(K.grape.color)
                }
                MonoCount(text: question.typeRaw, size: .caption)
                if let concept = question.concept, !concept.isEmpty {
                    MonoCount(text: concept, size: .caption)
                }
            }
            Text(question.prompt)
                .font(DesignTokens.Typography.title(20))
                .foregroundStyle(K.ink.color)
                .accessibilityAddTraits(.isHeader)
            content
            if revealed, let correct {
                HStack(spacing: 8) {
                    Image(systemName: correct ? "checkmark.circle.fill"
                          : "xmark.circle.fill")
                        .foregroundStyle(correct ? K.grape.color : K.coralInk.color)
                    Text(correct ? "Correct" : "Not quite")
                        .font(.headline).foregroundStyle(K.ink.color)
                }
                .accessibilityElement(children: .combine)
                if !correct {
                    Text("Answer: \(Grading.displayAnswer(question))")
                        .font(.subheadline).foregroundStyle(K.ink.color)
                }
                if let explanation = Grading.feedbackExplanation(
                    question, given: given, correct: correct) {
                    DisclosureGroup("Explanation") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(explanation)
                            if let simple = question.tutor?.simple {
                                Text(simple)
                            }
                            if let mnemonic = question.tutor?.mnemonic {
                                Text("Memory hook: \(mnemonic)")
                            }
                        }
                        .font(.subheadline).foregroundStyle(K.mutedInk.color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(K.ink.color)
                }
            }
        }
        .onAppear { restoreState() }
        .onChange(of: question.id) { _ in restoreState() }
    }

    @ViewBuilder
    private var content: some View {
        switch question.type {
        case .flashcard:
            flashcard
        case .multipleChoice:
            optionList(options: presentation.options, multiSelect: false)
        case .multipleSelect:
            optionList(options: presentation.options, multiSelect: true)
        case .trueFalse:
            optionList(options: presentation.trueFalseOptions, multiSelect: false)
        case .fillBlank, .shortAnswer:
            typedAnswer
        case .ordering:
            orderingList
        case .matching:
            matchingColumns
        case .wordBank:
            wordBank
        case .none:
            ErrorBanner(message: "This question couldn't be shown. Its type "
                        + "\"\(question.typeRaw)\" is not one of the nine Knowly types.")
        }
    }

    // MARK: Flashcard

    private var flashcard: some View {
        HeroCard {
            VStack(alignment: .leading, spacing: 12) {
                if flashcardRevealed {
                    Text(question.answer)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(K.coralInk.color)
                        .accessibilityLabel("Answer: \(question.answer)")
                    if let explanation = question.explanation {
                        Text(explanation).font(.subheadline)
                            .foregroundStyle(K.mutedInk.color)
                    }
                } else {
                    Text("Tap to flip").font(.subheadline)
                        .foregroundStyle(K.mutedInk.color)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        }
        .onTapGesture {
            withAnimation(motionOff ? nil
                          : .easeInOut(duration: DesignTokens.Motion.standard / 1000)) {
                flashcardRevealed.toggle()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(flashcardRevealed
                            ? "Answer: \(question.answer)"
                            : "Flashcard front. \(question.prompt)")
        .accessibilityHint(flashcardRevealed ? "Tap to hide the answer"
                           : "Show answer")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Choice

    private func isChosen(_ option: String, multiSelect: Bool) -> Bool {
        multiSelect
            ? Grading.parseMultipleSelect(given).contains(option)
            : given == option
    }

    private func optionList(options: [String], multiSelect: Bool) -> some View {
        VStack(spacing: 10) {
            ForEach(options, id: \.self) { option in
                let chosen = isChosen(option, multiSelect: multiSelect)
                Button {
                    guard !revealed else { return }
                    if multiSelect {
                        var selected = Grading.parseMultipleSelect(given)
                        if selected.contains(option) {
                            selected.removeAll { $0 == option }
                        } else {
                            selected.append(option)
                        }
                        given = Grading.serializeMultipleSelect(selected)
                    } else {
                        given = option
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: chosen
                              ? (multiSelect ? "checkmark.square.fill"
                                 : "largecircle.fill.circle")
                              : (multiSelect ? "square" : "circle"))
                            .foregroundStyle(chosen ? K.coralInk.color
                                             : K.hairlineStrong.color)
                        Text(option).font(.body).foregroundStyle(K.ink.color)
                            .multilineTextAlignment(.leading)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 56)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(
                        chosen ? K.coralInk.color : K.hairlineStrong.color,
                        lineWidth: chosen ? 2 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option)
                .accessibilityValue(chosen ? "Selected" : "Not selected")
                .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
            }
            if multiSelect {
                Text("Select all that apply, then check.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        }
    }

    // MARK: Typed

    private var typedAnswer: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(question.type == .fillBlank ? "Fill in the blank"
                      : "Your answer", text: $given, axis: .vertical)
                .font(.body)
                .autocorrectionDisabled(false)
                .frame(minHeight: 52)
                .disabled(revealed)
                .accessibilityLabel("Your answer")
            Rectangle().fill(K.hairlineStrong.color).frame(height: 1)
        }
    }

    // MARK: Ordering (move buttons are the accessible reorder path)

    private var orderingList: some View {
        VStack(spacing: 10) {
            ForEach(Array(ordering.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 12) {
                    MonoCount(text: "\(index + 1)", size: .body)
                    Text(item).font(.body).foregroundStyle(K.ink.color)
                    Spacer()
                    Button {
                        moveOrdering(from: index, by: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(index == 0 || revealed)
                    .accessibilityLabel("Move \(item) up")
                    Button {
                        moveOrdering(from: index, by: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .disabled(index == ordering.count - 1 || revealed)
                    .accessibilityLabel("Move \(item) down")
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 56)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.hairlineStrong.color))
            }
            Text("Use the arrows to put these in order.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }

    private func moveOrdering(from index: Int, by delta: Int) {
        let target = index + delta
        guard ordering.indices.contains(index),
              ordering.indices.contains(target) else { return }
        ordering.swapAt(index, target)
        given = Grading.serializeOrdering(ordering)
    }

    // MARK: Matching (tap left, then right)

    private var matchingColumns: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 10) {
                    ForEach(presentation.matchingLeft, id: \.self) { left in
                        matchChip(left, selected: selectedLeft == left,
                                  paired: matchingPairs.contains { $0.left == left }) {
                            guard !revealed else { return }
                            selectedLeft = selectedLeft == left ? nil : left
                        }
                    }
                }
                VStack(spacing: 10) {
                    ForEach(presentation.matchingRight, id: \.self) { right in
                        matchChip(right, selected: false,
                                  paired: matchingPairs.contains { $0.right == right }) {
                            guard !revealed, let left = selectedLeft else { return }
                            matchingPairs.removeAll {
                                $0.left == left || $0.right == right
                            }
                            matchingPairs.append(MatchPair(left: left, right: right))
                            selectedLeft = nil
                            given = Grading.serializeMatching(matchingPairs)
                        }
                    }
                }
            }
            if !matchingPairs.isEmpty {
                ForEach(matchingPairs, id: \.left) { pair in
                    HStack {
                        Text("\(pair.left) → \(pair.right)")
                            .font(.subheadline).foregroundStyle(K.ink.color)
                        Spacer()
                        Button("Remove") {
                            matchingPairs.removeAll { $0.left == pair.left }
                            given = matchingPairs.isEmpty ? ""
                                : Grading.serializeMatching(matchingPairs)
                        }
                        .frame(minHeight: 44)
                        .disabled(revealed)
                        .accessibilityLabel("Remove pair \(pair.left) and \(pair.right)")
                    }
                }
            }
            Text("Tap an item on the left, then its match on the right.")
                .font(.footnote).foregroundStyle(K.mutedInk.color)
        }
    }

    private func matchChip(_ text: String, selected: Bool, paired: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.body)
                .foregroundStyle(paired ? K.mutedInk.color : K.ink.color)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, 10)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(
                    selected ? K.coralInk.color : K.hairlineStrong.color,
                    lineWidth: selected ? 2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityValue(paired ? "Paired" : selected ? "Selected" : "Not paired")
    }

    // MARK: Word bank (tap a blank, then a word; or tap words in order)

    private var wordBank: some View {
        let segments = Grading.splitBlanks(question.prompt)
        let blankCount = max(Grading.countBlanks(question.prompt),
                             question.blanks?.count ?? 0)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<blankCount, id: \.self) { index in
                    HStack(spacing: 10) {
                        MonoCount(text: "Blank \(index + 1)", size: .footnote)
                        Button {
                            selectedBlank = index
                        } label: {
                            Text(wordBankFills.indices.contains(index)
                                 && !wordBankFills[index].isEmpty
                                 ? wordBankFills[index] : "___")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(K.ink.color)
                                .frame(minWidth: 120, minHeight: 44)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(
                                    selectedBlank == index ? K.coralInk.color
                                        : K.hairlineStrong.color,
                                    lineWidth: selectedBlank == index ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Blank \(index + 1), "
                            + (wordBankFills.indices.contains(index)
                               && !wordBankFills[index].isEmpty
                               ? wordBankFills[index] : "empty"))
                        if segments.indices.contains(index + 1),
                           !segments[index + 1].isEmpty {
                            Text(segments[index + 1]).font(.footnote)
                                .foregroundStyle(K.mutedInk.color)
                        }
                    }
                }
            }
            FlowChips(words: presentation.wordBankPool,
                      used: wordBankFills) { word in
                guard !revealed else { return }
                var fills = wordBankFills
                while fills.count < blankCount { fills.append("") }
                if let target = selectedBlank, fills.indices.contains(target) {
                    fills[target] = word
                } else if let empty = fills.firstIndex(of: "") {
                    fills[empty] = word
                } else {
                    return
                }
                wordBankFills = fills
                selectedBlank = fills.firstIndex(of: "")
                given = fills.contains("") ? ""
                    : Grading.serializeWordBank(fills)
            }
            if wordBankFills.contains(where: { !$0.isEmpty }) {
                Button("Clear blanks") {
                    wordBankFills = Array(repeating: "", count: blankCount)
                    selectedBlank = 0
                    given = ""
                }
                .frame(minHeight: 44)
                .disabled(revealed)
            }
        }
    }

    // MARK: Restore in-progress given (quiz resume / re-render)

    private func restoreState() {
        switch question.type {
        case .ordering:
            ordering = Grading.parseOrdering(given, items: question.items ?? [])
                ?? presentation.orderingItems
            if given.isEmpty { given = Grading.serializeOrdering(ordering) }
        case .matching:
            matchingPairs = given.isEmpty ? [] : given
                .components(separatedBy: Grading.itemSeparator)
                .compactMap { chunk in
                    let parts = chunk.components(separatedBy: Grading.pairSeparator)
                    return parts.count == 2
                        ? MatchPair(left: parts[0], right: parts[1]) : nil
                }
            selectedLeft = nil
        case .wordBank:
            let count = max(Grading.countBlanks(question.prompt),
                            question.blanks?.count ?? 0)
            let parts = given.isEmpty ? []
                : given.components(separatedBy: Grading.itemSeparator)
            wordBankFills = (0..<count).map {
                parts.indices.contains($0) ? parts[$0] : ""
            }
            selectedBlank = wordBankFills.firstIndex(of: "") ?? 0
        default:
            break
        }
    }
}

/// Simple wrapping chip row (no layout library; iOS 16 safe).
struct FlowChips: View {
    let words: [String]
    var used: [String] = []
    var action: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(stride(from: 0, to: words.count, by: 3)), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(words[start..<min(start + 3, words.count)], id: \.self) { word in
                        Button(word) { action(word) }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(used.contains(word)
                                             ? K.mutedInk.color : K.onAccent.color)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(used.contains(word)
                                        ? K.surface2.color : K.grape.color)
                            .clipShape(Capsule())
                            .accessibilityLabel("Word \(word)")
                            .accessibilityValue(used.contains(word) ? "Used" : "Available")
                    }
                }
            }
        }
    }
}

/// Real-screen scaffold: Bound Edition + homepage accents (dot grid,
/// coral rule, mono counts), Knowly fonts, no demo banner, no boxes
/// that stick out in dark mode.
struct LearningScreen<Content: View>: View {
    @Environment(\.appearancePolicy) private var appearance
    let title: String
    var showDotGrid = true
    let content: Content
    init(_ title: String, showDotGrid: Bool = true,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.showDotGrid = showDotGrid
        self.content = content()
    }
    var body: some View {
        ScrollView {
            // LazyVStack (Phase 8 perf): every real screen rides this
            // scaffold, so long lists no longer build every row up
            // front on A10. Density scales the vertical rhythm.
            LazyVStack(alignment: .leading,
                       spacing: 20 * appearance.spacingScale) {
                if showDotGrid {
                    ZStack(alignment: .leading) {
                        DotGridBackground().frame(height: 64)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(title)
                                .font(DesignTokens.Typography.display(32))
                                .accessibilityAddTraits(.isHeader)
                            Rectangle().fill(K.coralInk.color)
                                .frame(width: 64, height: 3)
                        }
                        .foregroundStyle(K.ink.color)
                    }
                }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .font(DesignTokens.Typography.body())
        .background(K.paper.color.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(K.paper.color, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}
