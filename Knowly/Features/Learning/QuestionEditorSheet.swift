import SwiftUI

/// Question editor for all nine types (UI draft 2.5). Sentence-case type
/// menu with the exact raw value in a mono caption; the editor stores the
/// correct order — study shuffles. Canonical answer strings are rebuilt
/// from structured fields on save, matching web interactive.ts.
struct QuestionEditorSheet: View {
    @EnvironmentObject private var learning: LearningStore
    @Environment(\.dismiss) private var dismiss
    let deckID: String
    let question: QuestionModel?

    @State private var type: QuestionType = .multipleChoice
    @State private var prompt = ""
    @State private var answer = ""
    @State private var options: [String] = ["", ""]
    @State private var correctOption = ""
    @State private var correctOptions: Set<String> = []
    @State private var trueFalseAnswer = "True"
    @State private var items: [String] = ["", ""]
    @State private var pairs: [MatchPair] = [MatchPair(left: "", right: "")]
    @State private var blanks: [String] = [""]
    @State private var distractors = ""
    @State private var explanation = ""
    @State private var concept = ""
    @State private var hint = ""
    @State private var difficulty = "medium"
    @State private var bookmarked = false
    @State private var suspended = false
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmingDelete = false

    private var validationError: String? {
        if prompt.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Add a question prompt."
        }
        switch type {
        case .flashcard, .fillBlank, .shortAnswer:
            if answer.trimmingCharacters(in: .whitespaces).isEmpty {
                return "Add the answer."
            }
        case .multipleChoice:
            let filled = options.filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
            }
            if filled.count < 2 { return "Add at least two options." }
            if !filled.contains(correctOption) {
                return "Mark which option is correct."
            }
        case .multipleSelect:
            let filled = options.filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
            }
            if filled.count < 2 { return "Add at least two options." }
            if correctOptions.isEmpty {
                return "Mark at least one correct option."
            }
        case .trueFalse:
            break
        case .ordering:
            if items.filter({ !$0.trimmingCharacters(
                in: .whitespaces).isEmpty }).count < 2 {
                return "Add at least two items, in correct order."
            }
        case .matching:
            if pairs.filter({ !$0.left.isEmpty && !$0.right.isEmpty }).isEmpty {
                return "Add at least one pair."
            }
        case .wordBank:
            if !prompt.contains(Grading.blankToken) {
                return "Put ___ in the prompt where each blank goes."
            }
            if blanks.contains(where: {
                $0.trimmingCharacters(in: .whitespaces).isEmpty
            }) {
                return "Fill in every blank answer."
            }
            if blanks.count != Grading.countBlanks(prompt) {
                return "Blank answers must match the ___ count in the prompt."
            }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Type") {
                    Picker("Question type", selection: $type) {
                        ForEach(QuestionType.allCases, id: \.rawValue) { candidate in
                            Text(candidate.label).tag(candidate)
                        }
                    }
                    .frame(minHeight: 44)
                    MonoCount(text: "Raw value: \(type.rawValue)", size: .caption)
                    Picker("Difficulty", selection: $difficulty) {
                        Text("Easy").tag("easy")
                        Text("Medium").tag("medium")
                        Text("Hard").tag("hard")
                    }
                    .frame(minHeight: 44)
                }
                Section(type == .flashcard ? "Front" : "Question") {
                    TextField("Question prompt", text: $prompt, axis: .vertical)
                        .frame(minHeight: 52)
                    TextField("Concept (optional)", text: $concept)
                        .frame(minHeight: 44)
                }
                typeFields
                Section("Explanation") {
                    TextField("Explanation (optional)", text: $explanation,
                              axis: .vertical)
                        .frame(minHeight: 44)
                    TextField("Hint (optional)", text: $hint, axis: .vertical)
                        .frame(minHeight: 44)
                }
                Section("This card") {
                    Toggle("Bookmark", isOn: $bookmarked).frame(minHeight: 44)
                    Toggle("Suspended (excluded from review)", isOn: $suspended)
                        .frame(minHeight: 44)
                    TextField("Private note (optional)", text: $note,
                              axis: .vertical)
                        .frame(minHeight: 44)
                }
                if let validationError {
                    Label(validationError, systemImage: "exclamationmark.circle")
                        .font(.footnote).foregroundStyle(K.coralInk.color)
                }
                if question != nil {
                    Button("Delete question", role: .destructive) {
                        confirmingDelete = true
                    }
                    .frame(minHeight: 44)
                }
            }
            .font(DesignTokens.Typography.body())
            .navigationTitle(question == nil ? "Add question" : "Edit question")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(validationError != nil)
                }
            }
            .confirmationDialog("Delete this question?",
                                isPresented: $confirmingDelete,
                                titleVisibility: .visible) {
                Button("Delete question", role: .destructive) {
                    if let question {
                        Task {
                            await learning.deleteQuestion(
                                deckID: deckID, questionID: question.id)
                            dismiss()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear(perform: load)
        }
    }

    @ViewBuilder
    private var typeFields: some View {
        switch type {
        case .flashcard:
            Section("Back") {
                TextField("Answer", text: $answer, axis: .vertical)
                    .frame(minHeight: 52)
            }
        case .fillBlank, .shortAnswer:
            Section("Accepted answer") {
                TextField("Answer", text: $answer, axis: .vertical)
                    .frame(minHeight: 52)
                Text(type == .fillBlank
                     ? "Near matches count at 80% word overlap, as on web."
                     : "Near matches count at 55% word overlap, as on web.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        case .multipleChoice, .multipleSelect:
            Section("Options") {
                ForEach(options.indices, id: \.self) { index in
                    HStack(spacing: 10) {
                        Button {
                            toggleCorrect(options[index])
                        } label: {
                            Image(systemName: isCorrect(options[index])
                                  ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isCorrect(options[index])
                                                 ? K.coralInk.color
                                                 : K.hairlineStrong.color)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mark option \(index + 1) correct")
                        .accessibilityValue(isCorrect(options[index])
                                            ? "Correct" : "Not correct")
                        TextField("Option \(index + 1)", text: $options[index])
                            .frame(minHeight: 44)
                    }
                }
                Button("Add option") { options.append("") }
                    .frame(minHeight: 44)
                if options.count > 2 {
                    Button("Remove last option", role: .destructive) {
                        options.removeLast()
                    }
                    .frame(minHeight: 44)
                }
                Text("Options shuffle at study time; order here is stored.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        case .trueFalse:
            Section("Answer") {
                Picker("Correct answer", selection: $trueFalseAnswer) {
                    Text("True").tag("True")
                    Text("False").tag("False")
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
            }
        case .ordering:
            Section("Items in correct order") {
                ForEach(items.indices, id: \.self) { index in
                    HStack(spacing: 10) {
                        MonoCount(text: "\(index + 1)", size: .footnote)
                        TextField("Item \(index + 1)", text: $items[index])
                            .frame(minHeight: 44)
                        Button {
                            moveItem(index, by: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .disabled(index == 0)
                        .accessibilityLabel("Move item \(index + 1) up")
                        Button {
                            moveItem(index, by: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .disabled(index == items.count - 1)
                        .accessibilityLabel("Move item \(index + 1) down")
                    }
                }
                Button("Add item") { items.append("") }.frame(minHeight: 44)
                Text("Items shuffle at study time; this order is the answer.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        case .matching:
            Section("Pairs") {
                ForEach(pairs.indices, id: \.self) { index in
                    VStack(spacing: 6) {
                        TextField("Left \(index + 1)", text: $pairs[index].left)
                            .frame(minHeight: 44)
                        TextField("Right \(index + 1)", text: $pairs[index].right)
                            .frame(minHeight: 44)
                    }
                }
                Button("Add pair") {
                    pairs.append(MatchPair(left: "", right: ""))
                }
                .frame(minHeight: 44)
                Text("Both columns shuffle independently at study time.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        case .wordBank:
            Section("Blanks") {
                ForEach(blanks.indices, id: \.self) { index in
                    TextField("Blank \(index + 1) answer", text: $blanks[index])
                        .frame(minHeight: 44)
                }
                Button("Sync blanks to prompt") {
                    let count = max(1, Grading.countBlanks(prompt))
                    blanks = (0..<count).map {
                        blanks.indices.contains($0) ? blanks[$0] : ""
                    }
                }
                .frame(minHeight: 44)
                TextField("Extra words, comma separated (optional)",
                          text: $distractors)
                    .frame(minHeight: 44)
                    .autocapitalization(.none)
                Text("Words shuffle at study time.")
                    .font(.footnote).foregroundStyle(K.mutedInk.color)
            }
        }
    }

    private func isCorrect(_ option: String) -> Bool {
        type == .multipleSelect ? correctOptions.contains(option)
            : correctOption == option && !option.isEmpty
    }

    private func toggleCorrect(_ option: String) {
        guard !option.isEmpty else { return }
        if type == .multipleSelect {
            if correctOptions.contains(option) {
                correctOptions.remove(option)
            } else {
                correctOptions.insert(option)
            }
        } else {
            correctOption = option
        }
    }

    private func moveItem(_ index: Int, by delta: Int) {
        let target = index + delta
        guard items.indices.contains(index),
              items.indices.contains(target) else { return }
        items.swapAt(index, target)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let question, let deck = learning.deck(id: deckID) else { return }
        type = question.type ?? .multipleChoice
        prompt = question.prompt
        answer = question.answer
        difficulty = question.difficulty
        concept = question.concept ?? ""
        explanation = question.explanation ?? ""
        hint = question.hint ?? ""
        options = question.options.isEmpty ? ["", ""] : question.options
        correctOption = question.answer
        correctOptions = Set(question.correctOptions
                             ?? Grading.parseMultipleSelect(question.answer))
        trueFalseAnswer = question.answer.lowercased() == "false"
            ? "False" : "True"
        items = question.items ?? ["", ""]
        pairs = question.pairs ?? [MatchPair(left: "", right: "")]
        blanks = question.blanks ?? [""]
        let extras = (question.wordBank ?? []).filter {
            !(question.blanks ?? []).contains($0)
        }
        distractors = extras.joined(separator: ", ")
        bookmarked = deck.isBookmarked(question.id)
        suspended = deck.isSuspended(question.id)
        note = deck.notes[question.id] ?? ""
    }

    private func save() {
        var model = question ?? QuestionModel(type: type, prompt: prompt,
                                              answer: answer)
        model.set("type", .string(type.rawValue))
        model.set("question", .string(prompt))
        model.set("difficulty", .string(difficulty))
        model.setString("concept", concept)
        model.setString("explanation", explanation)
        model.setString("hint", hint)
        // Clear structured fields that no longer apply to the type.
        for key in ["options", "correctOptions", "items", "pairs",
                    "blanks", "wordBank"] {
            model.set(key, nil)
        }
        switch type {
        case .flashcard, .fillBlank, .shortAnswer:
            model.set("answer", .string(answer))
        case .trueFalse:
            model.set("answer", .string(trueFalseAnswer))
        case .multipleChoice:
            let filled = options.filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
            }
            model.setStrings("options", filled)
            model.set("answer", .string(correctOption))
        case .multipleSelect:
            let filled = options.filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
            }
            let correct = filled.filter { correctOptions.contains($0) }
            model.setStrings("options", filled)
            model.setStrings("correctOptions", correct)
            model.set("answer",
                      .string(Grading.serializeMultipleSelect(correct)))
        case .ordering:
            let filled = items.filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
            }
            model.setStrings("items", filled)
            model.set("answer", .string(Grading.serializeOrdering(filled)))
        case .matching:
            let filled = pairs.filter { !$0.left.isEmpty && !$0.right.isEmpty }
            model.set("pairs", .encoding(filled))
            model.set("answer", .string(Grading.serializeMatching(filled)))
        case .wordBank:
            let extras = distractors.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !blanks.contains($0) }
            model.setStrings("blanks", blanks)
            model.setStrings("wordBank", blanks + extras)
            model.set("answer", .string(Grading.serializeWordBank(blanks)))
        }
        Task {
            await learning.upsertQuestion(
                deckID: deckID, question: model, bookmarked: bookmarked,
                note: note, suspended: suspended)
            dismiss()
        }
    }
}
