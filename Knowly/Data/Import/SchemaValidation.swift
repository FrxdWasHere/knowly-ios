import Foundation

/// JSON import validation, ported from web Zod schemas
/// (`src/lib/schema.ts`, `course-schema.ts`, `module-schema.ts` at
/// 4232b19). Validation only: building domain objects (learning paths,
/// canonical answers, generated IDs) is Phase 3/4. Error/warning wording
/// matches web so Prompt Forge feedback stays identical across platforms.
enum SchemaValidation {
    struct Result {
        var ok: Bool { errors.isEmpty }
        var errors: [String] = []
        var warnings: [String] = []
    }

    static let blankToken = "___"
    static let questionTypes = QuestionType.allCases.map(\.rawValue)

    // MARK: Questions

    static func validateQuestions(_ questions: [JSONValue], existing: [JSONValue] = [],
                                  dropInternalDuplicates: Bool) -> Result {
        var result = Result()
        if questions.isEmpty {
            result.errors.append("questions: A question pack needs at least one question")
            return result
        }
        if questions.count > 10_000 {
            result.errors.append("questions: Too many questions (max 10000).")
        }
        let existingText = Set(existing.compactMap { $0["question"]?.stringValue }
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        var seen = Set<String>()
        for (index, question) in questions.enumerated() {
            validateQuestion(question, index: index, into: &result)
            guard let text = question["question"]?.stringValue else { continue }
            let key = text.trimmingCharacters(in: .whitespaces).lowercased()
            if seen.contains(key) {
                if dropInternalDuplicates {
                    result.warnings.append("questions[\(index)]: this question appears more than "
                        + "once in the paste — keeping only the first copy.")
                } else {
                    result.errors.append("questions[\(index)]: this question is a duplicate of "
                        + "an earlier question in this deck.")
                }
            }
            seen.insert(key)
            if existingText.contains(key) {
                result.warnings.append("questions[\(index)]: looks like a duplicate of a "
                    + "question already in this deck.")
            }
            if question["explanation"]?.stringValue == nil {
                result.warnings.append("questions[\(index)]: no explanation given — "
                    + "adding one makes review stronger.")
            }
        }
        result.warnings = Array(result.warnings.prefix(12))
        return result
    }

    private static func strings(_ value: JSONValue?) -> [String]? {
        guard let array = value?.arrayValue else { return nil }
        let mapped = array.map { $0.stringValue }
        return mapped.contains(nil) ? nil : mapped.compactMap { $0 }
    }

    private static func normalizedUnique(_ values: [String]) -> Bool {
        Set(values.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }).count == values.count
    }

    private static func validateQuestion(_ q: JSONValue, index i: Int, into result: inout Result) {
        func error(_ message: String) { result.errors.append("questions[\(i)]: \(message)") }
        func warning(_ message: String) { result.warnings.append("questions[\(i)]: \(message)") }
        guard let type = q["type"]?.stringValue, questionTypes.contains(type) else {
            error("type must be one of \(questionTypes.joined(separator: ", ")).")
            return
        }
        guard let text = q["question"]?.stringValue, !text.isEmpty, text.count <= 20_000 else {
            error("Question text is required")
            return
        }
        if let difficulty = q["difficulty"]?.stringValue,
           !["easy", "medium", "hard"].contains(difficulty) {
            error("difficulty must be easy, medium or hard.")
        }
        var answer = q["answer"]?.stringValue
            ?? q["answer"]?.boolValue.map { $0 ? "true" : "false" }
            ?? q["answer"]?.numberValue.map { String(Int64($0)) } ?? ""
        let options = strings(q["options"]) ?? []
        let whyCorrect = q["tutor"]?["whyCorrect"]?.stringValue?
            .trimmingCharacters(in: .whitespaces)
        switch type {
        case "multiple-choice":
            if options.count < 2 {
                error("multiple-choice questions need at least 2 answer options.")
            } else if !options.contains(answer) {
                error("the correct answer isn't one of the options you listed.")
            }
            if options.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                error("multiple-choice options cannot be blank.")
            }
            if !normalizedUnique(options) { error("multiple-choice options must be unique.") }
            if whyCorrect?.isEmpty ?? true {
                warning("multiple-choice questions should explain why the correct option is right.")
            }
        case "multiple-select":
            let correct = strings(q["correctOptions"]) ?? []
            if options.count < 3 { error("multiple-select questions need at least 3 options.") }
            if options.count > 6 { error("multiple-select questions can have at most 6 options.") }
            if correct.count < 2 { error("multiple-select questions need at least 2 correctOptions.") }
            if !normalizedUnique(options) { error("multiple-select options must be unique.") }
            if !normalizedUnique(correct) { error("correctOptions must not contain duplicates.") }
            if correct.contains(where: { !options.contains($0) }) {
                error("every correctOptions entry must exactly match an option.")
            }
            if correct.count >= options.count, !options.isEmpty {
                error("multiple-select questions need at least one incorrect option.")
            }
            answer = correct.joined(separator: " | ")
        case "true-false":
            if !["true", "false"].contains(answer.lowercased()) {
                error("a true/false answer must be exactly \"true\" or \"false\".")
            }
        case "ordering":
            let items = strings(q["items"]) ?? []
            if items.count < 2 {
                error("ordering questions need at least 2 items, listed in the correct order.")
            } else if items.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                error("ordering items cannot be blank.")
            } else if !normalizedUnique(items) {
                error("ordering items must be unique.")
            } else { answer = items.joined(separator: " | ") }
        case "matching":
            let pairs = q["pairs"]?.arrayValue ?? []
            let lefts = pairs.compactMap { $0["left"]?.stringValue }
            let rights = pairs.compactMap { $0["right"]?.stringValue }
            if pairs.count < 2 {
                error("matching questions need at least 2 pairs — each with a question side and an answer side.")
            } else if lefts.count != pairs.count || rights.count != pairs.count
                        || lefts.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
                        || rights.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                error("every pair needs both the question side and the answer side filled in.")
            } else if !normalizedUnique(lefts) {
                error("matching pairs must have unique question sides.")
            } else if !normalizedUnique(rights) {
                error("matching pairs must have unique answer sides.")
            } else { answer = "pairs" }
        case "fill-blank":
            if !text.contains(blankToken) {
                error("fill-blank questions must include at least one \(blankToken) placeholder in the question text.")
            }
        case "word-bank":
            let slots = text.components(separatedBy: blankToken).count - 1
            let blanks = strings(q["blanks"]) ?? []
            if blanks.isEmpty {
                error("word-bank questions need the correct word for each \(blankToken) blank.")
            } else if slots == 0 {
                error("word-bank questions must include at least one \(blankToken) placeholder in the question text.")
            } else if slots != blanks.count {
                error("there are \(slots) \(blankToken) blank(s) in the question but \(blanks.count) answer word(s).")
            } else if blanks.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                error("word-bank blanks cannot be blank.")
            } else if !normalizedUnique(blanks) {
                error("word-bank blanks must be unique.")
            } else {
                answer = blanks.joined(separator: " | ")
                if (strings(q["wordBank"]) ?? []).count <= blanks.count {
                    warning("no extra wrong words in \"wordBank\" — the blanks will be easy to guess.")
                }
            }
        default:
            break
        }
        if answer.isEmpty, !["multiple-select", "ordering", "matching", "word-bank"].contains(type) {
            error("this \(type) question is missing its correct answer.")
        }
    }

    // MARK: Deck / question pack / course / module

    private static func parseJSON(_ raw: String, into result: inout Result) -> JSONValue? {
        do { return try JSONValue.parse(Data(raw.utf8)) } catch {
            result.errors.append("That text isn't valid JSON — \(error.localizedDescription)")
            return nil
        }
    }

    static func validateDeckJSON(_ raw: String) -> Result {
        var result = Result()
        guard var data = parseJSON(raw, into: &result) else { return result }
        if let array = data.arrayValue {
            data = .object(["title": .string("Imported Deck"), "subject": .string("General"),
                            "questions": .array(array)])
            result.warnings.append("You pasted a plain list of questions — we made a new deck "
                + "named “Imported Deck” for them.")
        }
        guard let title = data["title"]?.stringValue, !title.isEmpty, title.count <= 500 else {
            result.errors.append("title: Deck title is required")
            return result
        }
        guard let questions = data["questions"]?.arrayValue, !questions.isEmpty else {
            result.errors.append("questions: A deck needs at least one question")
            return result
        }
        let inner = validateQuestions(questions, dropInternalDuplicates: false)
        result.errors += inner.errors
        result.warnings += inner.warnings
        return result
    }

    static func validateQuestionPackJSON(_ raw: String, existing: [JSONValue] = []) -> Result {
        var result = Result()
        guard var data = parseJSON(raw, into: &result) else { return result }
        if let array = data.arrayValue { data = .object(["questions": .array(array)]) }
        guard let questions = data["questions"]?.arrayValue, !questions.isEmpty else {
            result.errors.append("questions: A question pack needs at least one question")
            return result
        }
        let inner = validateQuestions(questions, existing: existing, dropInternalDuplicates: true)
        result.errors += inner.errors
        result.warnings += inner.warnings
        return result
    }

    static func validateCourseJSON(_ raw: String) -> Result {
        var result = Result()
        guard var data = parseJSON(raw, into: &result) else { return result }
        if let wrapped = data["course"] {
            data = wrapped
            result.warnings.append("Your file had the course wrapped in an extra layer — "
                + "we fixed it automatically.")
        }
        guard let title = data["title"]?.stringValue, !title.isEmpty else {
            result.errors.append("title: Course title is required")
            return result
        }
        guard let modules = data["modules"]?.arrayValue, !modules.isEmpty else {
            result.errors.append("modules: A course needs at least one module")
            return result
        }
        for (mi, module) in modules.enumerated() {
            if module["title"]?.stringValue?.isEmpty ?? true {
                result.errors.append("modules[\(mi)].title: Module title is required")
            }
            guard let lessons = module["lessons"]?.arrayValue, !lessons.isEmpty else {
                result.errors.append("modules[\(mi)].lessons: A module needs at least one lesson")
                continue
            }
            for (li, lesson) in lessons.enumerated() {
                if lesson["title"]?.stringValue?.isEmpty ?? true {
                    result.errors.append("modules[\(mi)].lessons[\(li)].title: Lesson title is required")
                }
                let questions = lesson["questions"]?.arrayValue ?? []
                if !questions.isEmpty {
                    let inner = validateQuestions(questions, dropInternalDuplicates: false)
                    result.errors += inner.errors.map { "modules[\(mi)].lessons[\(li)].questions: \($0)" }
                }
            }
        }
        return result
    }

    static func validateModuleJSON(_ raw: String) -> Result {
        var result = Result()
        guard var data = parseJSON(raw, into: &result) else { return result }
        if let wrapped = data["module"] {
            data = wrapped
            result.warnings.append("Your file had the module wrapped in an extra layer — "
                + "we fixed it automatically.")
        }
        guard let title = data["title"]?.stringValue, !title.isEmpty else {
            result.errors.append("title: Module title is required")
            return result
        }
        if let difficulty = data["difficulty"]?.numberValue, !(1...3).contains(difficulty) {
            result.errors.append("difficulty: must be between 1 and 3.")
        }
        if (data["blocks"]?.arrayValue ?? []).isEmpty {
            result.warnings.append("This module has no writing yet — add blocks in Edit mode after importing.")
        }
        let questions = data["questions"]?.arrayValue ?? []
        if !questions.isEmpty {
            let inner = validateQuestions(questions, dropInternalDuplicates: false)
            result.errors += inner.errors
            result.warnings += inner.warnings
        }
        return result
    }
}
