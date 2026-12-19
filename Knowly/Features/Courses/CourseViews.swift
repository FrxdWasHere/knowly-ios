import Combine
import SwiftUI

/// Phase 4 course screens (UI draft 2.9): real persistence, Bound
/// Edition + homepage accents, Knowly fonts. Course contents via
/// native toolbar button + sheet (Option C), never a second bar.

struct CourseListView: View {
    var body: some View {
        LearningScreen("Courses") {
            CourseListContent()
        }
    }
}

/// Embeddable course list (Library Courses segment + More > Courses).
struct CourseListContent: View {
    @EnvironmentObject private var store: CourseStore
    @State private var search = ""
    @State private var showingNew = false
    @State private var showingImport = false

    private var filtered: [CourseModel] {
        store.courses.filter { !$0.archived }.filter {
            search.isEmpty
                || $0.title.localizedCaseInsensitiveContains(search)
                || $0.subject.localizedCaseInsensitiveContains(search)
                || $0.tags.contains {
                    $0.localizedCaseInsensitiveContains(search)
                }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let error = store.errorMessage {
                ErrorBanner(message: error, actionTitle: "Retry")
            }
            TextField("Search courses", text: $search)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: DesignTokens.minimumTouchTarget)
                .accessibilityLabel("Search courses")
            HStack(spacing: 12) {
                PrimaryButton(title: "New course") { showingNew = true }
                SecondaryButton(title: "Import JSON") { showingImport = true }
            }
            if store.isLoading && store.courses.isEmpty {
                SkeletonBlock(); SkeletonBlock(height: 14)
            } else if filtered.isEmpty {
                EmptyStateView(
                    title: store.courses.isEmpty ? "No courses yet" : "No matches",
                    message: store.courses.isEmpty
                        ? "Create one, or import course JSON from Prompt Forge."
                        : "No matches for \"\(search)\".")
            } else {
                ForEach(filtered) { course in
                    courseRow(course)
                }
                MonoCount(text: "Showing \(filtered.count) of "
                          + "\(store.courses.count) courses", size: .caption)
            }
        }
        .task { await store.loadIfNeeded() }
        .sheet(isPresented: $showingNew) {
            CourseEditorSheet(courseID: nil)
        }
        .sheet(isPresented: $showingImport) {
            CourseImportSheet(kind: .course)
        }
    }

    private func courseRow(_ course: CourseModel) -> some View {
        let stats = CourseProgressLogic.stats(
            course: course, progress: store.progress(courseID: course.id),
            now: CourseStore.nowMs)
        return NavigationLink {
            CourseDetailView(courseID: course.id)
        } label: {
            StickerCard(
                title: "\(course.emoji ?? "📘") \(course.title)",
                detail: "\(stats.completedLessons)/\(stats.lessons) LESSONS · "
                    + "\(stats.percent)% · \(course.questionCount) QUESTIONS"
                    + (course.favorite ? " · FAVORITE" : ""),
                grape: course.favorite)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(course.title), course, "
            + "\(stats.completedLessons) of \(stats.lessons) lessons complete, "
            + "\(stats.percent) percent")
        .contextMenu {
            Button(course.favorite ? "Remove favorite" : "Favorite",
                   systemImage: course.favorite ? "star.slash" : "star") {
                Task { await store.toggleFavoriteCourse(id: course.id) }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                Task { await store.duplicateCourse(id: course.id) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await store.deleteCourse(id: course.id) }
            }
        }
    }
}

struct CourseDetailView: View {
    @EnvironmentObject private var store: CourseStore
    let courseID: String
    @State private var showingEdit = false
    @State private var showingContents = false

    var body: some View {
        Group {
            if let course = store.course(id: courseID) {
                detail(course)
            } else {
                LearningScreen("Course") {
                    EmptyStateView(title: "Course not found",
                                   message: "It may have been deleted.")
                }
            }
        }
        .task { await store.loadIfNeeded() }
        .sheet(isPresented: $showingEdit) {
            CourseEditorSheet(courseID: courseID)
        }
    }

    private func detail(_ course: CourseModel) -> some View {
        let progress = store.progress(courseID: course.id)
        let stats = CourseProgressLogic.stats(
            course: course, progress: progress, now: CourseStore.nowMs)
        let nextID = CourseProgressLogic.nextLessonID(
            course: course, progress: progress)
        return LearningScreen(course.title) {
            AccentBlock(
                title: "\(stats.percent)% complete",
                detail: "\(stats.completedLessons)/\(stats.lessons) LESSONS · "
                    + "\(stats.due) DUE · \(stats.passedAssessments)/"
                    + "\(stats.assessments) ASSESSMENTS PASSED",
                grape: stats.percent >= 100)
            ProgressRule(fraction: Double(stats.percent) / 100)
            if let description = course.courseDescription, !description.isEmpty {
                MarkdownView(markdown: description)
            }
            if !course.objectives.isEmpty {
                SectionHead(title: "Goals")
                ForEach(course.objectives, id: \.self) { objective in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "target")
                            .foregroundStyle(K.coralInk.color)
                            .accessibilityHidden(true)
                        Text(objective).foregroundStyle(K.ink.color)
                    }
                }
            }
            if let nextID, let entry = course.lesson(id: nextID) {
                NavigationLink {
                    LessonReaderView(courseID: course.id, lessonID: nextID)
                } label: {
                    DraftRow(title: "Continue: \(entry.lesson.title)",
                             detail: entry.module.title.uppercased(),
                             systemImage: "play.circle")
                }
                .buttonStyle(.plain)
            }
            ForEach(course.modules) { module in
                SectionHead(title: module.title)
                if let summary = module.summary, !summary.isEmpty {
                    Text(summary).foregroundStyle(K.mutedInk.color)
                }
                ForEach(module.lessons) { lesson in
                    lessonRow(course: course, lesson: lesson,
                              progress: progress)
                }
                if let quiz = module.quiz {
                    assessmentRow(course: course, assessment: quiz,
                                  progress: progress)
                }
            }
            if let finalExam = course.finalExam {
                SectionHead(title: "Final exam")
                assessmentRow(course: course, assessment: finalExam,
                              progress: progress)
            }
            if !course.sources.isEmpty {
                SectionHead(title: "Sources")
                ForEach(Array(course.sources.enumerated()), id: \.offset) { _, source in
                    DisclosureGroup(source.title) {
                        MarkdownView(markdown: source.content)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(K.ink.color)
                }
            }
            HStack(spacing: 12) {
                SecondaryButton(title: "Edit course") { showingEdit = true }
                SecondaryButton(title: course.favorite
                                ? "Unfavorite" : "Favorite") {
                    Task { await store.toggleFavoriteCourse(id: course.id) }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingContents = true
                } label: {
                    Label("Contents", systemImage: "list.bullet")
                }
                .accessibilityLabel("Course contents")
            }
        }
        .sheet(isPresented: $showingContents) {
            CourseContentsSheet(course: course, progress: progress)
        }
    }

    private func lessonRow(course: CourseModel, lesson: CourseLessonModel,
                           progress: JSONValue?) -> some View {
        let status = progress?["lessons"]?[lesson.id]?["status"]?
            .stringValue ?? "not-started"
        let fraction = progress?["lessons"]?[lesson.id]?["readFraction"]?
            .numberValue ?? 0
        return NavigationLink {
            LessonReaderView(courseID: course.id, lessonID: lesson.id)
        } label: {
            DraftRow(
                title: lesson.title,
                detail: status == "completed" ? "COMPLETED"
                    : status == "in-progress"
                        ? "IN PROGRESS · \(Int(fraction * 100))% READ"
                        : "NOT STARTED",
                systemImage: status == "completed"
                    ? "checkmark.circle.fill" : "circle")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(lesson.title), \(status)")
    }

    private func assessmentRow(course: CourseModel,
                               assessment: CourseAssessmentModel,
                               progress: JSONValue?) -> some View {
        let attempts = progress?["assessments"]?[assessment.id]?
            .arrayValue ?? []
        let best = attempts.compactMap { $0["percentage"]?.numberValue }.max()
        let passed = attempts.contains { $0["passed"]?.boolValue == true }
        return NavigationLink {
            AssessmentView(courseID: course.id, assessment: assessment)
        } label: {
            DraftRow(
                title: assessment.title,
                detail: "\(assessment.questions.count) QUESTIONS · PASS "
                    + "\(Int(assessment.passingScore))%"
                    + (best.map { " · BEST \(Int($0))%" } ?? "")
                    + (passed ? " · PASSED" : ""),
                systemImage: passed ? "checkmark.seal.fill" : "checkmark.seal")
        }
        .buttonStyle(.plain)
    }
}

/// Course contents: native sheet (Option C), grouped by module.
struct CourseContentsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let course: CourseModel
    var progress: JSONValue?

    var body: some View {
        NavigationStack {
            List {
                ForEach(course.modules) { module in
                    Section(module.title) {
                        ForEach(module.lessons) { lesson in
                            NavigationLink {
                                LessonReaderView(courseID: course.id,
                                                 lessonID: lesson.id)
                            } label: {
                                HStack {
                                    Text(lesson.title)
                                    Spacer()
                                    if (progress?["lessons"]?[lesson.id]?["status"]?
                                        .stringValue) == "completed" {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(K.grape.color)
                                            .accessibilityLabel("Completed")
                                    }
                                }
                                .frame(minHeight: DesignTokens.minimumTouchTarget)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Course contents")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct LessonReaderView: View {
    @EnvironmentObject private var store: CourseStore
    @EnvironmentObject private var learning: LearningStore
    let courseID: String
    let lessonID: String

    @State private var showingContents = false
    @State private var showingEdit = false
    @State private var highlightQuote = ""
    @State private var highlightBlockID: String?
    @State private var notes = ""
    @State private var notesLoaded = false
    @State private var openedAt = Date()

    var body: some View {
        Group {
            if let course = store.course(id: courseID),
               let entry = course.lesson(id: lessonID) {
                reader(course: course, module: entry.module,
                       lesson: entry.lesson)
            } else {
                LearningScreen("Lesson") {
                    EmptyStateView(title: "Lesson not found",
                                   message: "It may have been deleted.")
                }
            }
        }
        .task {
            await store.loadIfNeeded()
            await store.openLesson(courseID: courseID, lessonID: lessonID)
            openedAt = Date()
            if !notesLoaded {
                notes = (store.progress(courseID: courseID)?["lessons"]?[lessonID]?["notes"]?
                    .stringValue) ?? ""
                notesLoaded = true
            }
        }
    }

    private func reader(course: CourseModel, module: CourseModuleModel,
                        lesson: CourseLessonModel) -> some View {
        let progress = store.progress(courseID: course.id)
        let status = progress?["lessons"]?[lesson.id]?["status"]?
            .stringValue ?? "not-started"
        let bookmarks = progress?["lessons"]?[lesson.id]?["bookmarks"]?
            .stringArray ?? []
        let lessons = course.allLessons
        let position = lessons.firstIndex { $0.lesson.id == lesson.id } ?? 0
        return LearningScreen(lesson.title) {
            MonoCount(text: "\(module.title.uppercased()) · LESSON "
                      + "\(position + 1) OF \(lessons.count)"
                      + (lesson.estimatedMinutes.map {
                          " · \(Int($0)) MIN" } ?? ""))
            if let summary = lesson.summary, !summary.isEmpty {
                Text(summary).foregroundStyle(K.mutedInk.color)
            }
            if !lesson.objectives.isEmpty {
                ForEach(lesson.objectives, id: \.self) { objective in
                    Label(objective, systemImage: "target")
                        .foregroundStyle(K.ink.color)
                }
            }
            if lesson.blocks.isEmpty {
                EmptyStateView(title: "No writing yet",
                               message: "Add blocks in Edit mode.")
            }
            ForEach(lesson.blocks) { block in
                VStack(alignment: .leading, spacing: 6) {
                    ContentBlockView(
                        block: block,
                        questions: lesson.questions,
                        highlights: store.highlights(
                            documentType: "course", documentID: course.id,
                            locationID: "\(lesson.id)/\(block.id)"),
                        onCheckpoint: { question, correct in
                            Task {
                                await store.recordCheckpoint(
                                    courseID: course.id, lessonID: lesson.id,
                                    question: question, correct: correct,
                                    config: learning.srsConfig)
                            }
                        })
                    blockActions(course: course, lesson: lesson, block: block,
                                 bookmarked: bookmarks.contains(block.id))
                }
            }
            // Lesson questions not placed as checkpoint blocks.
            let placedIDs = Set(lesson.blocks.compactMap(\.questionId))
            let unplaced = lesson.questions.filter {
                !placedIDs.contains($0.id)
            }
            if !unplaced.isEmpty {
                SectionHead(title: "Check yourself")
                ForEach(unplaced) { question in
                    CheckpointQuestionView(question: question) { correct in
                        Task {
                            await store.recordCheckpoint(
                                courseID: course.id, lessonID: lesson.id,
                                question: question, correct: correct,
                                config: learning.srsConfig)
                        }
                    }
                }
            }
            SectionHead(title: "Your notes")
            TextEditor(text: $notes)
                .frame(minHeight: 90)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(K.hairline.color))
                .accessibilityLabel("Lesson notes")
            SecondaryButton(title: "Save notes") {
                Task {
                    await store.setLessonNotes(courseID: course.id,
                                               lessonID: lesson.id,
                                               notes: notes)
                }
            }
            HStack(spacing: 12) {
                if position > 0 {
                    NavigationLink {
                        LessonReaderView(
                            courseID: course.id,
                            lessonID: lessons[position - 1].lesson.id)
                    } label: {
                        Text("Previous")
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .stroke(K.ink.color, lineWidth: 2))
                            .foregroundStyle(K.ink.color)
                    }
                }
                PrimaryButton(title: status == "completed"
                              ? "Completed ✓" : "Mark complete") {
                    Task {
                        await store.setLessonCompleted(
                            courseID: course.id, lessonID: lesson.id,
                            completed: status != "completed")
                    }
                }
                if position + 1 < lessons.count {
                    NavigationLink {
                        LessonReaderView(
                            courseID: course.id,
                            lessonID: lessons[position + 1].lesson.id)
                    } label: {
                        Text("Next")
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .stroke(K.ink.color, lineWidth: 2))
                            .foregroundStyle(K.ink.color)
                    }
                }
            }
            SecondaryButton(title: "Edit lesson blocks") {
                showingEdit = true
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingContents = true
                } label: {
                    Label("Contents", systemImage: "list.bullet")
                }
                .accessibilityLabel("Course contents")
            }
        }
        .sheet(isPresented: $showingContents) {
            CourseContentsSheet(course: course, progress: progress)
        }
        .sheet(isPresented: $showingEdit) {
            LessonEditorSheet(courseID: course.id, lessonID: lesson.id)
        }
        .onDisappear {
            // Short content / dwell: sitting with the lesson counts as
            // reading (web SHORT_CONTENT_DWELL_MS). Scroll fraction is
            // tracked by Mark complete + checkpoint activity; native
            // scroll geometry lands with device validation.
            if Date().timeIntervalSince(openedAt) * 1000
                >= CourseProgressLogic.shortContentDwellMs {
                Task {
                    await store.recordReadFraction(
                        courseID: courseID, lessonID: lessonID, fraction: 0.5)
                }
            }
        }
    }

    private func blockActions(course: CourseModel, lesson: CourseLessonModel,
                              block: CourseBlockModel,
                              bookmarked: Bool) -> some View {
        HStack(spacing: 16) {
            Button {
                Task {
                    await store.toggleLessonBookmark(
                        courseID: course.id, lessonID: lesson.id,
                        blockID: block.id)
                }
            } label: {
                Label(bookmarked ? "Bookmarked" : "Bookmark",
                      systemImage: bookmarked ? "bookmark.fill" : "bookmark")
            }
            .frame(minHeight: DesignTokens.minimumTouchTarget)
            Button {
                highlightBlockID = block.id
                highlightQuote = ""
            } label: {
                Label("Highlight", systemImage: "highlighter")
            }
            .frame(minHeight: DesignTokens.minimumTouchTarget)
            Spacer()
            MonoCount(text: block.typeRaw, size: .caption)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(K.mutedInk.color)
        .sheet(isPresented: Binding(
            get: { highlightBlockID == block.id },
            set: { if !$0 { highlightBlockID = nil } })) {
            HighlightSheet(
                blockText: BlockPlainText.text(for: block),
                quote: $highlightQuote,
                existing: store.highlights(
                    documentType: "course", documentID: course.id,
                    locationID: "\(lesson.id)/\(block.id)"),
                onAdd: { quote in
                    Task {
                        _ = await store.addHighlight(
                            documentType: "course", documentID: course.id,
                            locationID: "\(lesson.id)/\(block.id)",
                            blockPlainText: BlockPlainText.text(for: block),
                            selected: quote)
                    }
                },
                onRemove: { id in
                    Task { await store.removeHighlight(id: id) }
                })
        }
    }
}

/// Highlight capture: type/paste the exact phrase (native text
/// selection in rendered Markdown is a device-validation follow-up;
/// anchoring itself is the exact web algorithm).
struct HighlightSheet: View {
    @Environment(\.dismiss) private var dismiss
    let blockText: String
    @Binding var quote: String
    var existing: [ReadingHighlightModel]
    var onAdd: (String) -> Void
    var onRemove: (String) -> Void
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Block text") {
                    Text(blockText).font(.subheadline)
                        .textSelection(.enabled)
                }
                Section("Phrase to highlight") {
                    TextField("Exact phrase from the block", text: $quote)
                        .accessibilityLabel("Phrase to highlight")
                    if let message {
                        Text(message).font(.footnote)
                            .foregroundStyle(K.coralInk.color)
                    }
                    Button("Add highlight") {
                        let normalized = ReadingHighlights.normalize(blockText)
                        if normalized.contains(
                            ReadingHighlights.normalize(quote)),
                           !quote.trimmingCharacters(in: .whitespaces).isEmpty {
                            onAdd(quote)
                            dismiss()
                        } else {
                            message = "That phrase isn't in this block. "
                                + "Copy it exactly."
                        }
                    }
                    .frame(minHeight: DesignTokens.minimumTouchTarget)
                }
                if !existing.isEmpty {
                    Section("Highlights here") {
                        ForEach(existing) { highlight in
                            HStack {
                                Text(highlight.quote)
                                Spacer()
                                Button("Remove", role: .destructive) {
                                    onRemove(highlight.id)
                                }
                                .frame(minHeight: DesignTokens.minimumTouchTarget)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Highlight")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Assessment runner: shuffled questions (Phase 3 presentation), no
/// instant feedback, timer when the assessment sets one, results with
/// pass/fail + per-question review. Records via CourseStore.
struct AssessmentView: View {
    @EnvironmentObject private var store: CourseStore
    let courseID: String
    let assessment: CourseAssessmentModel

    @State private var index = 0
    @State private var givens: [String: String] = [:]
    @State private var flashcardRevealed = false
    @State private var result: JSONValue?
    @State private var startedAt = Date()
    @State private var remainingSeconds: Int?

    private var questions: [QuestionModel] { assessment.questions }

    var body: some View {
        LearningScreen(assessment.title) {
            if let result {
                results(result)
            } else if questions.isEmpty {
                EmptyStateView(title: "No questions",
                               message: "This assessment has no questions yet.")
            } else {
                runner
            }
        }
        .task {
            startedAt = Date()
            if let limit = assessment.timeLimitMinutes {
                remainingSeconds = Int(limit * 60)
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()) { _ in
            guard result == nil, var remaining = remainingSeconds else {
                return
            }
            remaining -= 1
            remainingSeconds = max(0, remaining)
            if remaining <= 0 { submit() }
        }
    }

    private var runner: some View {
        let question = questions[min(index, questions.count - 1)]
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                MonoCount(text: "QUESTION \(index + 1) OF \(questions.count)")
                Spacer()
                if let remainingSeconds {
                    MonoCount(text: String(
                        format: "%d:%02d", remainingSeconds / 60,
                        remainingSeconds % 60))
                        .accessibilityLabel(
                            "\(remainingSeconds / 60) minutes "
                            + "\(remainingSeconds % 60) seconds left")
                }
            }
            ProgressRule(fraction: Double(index) / Double(max(questions.count, 1)))
            QuestionAnswerView(
                question: question,
                presentation: QuestionPresentation.make(
                    question: question,
                    sessionSeed: "assessment-\(assessment.id)"),
                given: Binding(
                    get: { givens[question.id] ?? "" },
                    set: { givens[question.id] = $0 }),
                flashcardRevealed: $flashcardRevealed)
            HStack(spacing: 12) {
                if index > 0 {
                    SecondaryButton(title: "Previous") {
                        index -= 1
                        flashcardRevealed = false
                    }
                }
                if index + 1 < questions.count {
                    PrimaryButton(title: "Next") {
                        index += 1
                        flashcardRevealed = false
                    }
                } else {
                    PrimaryButton(title: "Submit") { submit() }
                }
            }
            if index + 1 < questions.count {
                SecondaryButton(title: "Submit now") { submit() }
            }
        }
    }

    private func submit() {
        guard result == nil else { return }
        let answers = questions.map { question in
            (question: question,
             correct: question.type == .flashcard
                ? false
                : Grading.check(question, given: givens[question.id] ?? ""))
        }
        Task {
            result = await store.recordAssessment(
                courseID: courseID, assessment: assessment,
                answers: answers,
                durationMs: Date().timeIntervalSince(startedAt) * 1000)
        }
    }

    private func results(_ result: JSONValue) -> some View {
        let score = Int(result["score"]?.numberValue ?? 0)
        let total = Int(result["total"]?.numberValue ?? 0)
        let percentage = Int(result["percentage"]?.numberValue ?? 0)
        let passed = result["passed"]?.boolValue ?? false
        return VStack(alignment: .leading, spacing: 16) {
            AccentBlock(
                title: passed ? "Passed · \(percentage)%"
                    : "Not yet · \(percentage)%",
                detail: "\(score)/\(total) CORRECT · PASS "
                    + "\(Int(assessment.passingScore))%",
                grape: passed)
            ForEach(questions) { question in
                let given = givens[question.id] ?? ""
                let correct = question.type != .flashcard
                    && Grading.check(question, given: given)
                VStack(alignment: .leading, spacing: 4) {
                    Label(question.prompt,
                          systemImage: correct
                            ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(correct ? K.grape.color
                                         : K.coralInk.color)
                    Text("Your answer: \(given.isEmpty ? "—" : given)")
                        .font(.subheadline).foregroundStyle(K.ink.color)
                    if !correct {
                        Text("Answer: \(Grading.displayAnswer(question))")
                            .font(.subheadline)
                            .foregroundStyle(K.mutedInk.color)
                    }
                    if let explanation = question.explanation {
                        Text(explanation).font(.footnote)
                            .foregroundStyle(K.mutedInk.color)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Editors

struct CourseEditorSheet: View {
    @EnvironmentObject private var store: CourseStore
    @Environment(\.dismiss) private var dismiss
    let courseID: String?

    @State private var title = ""
    @State private var subject = ""
    @State private var description = ""
    @State private var level = ""
    @State private var tags = ""
    @State private var objectives = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Course") {
                    TextField("Title", text: $title)
                    TextField("Subject", text: $subject)
                    TextField("Level (optional)", text: $level)
                    TextField("Tags, comma separated", text: $tags)
                }
                Section("Description") {
                    TextEditor(text: $description).frame(minHeight: 80)
                }
                Section("Goals, one per line") {
                    TextEditor(text: $objectives).frame(minHeight: 80)
                }
                if let courseID, let course = store.course(id: courseID) {
                    Section("Structure") {
                        ForEach(course.modules) { module in
                            NavigationLink(module.title) {
                                CourseModuleEditorView(courseID: courseID,
                                                       moduleID: module.id)
                            }
                            .frame(minHeight: DesignTokens.minimumTouchTarget)
                        }
                        Button("Add module") { addModule(course) }
                            .frame(minHeight: DesignTokens.minimumTouchTarget)
                    }
                }
            }
            .navigationTitle(courseID == nil ? "New course" : "Edit course")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(
                            in: .whitespaces).isEmpty)
                }
            }
            .task {
                guard !loaded else { return }
                loaded = true
                if let courseID, let course = store.course(id: courseID) {
                    title = course.title
                    subject = course.subject
                    description = course.courseDescription ?? ""
                    level = course.level ?? ""
                    tags = course.tags.joined(separator: ", ")
                    objectives = course.objectives.joined(separator: "\n")
                }
            }
        }
    }

    private func addModule(_ course: CourseModel) {
        var updated = course
        var modules = updated.payload["modules"]?.arrayValue ?? []
        modules.append(.object([
            "id": .string(UUID().uuidString),
            "title": .string("Module \(modules.count + 1)"),
            "objectives": .array([]), "linkedDeckIds": .array([]),
            "lessons": .array([.object([
                "id": .string(UUID().uuidString),
                "title": .string("Lesson 1"), "objectives": .array([]),
                "blocks": .array([]), "questions": .array([]),
                "linkedDeckIds": .array([]),
            ])]),
        ]))
        updated.set("modules", .array(modules))
        Task { await store.saveCourse(updated) }
    }

    private func save() {
        Task {
            if let courseID, var course = store.course(id: courseID) {
                course.set("title", .string(title))
                course.set("subject", .string(subject))
                course.set("description", description.isEmpty
                           ? nil : .string(description))
                course.set("level", level.isEmpty ? nil : .string(level))
                course.set("tags", .strings(tags.split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }))
                course.set("objectives", .strings(objectives
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }))
                await store.saveCourse(course)
            } else {
                let course = await store.createCourse(title: title,
                                                      subject: subject)
                var updated = course
                updated.set("description", description.isEmpty
                            ? nil : .string(description))
                await store.saveCourse(updated)
            }
            dismiss()
        }
    }
}

struct CourseModuleEditorView: View {
    @EnvironmentObject private var store: CourseStore
    let courseID: String
    let moduleID: String
    @State private var title = ""
    @State private var loaded = false

    var body: some View {
        Form {
            if let course = store.course(id: courseID),
               let module = course.modules.first(where: { $0.id == moduleID }) {
                Section("Module") {
                    TextField("Title", text: $title)
                    Button("Save title") {
                        mutate(course) { modules in
                            for index in modules.indices
                            where modules[index]["id"]?.stringValue == moduleID {
                                modules[index].set("title", .string(title))
                            }
                        }
                    }
                    .frame(minHeight: DesignTokens.minimumTouchTarget)
                }
                Section("Lessons") {
                    ForEach(module.lessons) { lesson in
                        NavigationLink(lesson.title) {
                            LessonEditorSheet(courseID: courseID,
                                              lessonID: lesson.id)
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                    }
                    Button("Add lesson") {
                        mutate(course) { modules in
                            for index in modules.indices
                            where modules[index]["id"]?.stringValue == moduleID {
                                var lessons = modules[index]["lessons"]?
                                    .arrayValue ?? []
                                lessons.append(.object([
                                    "id": .string(UUID().uuidString),
                                    "title": .string(
                                        "Lesson \(lessons.count + 1)"),
                                    "objectives": .array([]),
                                    "blocks": .array([]),
                                    "questions": .array([]),
                                    "linkedDeckIds": .array([]),
                                ]))
                                modules[index].set("lessons", .array(lessons))
                            }
                        }
                    }
                    .frame(minHeight: DesignTokens.minimumTouchTarget)
                }
            }
        }
        .navigationTitle("Edit module")
        .task {
            guard !loaded else { return }
            loaded = true
            title = store.course(id: courseID)?.modules
                .first { $0.id == moduleID }?.title ?? ""
        }
    }

    private func mutate(_ course: CourseModel,
                        _ change: (inout [JSONValue]) -> Void) {
        var updated = course
        var modules = updated.payload["modules"]?.arrayValue ?? []
        change(&modules)
        updated.set("modules", .array(modules))
        Task { await store.saveCourse(updated) }
    }
}

/// Lesson editor: title/summary/objectives + block list editing.
struct LessonEditorSheet: View {
    @EnvironmentObject private var store: CourseStore
    @Environment(\.dismiss) private var dismiss
    let courseID: String
    let lessonID: String
    @State private var title = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                if let course = store.course(id: courseID),
                   let entry = course.lesson(id: lessonID) {
                    Section("Lesson") {
                        TextField("Title", text: $title)
                        Button("Save title") {
                            mutateLesson(course) { lesson in
                                lesson.set("title", .string(title))
                            }
                        }
                        .frame(minHeight: DesignTokens.minimumTouchTarget)
                    }
                    Section("Blocks") {
                        BlockListEditor(
                            blocks: entry.lesson.blocks,
                            onChange: { blocks in
                                mutateLesson(course) { lesson in
                                    lesson.set("blocks", .array(
                                        blocks.map(\.payload)))
                                }
                            })
                    }
                }
            }
            .navigationTitle("Edit lesson")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                guard !loaded else { return }
                loaded = true
                title = store.course(id: courseID)?.lesson(id: lessonID)?
                    .lesson.title ?? ""
            }
        }
    }

    private func mutateLesson(_ course: CourseModel,
                              _ change: (inout JSONValue) -> Void) {
        var updated = course
        var modules = updated.payload["modules"]?.arrayValue ?? []
        for mi in modules.indices {
            var lessons = modules[mi]["lessons"]?.arrayValue ?? []
            for li in lessons.indices
            where lessons[li]["id"]?.stringValue == lessonID {
                change(&lessons[li])
            }
            modules[mi].set("lessons", .array(lessons))
        }
        updated.set("modules", .array(modules))
        Task { await store.saveCourse(updated) }
    }
}

/// Shared block list editor (lessons + standalone modules): add any of
/// the 17 types, reorder, delete, edit fields. Structured content is
/// edited as validated JSON (exact stored shape; errors shown, never
/// silently dropped).
struct BlockListEditor: View {
    let blocks: [CourseBlockModel]
    var onChange: ([CourseBlockModel]) -> Void
    @State private var editingBlockID: String?

    var body: some View {
        ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(block.title ?? block.type?.label ?? block.typeRaw)
                        .foregroundStyle(K.ink.color)
                    MonoCount(text: block.typeRaw, size: .caption)
                }
                Spacer()
                Button {
                    move(from: index, to: index - 1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .disabled(index == 0)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("Move block up")
                Button {
                    move(from: index, to: index + 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .disabled(index == blocks.count - 1)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("Move block down")
                Button(role: .destructive) {
                    var updated = blocks
                    updated.remove(at: index)
                    onChange(updated)
                } label: {
                    Image(systemName: "trash")
                }
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("Delete block")
            }
            .contentShape(Rectangle())
            .onTapGesture { editingBlockID = block.id }
            .accessibilityHint("Tap to edit block")
        }
        Menu {
            ForEach(CourseBlockType.allCases, id: \.rawValue) { type in
                Button(type.label) {
                    onChange(blocks + [CourseBlockModel.new(type: type)])
                }
            }
        } label: {
            Label("Add block", systemImage: "plus")
                .frame(minHeight: DesignTokens.minimumTouchTarget)
        }
        .sheet(isPresented: Binding(
            get: { editingBlockID != nil },
            set: { if !$0 { editingBlockID = nil } })) {
            if let block = blocks.first(where: { $0.id == editingBlockID }) {
                BlockEditorSheet(block: block) { updated in
                    onChange(blocks.map { $0.id == updated.id ? updated : $0 })
                }
            }
        }
    }

    private func move(from: Int, to: Int) {
        guard blocks.indices.contains(from), blocks.indices.contains(to)
        else { return }
        var updated = blocks
        updated.swapAt(from, to)
        onChange(updated)
    }
}

struct BlockEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let block: CourseBlockModel
    var onSave: (CourseBlockModel) -> Void

    @State private var title = ""
    @State private var markdown = ""
    @State private var tone = "info"
    @State private var url = ""
    @State private var alt = ""
    @State private var caption = ""
    @State private var questionId = ""
    @State private var contentJSON = ""
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section(block.type?.label ?? block.typeRaw) {
                    TextField("Title (optional)", text: $title)
                    if block.type == .callout {
                        Picker("Tone", selection: $tone) {
                            Text("Info").tag("info")
                            Text("Tip").tag("tip")
                            Text("Warning").tag("warning")
                            Text("Definition").tag("definition")
                        }
                    }
                    if block.type == .image {
                        TextField("Image URL (external images are blocked)",
                                  text: $url)
                            .textInputAutocapitalization(.never)
                        TextField("Alt text", text: $alt)
                        TextField("Caption", text: $caption)
                    }
                    if block.type == .checkpoint {
                        TextField("Question ID", text: $questionId)
                            .textInputAutocapitalization(.never)
                    }
                    if block.type == .activity {
                        TextField("Linked deck ID", text: $markdown)
                            .textInputAutocapitalization(.never)
                    }
                }
                if block.type == .markdown || block.type == .callout
                    || block.type == .example {
                    Section("Markdown (single line breaks are kept)") {
                        TextEditor(text: $markdown).frame(minHeight: 160)
                            .accessibilityLabel("Block markdown")
                    }
                    Section("Preview") {
                        MarkdownView(markdown: markdown)
                    }
                }
                if block.type?.isStructured == true {
                    Section("Content JSON (exact stored shape)") {
                        TextEditor(text: $contentJSON).frame(minHeight: 200)
                            .font(DesignTokens.Typography.mono(13))
                            .accessibilityLabel("Block content JSON")
                    }
                    if let error {
                        Section {
                            Text(error).foregroundStyle(K.coralInk.color)
                        }
                    }
                }
            }
            .navigationTitle("Edit block")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .task {
                guard !loaded else { return }
                loaded = true
                title = block.title ?? ""
                markdown = block.markdown ?? ""
                tone = block.tone ?? "info"
                url = block.url ?? ""
                alt = block.alt ?? ""
                caption = block.caption ?? ""
                questionId = block.questionId ?? ""
                if let content = block.content,
                   let data = try? content.serializedData(pretty: true) {
                    contentJSON = String(data: data, encoding: .utf8) ?? "{}"
                }
            }
        }
    }

    private func save() {
        var updated = block
        updated.set("title", title.isEmpty ? nil : .string(title))
        switch block.type {
        case .markdown, .callout, .example, .activity:
            updated.set("markdown", .string(markdown))
            if block.type == .callout { updated.set("tone", .string(tone)) }
        case .image:
            updated.set("url", url.isEmpty ? nil : .string(url))
            updated.set("alt", alt.isEmpty ? nil : .string(alt))
            updated.set("caption", caption.isEmpty ? nil : .string(caption))
        case .checkpoint:
            updated.set("questionId",
                        questionId.isEmpty ? nil : .string(questionId))
        default:
            break
        }
        if let type = block.type, type.isStructured {
            guard let parsed = try? JSONValue.parse(Data(contentJSON.utf8)),
                  parsed.objectValue != nil else {
                error = "That content isn't valid JSON. Nothing was saved."
                return
            }
            var probe = updated
            probe.set("content", parsed)
            let errors = ContentBlocks.validationErrors(for: probe.payload)
            guard errors.isEmpty else {
                error = errors.joined(separator: "\n")
                return
            }
            updated.set("content",
                        ContentBlocks.buildContent(type: type, raw: parsed))
        }
        onSave(updated)
        dismiss()
    }
}

/// Paste-JSON import for courses/modules with web validation wording.
struct CourseImportSheet: View {
    enum Kind { case course, module }
    @EnvironmentObject private var store: CourseStore
    @Environment(\.dismiss) private var dismiss
    let kind: Kind
    @State private var json = ""
    @State private var outcome: CourseStore.ImportOutcome?

    var body: some View {
        NavigationStack {
            Form {
                Section(kind == .course ? "Course JSON" : "Module JSON") {
                    TextEditor(text: $json).frame(minHeight: 220)
                        .font(DesignTokens.Typography.mono(13))
                        .accessibilityLabel("Import JSON")
                    Text("Paste JSON from Prompt Forge. It is validated "
                         + "before anything is saved; invalid input "
                         + "never touches your library.")
                        .font(.footnote).foregroundStyle(K.mutedInk.color)
                }
                if let outcome {
                    if !outcome.errors.isEmpty {
                        Section("Errors") {
                            ForEach(outcome.errors, id: \.self) { error in
                                Text(error).foregroundStyle(K.coralInk.color)
                            }
                        }
                    }
                    if !outcome.warnings.isEmpty {
                        Section("Warnings") {
                            ForEach(outcome.warnings, id: \.self) { warning in
                                Text(warning).foregroundStyle(K.mutedInk.color)
                            }
                        }
                    }
                }
            }
            .navigationTitle(kind == .course ? "Import course" : "Import module")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        Task {
                            let result = kind == .course
                                ? await store.importCourse(json: json)
                                : await store.importModule(json: json)
                            outcome = result
                            if result.ok { dismiss() }
                        }
                    }
                    .disabled(json.trimmingCharacters(
                        in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
