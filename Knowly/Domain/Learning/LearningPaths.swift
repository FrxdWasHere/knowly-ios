import Foundation

/// Learning Paths: native builder/progress over the exact web
/// LearningPath shape. The web planner (learning-paths.ts, 2.1k lines)
/// also does smart/manual/imported planning, prompt building and repair;
/// Phase 3 ships the auto concept-stage builder, progress, unlocking,
/// answer application and audit. Planner parity gaps are disclosed in
/// docs/phase3/01-phase3-core-learning.md.
enum LearningPaths {
    static let purposes = [
        "concept-exposure", "comprehension", "active-recall", "application",
        "reinforcement", "integration", "retention", "mastery",
    ]
    static let activityTypes = [
        "concept-introduction", "understanding-check", "active-recall",
        "application-exercises", "reinforcement-practice",
        "integration-challenge", "final-assessment", "review-session",
        "practice-quiz", "scenario-based", "problem-solving",
        "concept-mapping", "self-assessment", "mastery-check",
        "bonus-challenge", "error-analysis",
    ]

    static func conceptOf(_ question: QuestionModel) -> String {
        let concept = question.concept?.trimmingCharacters(in: .whitespaces)
        return (concept?.isEmpty == false) ? concept! : "General"
    }

    /// Rough per-question minutes by type (planner estimate only).
    static func questionMinutes(_ questions: [QuestionModel]) -> Double {
        questions.reduce(0) { total, question in
            switch question.type {
            case .flashcard, .trueFalse: return total + 0.5
            case .matching, .ordering, .wordBank: return total + 1.5
            default: return total + 1
            }
        }
    }

    /// Auto path: one stage per concept (first-seen order, General last),
    /// suspended cards excluded, each stage an active-recall activity plus
    /// a mastery check over the same cards.
    static func buildAutoPath(deck: DeckModel, now: Double) -> LearningPathModel {
        let active = deck.questions.filter {
            SrsEngine.isCardActive(deck: deck, questionID: $0.id)
        }
        var conceptOrder: [String] = []
        var byConcept: [String: [QuestionModel]] = [:]
        for question in active {
            let concept = conceptOf(question)
            if byConcept[concept] == nil { conceptOrder.append(concept) }
            byConcept[concept, default: []].append(question)
        }
        conceptOrder.sort {
            ($0 == "General") == ($1 == "General") ? false : $1 == "General"
        }
        let stages: [LearningStageModel] = conceptOrder.enumerated().map { index, concept in
            let questions = byConcept[concept] ?? []
            let refs = questions.map {
                ActivityQuestionRef(questionId: $0.id, isReinforcement: nil,
                                    mastered: deck.masteredIds.contains($0.id),
                                    attempts: 0, correctAttempts: 0,
                                    lastAnsweredAt: nil)
            }
            let minutes = questionMinutes(questions)
            let activities = [
                LearningActivityModel(
                    id: UUID().uuidString, type: "active-recall",
                    title: "Recall \(concept)", description: nil,
                    objective: "Answer every \(concept) card from memory",
                    questions: refs, estimatedMinutes: minutes,
                    masteryPct: 0, completed: false, completedAt: nil),
                LearningActivityModel(
                    id: UUID().uuidString, type: "mastery-check",
                    title: "\(concept) mastery check", description: nil,
                    objective: "Prove \(concept) without hints",
                    questions: refs, estimatedMinutes: minutes,
                    masteryPct: 0, completed: false, completedAt: nil),
            ]
            return LearningStageModel(
                id: UUID().uuidString, index: index, title: concept,
                description: nil,
                purpose: index == 0 ? "concept-exposure" : "active-recall",
                objectives: ["Master \(concept)"],
                concepts: [concept],
                prerequisiteConcepts: index > 0 ? [conceptOrder[index - 1]] : nil,
                difficultyTarget: "medium",
                progress: StageProgressModel(
                    status: "not-started", completedAt: nil, startedAt: nil,
                    totalQuestionsAnswered: 0, correctAnswers: 0,
                    questionsRequiringReinforcement: []),
                activities: activities, masteryPct: 0,
                estimatedMinutes: minutes * 2)
        }
        return LearningPathModel(
            id: UUID().uuidString, deckId: deck.id,
            title: "\(deck.title) path", description: nil, source: "auto",
            lengthPreset: nil, stages: stages, createdAt: now, updatedAt: now,
            completedAt: nil, totalMasteryPct: 0,
            conceptsCovered: conceptOrder,
            estimatedMinutes: stages.reduce(0) { $0 + $1.estimatedMinutes },
            reinforcementQuestionIds: [])
    }

    struct Stats: Equatable {
        var stageCount: Int
        var completedStages: Int
        var totalQuestions: Int
        var masteredQuestions: Int
        var masteryPct: Double
    }

    static func stats(path: LearningPathModel) -> Stats {
        var seen = Set<String>()
        var mastered = Set<String>()
        for stage in path.stages {
            for activity in stage.activities {
                for ref in activity.questions {
                    seen.insert(ref.questionId)
                    if ref.mastered { mastered.insert(ref.questionId) }
                }
            }
        }
        return Stats(
            stageCount: path.stages.count,
            completedStages: path.stages.filter {
                $0.progress.status == "completed"
            }.count,
            totalQuestions: seen.count,
            masteredQuestions: mastered.count,
            masteryPct: seen.isEmpty ? 0
                : Double(mastered.count) / Double(seen.count) * 100)
    }

    static func isStageUnlocked(path: LearningPathModel, stageId: String) -> Bool {
        guard let index = path.stages.firstIndex(where: { $0.id == stageId })
        else { return false }
        if index == 0 { return true }
        return path.stages[index - 1].progress.status == "completed"
            || path.stages[index].progress.status != "not-started"
    }

    static func nextActivity(stage: LearningStageModel) -> LearningActivityModel? {
        stage.activities.first { !$0.completed }
    }

    private static func recompute(_ path: inout LearningPathModel, now: Double) {
        for stageIndex in path.stages.indices {
            var stage = path.stages[stageIndex]
            for activityIndex in stage.activities.indices {
                var activity = stage.activities[activityIndex]
                let total = activity.questions.count
                let mastered = activity.questions.filter(\.mastered).count
                activity.masteryPct = total == 0 ? 100
                    : Double(mastered) / Double(total) * 100
                activity.completed = total > 0 && mastered == total
                if activity.completed, activity.completedAt == nil {
                    activity.completedAt = now
                }
                if !activity.completed { activity.completedAt = nil }
                stage.activities[activityIndex] = activity
            }
            let refs = stage.activities.flatMap(\.questions)
            let unique = Dictionary(refs.map { ($0.questionId, $0.mastered) },
                                    uniquingKeysWith: { $0 || $1 })
            stage.masteryPct = unique.isEmpty ? 0
                : Double(unique.values.filter { $0 }.count)
                    / Double(unique.count) * 100
            if stage.activities.allSatisfy(\.completed), !stage.activities.isEmpty {
                stage.progress.status = "completed"
                if stage.progress.completedAt == nil {
                    stage.progress.completedAt = now
                }
            } else if stage.progress.totalQuestionsAnswered > 0 {
                stage.progress.status = "in-progress"
                stage.progress.completedAt = nil
            }
            path.stages[stageIndex] = stage
        }
        path.totalMasteryPct = stats(path: path).masteryPct
        path.updatedAt = now
        if !path.stages.isEmpty,
           path.stages.allSatisfy({ $0.progress.status == "completed" }) {
            if path.completedAt == nil { path.completedAt = now }
        } else {
            path.completedAt = nil
        }
    }

    static func markStageStarted(path: LearningPathModel, stageId: String,
                                 now: Double) -> LearningPathModel {
        var path = path
        guard let index = path.stages.firstIndex(where: { $0.id == stageId })
        else { return path }
        if path.stages[index].progress.status == "not-started" {
            path.stages[index].progress.status = "in-progress"
        }
        if path.stages[index].progress.startedAt == nil {
            path.stages[index].progress.startedAt = now
        }
        path.updatedAt = now
        return path
    }

    /// Apply one answered card: attempts/mastery per activity ref, stage
    /// counters, reinforcement list on a miss (cleared on a later hit).
    static func applyAnswer(path: LearningPathModel, questionID: String,
                            correct: Bool, now: Double) -> LearningPathModel {
        var path = path
        for stageIndex in path.stages.indices {
            var touched = false
            for activityIndex in path.stages[stageIndex].activities.indices {
                for refIndex in path.stages[stageIndex]
                    .activities[activityIndex].questions.indices
                where path.stages[stageIndex].activities[activityIndex]
                    .questions[refIndex].questionId == questionID {
                    var ref = path.stages[stageIndex].activities[activityIndex]
                        .questions[refIndex]
                    ref.attempts += 1
                    if correct {
                        ref.correctAttempts += 1
                        ref.mastered = true
                    } else {
                        ref.mastered = false
                    }
                    ref.lastAnsweredAt = now
                    path.stages[stageIndex].activities[activityIndex]
                        .questions[refIndex] = ref
                    touched = true
                }
            }
            if touched {
                path.stages[stageIndex].progress.totalQuestionsAnswered += 1
                if correct {
                    path.stages[stageIndex].progress.correctAnswers += 1
                    path.stages[stageIndex].progress
                        .questionsRequiringReinforcement
                        .removeAll { $0 == questionID }
                } else if !path.stages[stageIndex].progress
                    .questionsRequiringReinforcement.contains(questionID) {
                    path.stages[stageIndex].progress
                        .questionsRequiringReinforcement.append(questionID)
                }
                if path.stages[stageIndex].progress.startedAt == nil {
                    path.stages[stageIndex].progress.startedAt = now
                }
            }
        }
        if correct {
            path.reinforcementQuestionIds.removeAll { $0 == questionID }
        } else if !path.reinforcementQuestionIds.contains(questionID) {
            path.reinforcementQuestionIds.append(questionID)
        }
        recompute(&path, now: now)
        return path
    }

    struct Audit: Equatable {
        var uncoveredQuestionIds: [String] = []
        var danglingQuestionIds: [String] = []
        var duplicateQuestionIds: [String] = []
        var isClean: Bool {
            uncoveredQuestionIds.isEmpty && danglingQuestionIds.isEmpty
        }
    }

    static func audit(path: LearningPathModel?, deck: DeckModel) -> Audit {
        let deckIds = Set(deck.questions.map(\.id))
        var counts: [String: Int] = [:]
        var covered = Set<String>()
        for stage in path?.stages ?? [] {
            // Count once per stage: the same card in recall + mastery
            // check of one stage is by design, not a duplicate.
            var stageIds = Set<String>()
            for activity in stage.activities {
                for ref in activity.questions { stageIds.insert(ref.questionId) }
            }
            for id in stageIds {
                counts[id, default: 0] += 1
                covered.insert(id)
            }
        }
        return Audit(
            uncoveredQuestionIds: deck.questions.map(\.id)
                .filter { !covered.contains($0) },
            danglingQuestionIds: covered.filter { !deckIds.contains($0) }.sorted(),
            duplicateQuestionIds: counts.filter { $0.value > 1 }.keys.sorted())
    }
}
