import Combine
import Foundation

/// Phase 4 store: courses, standalone modules, cheat sheets, progress
/// and reading highlights over the Phase 2 payload repositories.
/// Courses/modules/cheat sheets live in their entities (payload
/// verbatim); `courseProgress`, `moduleProgress` and
/// `readingHighlights` live in the AppState residual under their exact
/// web key names. Every residual write re-reads the fresh residual and
/// overlays only Phase 4 keys, so it can never clobber Phase 3 keys
/// (savedQuizSessions/settings/quizResults) — and LearningStore does
/// the mirror-image overlay for its keys.
@MainActor
final class CourseStore: ObservableObject {
    @Published private(set) var courses: [CourseModel] = []
    @Published private(set) var modules: [ModuleModel] = []
    @Published private(set) var cheatSheets: [CheatSheetModel] = []
    @Published private(set) var courseProgress: [String: JSONValue] = [:]
    @Published private(set) var moduleProgress: [String: JSONValue] = [:]
    @Published private(set) var highlights: [ReadingHighlightModel] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published var errorMessage: String?

    private let store: CoreDataLibraryStore

    init(store: CoreDataLibraryStore) { self.store = store }

    nonisolated static var nowMs: Double { Date().timeIntervalSince1970 * 1000 }

    func course(id: String) -> CourseModel? { courses.first { $0.id == id } }
    func module(id: String) -> ModuleModel? { modules.first { $0.id == id } }
    func cheatSheet(id: String) -> CheatSheetModel? {
        cheatSheets.first { $0.id == id }
    }
    func progress(courseID: String) -> JSONValue? { courseProgress[courseID] }
    func progress(moduleID: String) -> JSONValue? { moduleProgress[moduleID] }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        await load()
    }

    func load() async {
        isLoading = true
        defer { isLoading = false; hasLoaded = true }
        do {
            courses = try await store.courses().map {
                CourseModel(payload: $0.payload, sortIndex: $0.sortIndex)
            }
            modules = try await store.modules().map {
                ModuleModel(payload: $0.payload, sortIndex: $0.sortIndex)
            }
            cheatSheets = try await store.cheatSheets().map {
                CheatSheetModel(payload: $0.payload, sortIndex: $0.sortIndex)
            }
            let residual = try await store.libraryState()
            courseProgress = residual["courseProgress"]?.objectValue ?? [:]
            moduleProgress = residual["moduleProgress"]?.objectValue ?? [:]
            highlights = (residual["readingHighlights"]?.arrayValue ?? [])
                .map(ReadingHighlightModel.init(payload:))
            if courses.isEmpty, modules.isEmpty, cheatSheets.isEmpty,
               ProcessInfo.processInfo.arguments.contains("-knowly-seed-phase4") {
                try await seedDemo()
            }
        } catch {
            errorMessage = "Your courses couldn't be read. Nothing was changed."
        }
    }

    // MARK: Residual (progress + highlights)

    private func persistResidual() async {
        do {
            var residual = try await store.libraryState()
            residual.set("courseProgress", .object(courseProgress))
            residual.set("moduleProgress", .object(moduleProgress))
            residual.set("readingHighlights",
                         .array(highlights.map(\.payload)))
            try await store.saveLibraryState(residual)
        } catch {
            errorMessage = "Progress couldn't be saved. Your reading is still here."
        }
    }

    // MARK: Course CRUD

    private func persist(_ course: CourseModel) async {
        if let index = courses.firstIndex(where: { $0.id == course.id }) {
            courses[index] = course
        } else {
            courses.append(course)
        }
        do {
            try await store.saveCourse(EntityRecord(
                id: course.id, title: course.title,
                sortIndex: course.sortIndex, payload: course.payload))
        } catch {
            errorMessage = "This course couldn't be saved. Your edits are still here."
        }
    }

    @discardableResult
    func createCourse(title: String, subject: String) async -> CourseModel {
        var course = CourseModel.new(title: title, subject: subject,
                                     now: Self.nowMs)
        course.sortIndex = (courses.map(\.sortIndex).max() ?? -1) + 1
        await persist(course)
        return course
    }

    func saveCourse(_ course: CourseModel) async {
        var updated = course
        updated.set("updatedAt", .number(Self.nowMs))
        await persist(updated)
    }

    func duplicateCourse(id: String) async {
        guard var copy = course(id: id) else { return }
        copy.set("id", .string(UUID().uuidString))
        copy.set("title", .string("\(copy.title) copy"))
        copy.set("createdAt", .number(Self.nowMs))
        copy.set("updatedAt", .number(Self.nowMs))
        copy.sortIndex = (courses.map(\.sortIndex).max() ?? -1) + 1
        await persist(copy)
    }

    func deleteCourse(id: String) async {
        courses.removeAll { $0.id == id }
        courseProgress[id] = nil
        highlights.removeAll { $0.documentType == "course" && $0.documentId == id }
        do {
            try await store.deleteCourse(id: id)
            await persistResidual()
        } catch {
            errorMessage = "This course couldn't be deleted. Try again."
        }
    }

    func toggleFavoriteCourse(id: String) async {
        guard var course = course(id: id) else { return }
        course.set("favorite", .bool(!course.favorite))
        await persist(course)
    }

    // MARK: Module CRUD

    private func persist(_ module: ModuleModel) async {
        if let index = modules.firstIndex(where: { $0.id == module.id }) {
            modules[index] = module
        } else {
            modules.append(module)
        }
        do {
            try await store.saveModule(EntityRecord(
                id: module.id, title: module.title,
                sortIndex: module.sortIndex, payload: module.payload))
        } catch {
            errorMessage = "This module couldn't be saved. Your edits are still here."
        }
    }

    @discardableResult
    func createModule(title: String, subject: String) async -> ModuleModel {
        var module = ModuleModel.new(title: title, subject: subject,
                                     now: Self.nowMs)
        module.sortIndex = (modules.map(\.sortIndex).max() ?? -1) + 1
        await persist(module)
        return module
    }

    func saveModule(_ module: ModuleModel) async {
        var updated = module
        updated.set("updatedAt", .number(Self.nowMs))
        await persist(updated)
    }

    func duplicateModule(id: String) async {
        guard var copy = module(id: id) else { return }
        copy.set("id", .string(UUID().uuidString))
        copy.set("title", .string("\(copy.title) copy"))
        copy.set("createdAt", .number(Self.nowMs))
        copy.set("updatedAt", .number(Self.nowMs))
        copy.sortIndex = (modules.map(\.sortIndex).max() ?? -1) + 1
        await persist(copy)
    }

    func deleteModule(id: String) async {
        modules.removeAll { $0.id == id }
        moduleProgress[id] = nil
        highlights.removeAll { $0.documentType == "module" && $0.documentId == id }
        do {
            try await store.deleteModule(id: id)
            await persistResidual()
        } catch {
            errorMessage = "This module couldn't be deleted. Try again."
        }
    }

    func toggleFavoriteModule(id: String) async {
        guard var module = module(id: id) else { return }
        module.set("favorite", .bool(!module.favorite))
        await persist(module)
    }

    // MARK: Cheat sheet CRUD

    private func persist(_ sheet: CheatSheetModel) async {
        if let index = cheatSheets.firstIndex(where: { $0.id == sheet.id }) {
            cheatSheets[index] = sheet
        } else {
            cheatSheets.append(sheet)
        }
        do {
            try await store.saveCheatSheet(EntityRecord(
                id: sheet.id, title: sheet.title,
                sortIndex: sheet.sortIndex, payload: sheet.payload))
        } catch {
            errorMessage = "This cheat sheet couldn't be saved. Your edits are still here."
        }
    }

    @discardableResult
    func createCheatSheet(title: String, subject: String) async -> CheatSheetModel {
        var sheet = CheatSheetModel.new(title: title, subject: subject,
                                        now: Self.nowMs)
        sheet.sortIndex = (cheatSheets.map(\.sortIndex).max() ?? -1) + 1
        await persist(sheet)
        return sheet
    }

    func saveCheatSheet(_ sheet: CheatSheetModel) async {
        var updated = sheet
        updated.set("updatedAt", .number(Self.nowMs))
        await persist(updated)
    }

    func duplicateCheatSheet(id: String) async {
        guard var copy = cheatSheet(id: id) else { return }
        copy.set("id", .string(UUID().uuidString))
        copy.set("title", .string("\(copy.title) copy"))
        copy.set("createdAt", .number(Self.nowMs))
        copy.set("updatedAt", .number(Self.nowMs))
        copy.sortIndex = (cheatSheets.map(\.sortIndex).max() ?? -1) + 1
        await persist(copy)
    }

    func deleteCheatSheet(id: String) async {
        cheatSheets.removeAll { $0.id == id }
        do {
            try await store.deleteCheatSheet(id: id)
        } catch {
            errorMessage = "This cheat sheet couldn't be deleted. Try again."
        }
    }

    // MARK: Lesson / module reading progress

    private func ensureCourseProgress(_ courseID: String) -> JSONValue {
        if let existing = courseProgress[courseID] { return existing }
        return .object([
            "courseId": .string(courseID),
            "startedAt": .number(Self.nowMs),
            "lessons": .object([:]),
            "questionStats": .object([:]),
            "assessments": .object([:]),
        ])
    }

    func openLesson(courseID: String, lessonID: String) async {
        var progress = ensureCourseProgress(courseID)
        var lessons = progress["lessons"] ?? .object([:])
        var lesson = lessons[lessonID] ?? .object([
            "status": .string("not-started"), "readFraction": .number(0),
            "srs": .object([:]), "bookmarks": .array([]),
        ])
        if lesson["status"]?.stringValue != "completed" {
            lesson.set("status", .string("in-progress"))
        }
        if lesson["openedAt"] == nil {
            lesson.set("openedAt", .number(Self.nowMs))
        }
        lessons.set(lessonID, lesson)
        progress.set("lessons", lessons)
        progress.set("lastStudiedAt", .number(Self.nowMs))
        courseProgress[courseID] = progress
        await persistResidual()
    }

    /// Read fraction only ever grows (web: a flick-scroll does not
    /// count, auto-complete at READ_COMPLETE_THRESHOLD fires once).
    func recordReadFraction(courseID: String, lessonID: String,
                            fraction: Double) async {
        let bucketed = CourseProgressLogic.bucketReadFraction(fraction)
        var progress = ensureCourseProgress(courseID)
        var lessons = progress["lessons"] ?? .object([:])
        var lesson = lessons[lessonID] ?? .object([
            "status": .string("in-progress"), "readFraction": .number(0),
            "srs": .object([:]), "bookmarks": .array([]),
            "openedAt": .number(Self.nowMs),
        ])
        let current = lesson["readFraction"]?.numberValue ?? 0
        guard bucketed > current else { return }
        lesson.set("readFraction", .number(bucketed))
        if bucketed >= CourseProgressLogic.readCompleteThreshold,
           lesson["status"]?.stringValue != "completed" {
            lesson.set("status", .string("completed"))
            lesson.set("completedAt", .number(Self.nowMs))
        } else if lesson["status"]?.stringValue != "completed" {
            lesson.set("status", .string("in-progress"))
        }
        lessons.set(lessonID, lesson)
        progress.set("lessons", lessons)
        progress.set("lastStudiedAt", .number(Self.nowMs))
        courseProgress[courseID] = progress
        await persistResidual()
    }

    func setLessonCompleted(courseID: String, lessonID: String,
                            completed: Bool) async {
        var progress = ensureCourseProgress(courseID)
        var lessons = progress["lessons"] ?? .object([:])
        var lesson = lessons[lessonID] ?? .object([
            "srs": .object([:]), "bookmarks": .array([]),
            "openedAt": .number(Self.nowMs),
        ])
        lesson.set("status", .string(completed ? "completed" : "in-progress"))
        lesson.set("completedAt", completed ? .number(Self.nowMs) : nil)
        if completed { lesson.set("readFraction", .number(1)) }
        lessons.set(lessonID, lesson)
        progress.set("lessons", lessons)
        progress.set("lastStudiedAt", .number(Self.nowMs))
        courseProgress[courseID] = progress
        await persistResidual()
    }

    func setLessonNotes(courseID: String, lessonID: String,
                        notes: String) async {
        var progress = ensureCourseProgress(courseID)
        var lessons = progress["lessons"] ?? .object([:])
        var lesson = lessons[lessonID] ?? .object([
            "status": .string("in-progress"), "srs": .object([:]),
            "bookmarks": .array([]),
        ])
        lesson.set("notes", notes.isEmpty ? nil : .string(notes))
        lessons.set(lessonID, lesson)
        progress.set("lessons", lessons)
        courseProgress[courseID] = progress
        await persistResidual()
    }

    func toggleLessonBookmark(courseID: String, lessonID: String,
                              blockID: String) async {
        var progress = ensureCourseProgress(courseID)
        var lessons = progress["lessons"] ?? .object([:])
        var lesson = lessons[lessonID] ?? .object([
            "status": .string("in-progress"), "srs": .object([:]),
        ])
        var bookmarks = lesson["bookmarks"]?.stringArray ?? []
        if bookmarks.contains(blockID) {
            bookmarks.removeAll { $0 == blockID }
        } else {
            bookmarks.append(blockID)
        }
        lesson.set("bookmarks", .strings(bookmarks))
        lessons.set(lessonID, lesson)
        progress.set("lessons", lessons)
        courseProgress[courseID] = progress
        await persistResidual()
    }

    /// Checkpoint answer: question stats + lesson SRS grade
    /// (correct → good, wrong → again; web recordCourseQuestion).
    func recordCheckpoint(courseID: String, lessonID: String,
                          question: QuestionModel, correct: Bool,
                          config: SrsConfig = .defaults) async {
        var progress = ensureCourseProgress(courseID)
        var stats = progress["questionStats"] ?? .object([:])
        var entry = stats[question.id] ?? .object([
            "attempts": .number(0), "correct": .number(0),
            "lastSeen": .number(0),
        ])
        entry.set("attempts",
                  .number((entry["attempts"]?.numberValue ?? 0) + 1))
        entry.set("correct",
                  .number((entry["correct"]?.numberValue ?? 0)
                          + (correct ? 1 : 0)))
        entry.set("lastSeen", .number(Self.nowMs))
        stats.set(question.id, entry)
        progress.set("questionStats", stats)

        var lessons = progress["lessons"] ?? .object([:])
        var lesson = lessons[lessonID] ?? .object([
            "status": .string("in-progress"), "bookmarks": .array([]),
        ])
        var srs = lesson["srs"] ?? .object([:])
        let existing = srs[question.id]?.decoding(SrsCard.self)
        let grade: SRSGrade = correct ? .good : .again
        let scheduled = SrsEngine.schedule(card: existing, grade: grade,
                                           now: Self.nowMs, config: config)
        srs.set(question.id, .encoding(scheduled))
        lesson.set("srs", srs)
        lessons.set(lessonID, lesson)
        progress.set("lessons", lessons)
        progress.set("lastStudiedAt", .number(Self.nowMs))
        courseProgress[courseID] = progress
        await persistResidual()
    }

    /// Assessment submit: append result (cap 20 per assessment, web
    /// CourseProgress.assessments) and feed per-question stats.
    @discardableResult
    func recordAssessment(courseID: String, assessment: CourseAssessmentModel,
                          answers: [(question: QuestionModel, correct: Bool)],
                          durationMs: Double) async -> JSONValue {
        let score = answers.filter(\.correct).count
        let total = answers.count
        let percentage = total == 0 ? 0
            : (Double(score) / Double(total) * 100).rounded()
        let result: JSONValue = .object([
            "id": .string(UUID().uuidString),
            "assessmentId": .string(assessment.id),
            "createdAt": .number(Self.nowMs),
            "score": .number(Double(score)),
            "total": .number(Double(total)),
            "percentage": .number(percentage),
            "passed": .bool(percentage >= assessment.passingScore),
            "durationMs": .number(durationMs),
        ])
        var progress = ensureCourseProgress(courseID)
        var assessments = progress["assessments"] ?? .object([:])
        var attempts = assessments[assessment.id]?.arrayValue ?? []
        attempts.append(result)
        if attempts.count > 20 { attempts = Array(attempts.suffix(20)) }
        assessments.set(assessment.id, .array(attempts))
        progress.set("assessments", assessments)
        var stats = progress["questionStats"] ?? .object([:])
        for answer in answers {
            var entry = stats[answer.question.id] ?? .object([
                "attempts": .number(0), "correct": .number(0),
                "lastSeen": .number(0),
            ])
            entry.set("attempts",
                      .number((entry["attempts"]?.numberValue ?? 0) + 1))
            entry.set("correct",
                      .number((entry["correct"]?.numberValue ?? 0)
                              + (answer.correct ? 1 : 0)))
            entry.set("lastSeen", .number(Self.nowMs))
            stats.set(answer.question.id, entry)
        }
        progress.set("questionStats", stats)
        progress.set("lastStudiedAt", .number(Self.nowMs))
        courseProgress[courseID] = progress
        await persistResidual()
        return result
    }

    // MARK: Standalone module progress

    private func ensureModuleProgress(_ moduleID: String) -> JSONValue {
        if let existing = moduleProgress[moduleID] { return existing }
        return .object([
            "moduleId": .string(moduleID),
            "status": .string("in-progress"),
            "openedAt": .number(Self.nowMs),
            "readFraction": .number(0),
            "questionStats": .object([:]),
            "bookmarks": .array([]),
        ])
    }

    func openModule(_ moduleID: String) async {
        var progress = ensureModuleProgress(moduleID)
        if progress["status"]?.stringValue != "completed" {
            progress.set("status", .string("in-progress"))
        }
        moduleProgress[moduleID] = progress
        await persistResidual()
    }

    func recordModuleReadFraction(moduleID: String, fraction: Double) async {
        let bucketed = CourseProgressLogic.bucketReadFraction(fraction)
        var progress = ensureModuleProgress(moduleID)
        guard bucketed > (progress["readFraction"]?.numberValue ?? 0) else {
            return
        }
        progress.set("readFraction", .number(bucketed))
        if bucketed >= CourseProgressLogic.readCompleteThreshold,
           progress["status"]?.stringValue != "completed" {
            progress.set("status", .string("completed"))
            progress.set("completedAt", .number(Self.nowMs))
        }
        moduleProgress[moduleID] = progress
        await persistResidual()
    }

    func setModuleCompleted(moduleID: String, completed: Bool) async {
        var progress = ensureModuleProgress(moduleID)
        progress.set("status", .string(completed ? "completed" : "in-progress"))
        progress.set("completedAt", completed ? .number(Self.nowMs) : nil)
        if completed { progress.set("readFraction", .number(1)) }
        moduleProgress[moduleID] = progress
        await persistResidual()
    }

    func recordModuleQuestion(moduleID: String, question: QuestionModel,
                              correct: Bool) async {
        var progress = ensureModuleProgress(moduleID)
        var stats = progress["questionStats"] ?? .object([:])
        var entry = stats[question.id] ?? .object([
            "attempts": .number(0), "correct": .number(0),
            "lastAnsweredAt": .number(0),
        ])
        entry.set("attempts",
                  .number((entry["attempts"]?.numberValue ?? 0) + 1))
        entry.set("correct",
                  .number((entry["correct"]?.numberValue ?? 0)
                          + (correct ? 1 : 0)))
        entry.set("lastAnsweredAt", .number(Self.nowMs))
        stats.set(question.id, entry)
        progress.set("questionStats", stats)
        moduleProgress[moduleID] = progress
        await persistResidual()
    }

    func setModuleNotes(moduleID: String, notes: String) async {
        var progress = ensureModuleProgress(moduleID)
        progress.set("notes", notes.isEmpty ? nil : .string(notes))
        moduleProgress[moduleID] = progress
        await persistResidual()
    }

    // MARK: Highlights

    func highlights(documentType: String, documentID: String,
                    locationID: String? = nil) -> [ReadingHighlightModel] {
        highlights.filter {
            $0.documentType == documentType && $0.documentId == documentID
                && (locationID == nil || $0.locationId == locationID)
        }
    }

    /// Add a highlight anchored in a block's plain text. Course location
    /// ids are "lessonId/blockId", module location ids are the block id
    /// (Phase 0 composite-encoding note; documented in docs/phase4).
    @discardableResult
    func addHighlight(documentType: String, documentID: String,
                      locationID: String, blockPlainText: String,
                      selected: String) async -> Bool {
        let normalized = ReadingHighlights.normalize(blockPlainText)
        let quote = ReadingHighlights.normalize(selected)
        guard !quote.isEmpty,
              let range = normalized.range(of: quote) else { return false }
        let before = String(normalized[..<range.lowerBound])
        let after = String(normalized[range.upperBound...])
        guard let anchor = ReadingHighlights.anchor(
            before: before, selected: selected, after: after) else {
            return false
        }
        let highlight = ReadingHighlightModel(payload: .object([
            "id": .string(UUID().uuidString),
            "documentType": .string(documentType),
            "documentId": .string(documentID),
            "locationId": .string(locationID),
            "quote": .string(anchor.quote),
            "prefix": .string(anchor.prefix),
            "suffix": .string(anchor.suffix),
            "startOffset": .number(Double(anchor.startOffset)),
            "createdAt": .number(Self.nowMs),
        ]))
        highlights.append(highlight)
        await persistResidual()
        return true
    }

    func removeHighlight(id: String) async {
        highlights.removeAll { $0.id == id }
        await persistResidual()
    }

    // MARK: Import builders (Phase 2 validators + web build semantics)

    struct ImportOutcome {
        var errors: [String] = []
        var warnings: [String] = []
        var ok: Bool { errors.isEmpty }
    }

    /// Canonicalize imported questions the way web buildQuestions does
    /// (validateDeckJson): ids generated, canonical answers for
    /// interactive types, defaults filled. Returns nil on errors.
    nonisolated static func buildQuestions(_ raw: [JSONValue],
                                           label: String,
                                           outcome: inout ImportOutcome)
        -> [JSONValue]? {
        if raw.isEmpty { return [] }
        let validation = SchemaValidation.validateQuestions(
            raw, dropInternalDuplicates: false)
        outcome.errors += validation.errors.map { "\(label): \($0)" }
        outcome.warnings += validation.warnings.map { "\(label): \($0)" }
        guard validation.ok else { return nil }
        return raw.map { question in
            var built = question
            if (built["id"]?.stringValue ?? "").isEmpty {
                built.set("id", .string(UUID().uuidString))
            }
            if built["difficulty"] == nil {
                built.set("difficulty", .string("medium"))
            }
            let model = QuestionModel(payload: built)
            // Canonical serialized answer for interactive types.
            if let type = model.type, Grading.isInteractive(type) {
                built.set("answer", .string(Grading.canonicalAnswer(model)))
            }
            if model.type == .trueFalse {
                built.set("answer", .string(
                    model.answer.lowercased() == "true" ? "True" : "False"))
            }
            return built
        }
    }

    nonisolated static func buildAssessment(_ raw: JSONValue?, label: String,
                                            outcome: inout ImportOutcome)
        -> JSONValue? {
        guard let raw else { return nil }
        let questions = buildQuestions(
            raw["questions"]?.arrayValue ?? [], label: label,
            outcome: &outcome) ?? []
        var built: [String: JSONValue] = [
            "id": .string(raw["id"]?.stringValue ?? UUID().uuidString),
            "title": .string(raw["title"]?.stringValue ?? "Assessment"),
            "passingScore": .number(raw["passingScore"]?.numberValue ?? 80),
            "questions": .array(questions),
        ]
        if let limit = raw["timeLimitMinutes"] {
            built["timeLimitMinutes"] = limit
        }
        return .object(built)
    }

    /// Validate + build a course from pasted/file JSON (web
    /// validateCourseJson). Pure: does not persist.
    nonisolated static func buildCourse(fromJSON raw: String, now: Double)
        -> (course: CourseModel?, outcome: ImportOutcome) {
        var outcome = ImportOutcome()
        let validation = SchemaValidation.validateCourseJSON(raw)
        outcome.errors += validation.errors
        outcome.warnings += validation.warnings
        guard validation.ok,
              let parsed = try? JSONValue.parse(Data(raw.utf8)) else {
            return (nil, outcome)
        }
        let data = parsed["course"] ?? parsed
        // Block-level validation the Phase 2 validator does not cover.
        for (mi, module) in (data["modules"]?.arrayValue ?? []).enumerated() {
            for (li, lesson) in (module["lessons"]?.arrayValue ?? []).enumerated() {
                for (bi, block) in (lesson["blocks"]?.arrayValue ?? []).enumerated() {
                    outcome.errors += ContentBlocks.validationErrors(for: block)
                        .map { "modules[\(mi)].lessons[\(li)].blocks[\(bi)].\($0)" }
                }
            }
        }
        guard outcome.ok else { return (nil, outcome) }

        let modules: [JSONValue] = (data["modules"]?.arrayValue ?? [])
            .enumerated().map { mi, module in
                let lessons: [JSONValue] = (module["lessons"]?.arrayValue ?? [])
                    .enumerated().map { li, lesson in
                        if (lesson["blocks"]?.arrayValue ?? []).isEmpty {
                            outcome.warnings.append(
                                "modules[\(mi)].lessons[\(li)]: this lesson has no writing yet.")
                        }
                        var built: [String: JSONValue] = [
                            "id": .string(lesson["id"]?.stringValue
                                          ?? UUID().uuidString),
                            "title": .string(lesson["title"]?.stringValue ?? ""),
                            "objectives": lesson["objectives"] ?? .array([]),
                            "blocks": .array(ContentBlocks.buildBlocks(
                                lesson["blocks"]?.arrayValue ?? [])),
                            "questions": .array(buildQuestions(
                                lesson["questions"]?.arrayValue ?? [],
                                label: "modules[\(mi)].lessons[\(li)].questions",
                                outcome: &outcome) ?? []),
                            "linkedDeckIds": lesson["linkedDeckIds"] ?? .array([]),
                        ]
                        if let summary = lesson["summary"] {
                            built["summary"] = summary
                        }
                        if let minutes = lesson["estimatedMinutes"] {
                            built["estimatedMinutes"] = minutes
                        }
                        return .object(built)
                    }
                var built: [String: JSONValue] = [
                    "id": .string(module["id"]?.stringValue ?? UUID().uuidString),
                    "title": .string(module["title"]?.stringValue ?? ""),
                    "objectives": module["objectives"] ?? .array([]),
                    "lessons": .array(lessons),
                    "linkedDeckIds": module["linkedDeckIds"] ?? .array([]),
                ]
                if let summary = module["summary"] { built["summary"] = summary }
                if let quiz = buildAssessment(
                    module["quiz"], label: "modules[\(mi)].quiz",
                    outcome: &outcome) {
                    built["quiz"] = quiz
                }
                return .object(built)
            }
        guard outcome.ok else { return (nil, outcome) }

        var course: [String: JSONValue] = [
            "id": .string(UUID().uuidString),
            "title": .string(data["title"]?.stringValue ?? ""),
            "subject": .string(data["subject"]?.stringValue ?? "General"),
            "color": .string(Self.safeColor(data["color"]?.stringValue)
                             ?? "#5b8def"),
            "emoji": .string(data["emoji"]?.stringValue ?? "📘"),
            "tags": data["tags"] ?? .array([]),
            "objectives": data["objectives"] ?? .array([]),
            "sources": .array((data["sources"]?.arrayValue ?? []).map { source in
                .object([
                    "id": .string(source["id"]?.stringValue ?? UUID().uuidString),
                    "title": .string(source["title"]?.stringValue ?? "Reference"),
                    "content": .string(source["content"]?.stringValue ?? ""),
                ])
            }),
            "modules": .array(modules),
            "linkedDeckIds": data["linkedDeckIds"] ?? .array([]),
            "favorite": .bool(false),
            "createdAt": .number(now),
            "updatedAt": .number(now),
        ]
        for key in ["description", "level", "isSTEM", "needsEquations",
                    "needsGraphs", "estimatedMinutes"] {
            if let value = data[key] { course[key] = value }
        }
        if let exam = buildAssessment(data["finalExam"], label: "finalExam",
                                      outcome: &outcome) {
            course["finalExam"] = exam
        }
        guard outcome.ok else { return (nil, outcome) }
        if (course["objectives"]?.arrayValue ?? []).isEmpty {
            outcome.warnings.append("The course overview has no goals listed.")
        }
        let model = CourseModel(payload: .object(course))
        if model.allLessons.contains(where: {
            $0.lesson.blocks.contains { $0.type == .activity }
        }) {
            outcome.warnings.append("Activity squares link to decks on the "
                + "device that made this course — relink them in Edit mode.")
        }
        if !model.allLessons.contains(where: { !$0.lesson.blocks.isEmpty }) {
            outcome.warnings.append("This course is just the outline — write "
                + "the lessons yourself or generate them with Course Forge.")
        }
        outcome.warnings = Array(outcome.warnings.prefix(20))
        return (model, outcome)
    }

    /// Validate + build a standalone module (web validateModuleJson).
    nonisolated static func buildModule(fromJSON raw: String, now: Double)
        -> (module: ModuleModel?, outcome: ImportOutcome) {
        var outcome = ImportOutcome()
        let validation = SchemaValidation.validateModuleJSON(raw)
        outcome.errors += validation.errors
        outcome.warnings += validation.warnings
        guard validation.ok,
              let parsed = try? JSONValue.parse(Data(raw.utf8)) else {
            return (nil, outcome)
        }
        let data = parsed["module"] ?? parsed
        for (bi, block) in (data["blocks"]?.arrayValue ?? []).enumerated() {
            outcome.errors += ContentBlocks.validationErrors(for: block)
                .map { "blocks[\(bi)].\($0)" }
        }
        guard outcome.ok else { return (nil, outcome) }
        if data["difficulty"] == nil {
            outcome.warnings.append("No difficulty given — defaulting to Core.")
        }
        let blocks = ContentBlocks.buildBlocks(data["blocks"]?.arrayValue ?? [])
        if blocks.isEmpty,
           !outcome.warnings.contains(where: { $0.contains("no writing") }) {
            outcome.warnings.append("This module has no writing yet — add "
                + "blocks in Edit mode after importing.")
        }
        let questions = buildQuestions(data["questions"]?.arrayValue ?? [],
                                       label: "questions", outcome: &outcome)
        guard outcome.ok, let questions else { return (nil, outcome) }
        var module: [String: JSONValue] = [
            "id": .string(UUID().uuidString),
            "title": .string(data["title"]?.stringValue ?? ""),
            "subject": .string(data["subject"]?.stringValue ?? "General"),
            "color": .string(Self.safeColor(data["color"]?.stringValue)
                             ?? "#5b8def"),
            "emoji": .string(data["emoji"]?.stringValue ?? "📘"),
            "tags": data["tags"] ?? .array([]),
            "isSTEM": .bool(data["isSTEM"]?.boolValue ?? false),
            "needsEquations": .bool(data["needsEquations"]?.boolValue ?? false),
            "needsGraphs": .bool(data["needsGraphs"]?.boolValue ?? false),
            "objectives": data["objectives"] ?? .array([]),
            "blocks": .array(blocks),
            "questions": .array(questions),
            "linkedDeckIds": data["linkedDeckIds"] ?? .array([]),
            "estimatedMinutes": .number(
                data["estimatedMinutes"]?.numberValue ?? 15),
            "difficulty": .number(data["difficulty"]?.numberValue ?? 2),
            "favorite": .bool(false),
            "createdAt": .number(now),
            "updatedAt": .number(now),
        ]
        if let description = data["description"]?.stringValue,
           !description.isEmpty {
            module["notes"] = .string(description)
        }
        let model = ModuleModel(payload: .object(module))
        if model.objectives.isEmpty {
            outcome.warnings.append("The module has no goals listed.")
        }
        if model.blocks.contains(where: { $0.type == .activity }) {
            outcome.warnings.append("Activity squares link to decks on the "
                + "device that made this module — relink them in Edit mode.")
        }
        outcome.warnings = Array(outcome.warnings.prefix(20))
        return (model, outcome)
    }

    /// Web isSafeColor: hex colors only for imported payloads.
    nonisolated static func safeColor(_ value: String?) -> String? {
        guard let value,
              value.range(of: "^#[0-9a-fA-F]{3,8}$",
                          options: .regularExpression) != nil else {
            return nil
        }
        return value
    }

    func importCourse(json: String) async -> ImportOutcome {
        let (course, outcome) = Self.buildCourse(fromJSON: json,
                                                 now: Self.nowMs)
        guard var course, outcome.ok else { return outcome }
        course.sortIndex = (courses.map(\.sortIndex).max() ?? -1) + 1
        await persist(course)
        return outcome
    }

    func importModule(json: String) async -> ImportOutcome {
        let (module, outcome) = Self.buildModule(fromJSON: json,
                                                 now: Self.nowMs)
        guard var module, outcome.ok else { return outcome }
        module.sortIndex = (modules.map(\.sortIndex).max() ?? -1) + 1
        await persist(module)
        return outcome
    }

    // MARK: Demo seed (UI-test launch argument only; labelled demo data)

    private func seedDemo() async throws {
        let now = Self.nowMs
        func block(_ type: String, _ extra: [String: JSONValue]) -> JSONValue {
            var object = extra
            object["id"] = .string("seed-block-\(type)")
            object["type"] = .string(type)
            return .object(object)
        }
        let blocks: [JSONValue] = [
            block("markdown", ["markdown": .string(
                "# Cells\nEnergy flows through **mitochondria**.\n"
                + "Single line breaks stay breaks.\n\n"
                + "Inline math $x^2 + y^2 = z^2$ and a [safe link]"
                + "(https://example.com). A [blocked link](javascript:alert(1)) "
                + "degrades to text, and ![external](https://evil.example/x.png) "
                + "is blocked to alt text.")]),
            block("callout", ["tone": .string("tip"),
                              "title": .string("Memory hook"),
                              "markdown": .string("Mighty mitochondria make ATP.")]),
            block("timeline", ["content": ContentBlocks.defaultContent(for: .timeline)]),
            block("worked-problem", ["content": ContentBlocks.defaultContent(for: .workedProblem)]),
            block("comparison-table", ["content": ContentBlocks.defaultContent(for: .comparisonTable)]),
            block("flowchart", ["content": ContentBlocks.defaultContent(for: .flowchart)]),
            block("chart", ["content": ContentBlocks.defaultContent(for: .chart)]),
            block("reading-passage", ["content": .object([
                "passage": .string("The cell is small.\nIt holds many parts.\n"
                                   + "Each part has a job."),
                "questions": .array([.object([
                    "question": .string("What does each part have?"),
                    "options": .strings(["A job", "A colour"]),
                    "answer": .string("A job"),
                    "lineStart": .number(3), "lineEnd": .number(3),
                ])]),
            ])]),
            block("vocabulary", ["content": ContentBlocks.defaultContent(for: .vocabulary)]),
            block("formula", ["content": ContentBlocks.defaultContent(for: .formula)]),
            block("mind-map", ["content": ContentBlocks.defaultContent(for: .mindMap)]),
            block("scenario", ["content": ContentBlocks.defaultContent(for: .scenario)]),
            block("checkpoint", ["questionId": .string("seed-course-q1")]),
            block("divider", [:]),
            block("example", ["title": .string("Example"),
                              "markdown": .string("A leaf cell in sunlight.")]),
            block("image", ["url": .string("https://evil.example/cell.png"),
                            "alt": .string("Diagram of a cell (external, blocked)"),
                            "caption": .string("External images are blocked.")]),
            block("activity", ["markdown": .string(""),
                               "title": .string("Practice deck")]),
        ]
        let question: JSONValue = .object([
            "id": .string("seed-course-q1"), "type": .string("multiple-choice"),
            "question": .string("Which organelle makes most ATP?"),
            "answer": .string("Mitochondrion"),
            "options": .strings(["Mitochondrion", "Nucleus", "Ribosome"]),
            "difficulty": .string("easy"), "concept": .string("Cells"),
            "explanation": .string("Mitochondria produce most ATP."),
        ])
        var course = CourseModel(payload: .object([
            "id": .string("seed-course"), "title": .string("Biology foundations (demo seed)"),
            "subject": .string("Biology"), "color": .string("#35c2a1"),
            "emoji": .string("🧬"), "tags": .strings(["Biology"]),
            "description": .string("Demo seed for screenshots: every block type."),
            "objectives": .strings(["Name the parts of a cell"]),
            "sources": .array([]),
            "modules": .array([.object([
                "id": .string("seed-course-module"), "title": .string("Module 1 · Cells"),
                "objectives": .array([]), "linkedDeckIds": .array([]),
                "lessons": .array([
                    .object([
                        "id": .string("seed-lesson-1"),
                        "title": .string("Inside the cell"),
                        "summary": .string("Every content block, live."),
                        "objectives": .strings(["Identify organelles"]),
                        "estimatedMinutes": .number(25),
                        "blocks": .array(blocks),
                        "questions": .array([question]),
                        "linkedDeckIds": .array([]),
                    ]),
                    .object([
                        "id": .string("seed-lesson-2"),
                        "title": .string("Energy and ATP"),
                        "objectives": .array([]),
                        "blocks": .array([block("markdown", [
                            "markdown": .string("ATP is the cell's energy currency: "
                                                + "$$E = mc^2$$")])]),
                        "questions": .array([]),
                        "linkedDeckIds": .array([]),
                    ]),
                ]),
                "quiz": .object([
                    "id": .string("seed-module-quiz"), "title": .string("Module quiz"),
                    "passingScore": .number(80),
                    "questions": .array([question]),
                ]),
            ])]),
            "finalExam": .object([
                "id": .string("seed-final"), "title": .string("Final exam"),
                "passingScore": .number(80), "timeLimitMinutes": .number(30),
                "questions": .array([question]),
            ]),
            "linkedDeckIds": .array([]), "favorite": .bool(true),
            "createdAt": .number(now - 86_400_000), "updatedAt": .number(now),
        ]))
        course.sortIndex = 0
        await persist(course)

        var module = ModuleModel(payload: .object([
            "id": .string("seed-module"), "title": .string("Cell structure (demo seed)"),
            "subject": .string("Biology"), "color": .string("#8A4ADA"),
            "emoji": .string("🔬"), "tags": .strings(["Biology"]),
            "isSTEM": .bool(true), "needsEquations": .bool(false),
            "needsGraphs": .bool(false),
            "objectives": .strings(["Label a cell diagram"]),
            "blocks": .array(blocks), "questions": .array([question]),
            "linkedDeckIds": .array([]), "estimatedMinutes": .number(15),
            "difficulty": .number(2), "favorite": .bool(false),
            "createdAt": .number(now - 86_400_000), "updatedAt": .number(now),
        ]))
        module.sortIndex = 0
        await persist(module)

        var sheet = CheatSheetModel.new(
            title: "Trig identities (demo seed)", subject: "Mathematics",
            now: now)
        sheet.set("id", .string("seed-cheat"))
        sheet.setSections([
            .init(id: "seed-css-1", title: "Pythagorean", points: [
                ("seed-csp-1", "**sin²θ + cos²θ = 1**"),
                ("seed-csp-2", "1 + tan²θ = sec²θ"),
            ]),
            .init(id: "seed-css-2", title: "Double angle", points: [
                ("seed-csp-3", "sin 2θ = 2 sinθ cosθ"),
                ("seed-csp-4", "cos 2θ = cos²θ − sin²θ"),
            ]),
            .init(id: "seed-css-3", title: "Watch out", points: [
                ("seed-csp-5", "Radians in calculus, always."),
            ]),
        ])
        sheet.sortIndex = 0
        await persist(sheet)
    }
}
