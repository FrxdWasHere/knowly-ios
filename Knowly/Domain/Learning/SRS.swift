import Foundation

/// SRS port of web `srs.ts` (SM-2 variant). Golden-tested against the web
/// suite's expectations: ease starts 2.5, clamped 1.3...3.0; leech at
/// 3 lapses; suspended cards excluded from every study surface except
/// the leech list (so they can be un-paused). Times are epoch ms.
enum SrsEngine {
    static let dayMs: Double = 86_400_000
    static let leechThreshold = 3
    static let dailyNewCardCapMin = 0
    static let dailyNewCardCapMax = 100

    // MARK: Config clamping (#27: imported backups bypass the sliders)

    private static func clampNumber(_ value: Double?, min: Double, max: Double,
                                    fallback: Double) -> Double {
        let number = (value?.isFinite == true) ? value! : fallback
        return Swift.min(max, Swift.max(min, number))
    }

    static func clampDailyNewCardCap(_ value: Double?) -> Int {
        guard let value, value.isFinite else {
            return SrsConfig.defaults.dailyNewCardCap
        }
        return Swift.min(dailyNewCardCapMax,
                         Swift.max(dailyNewCardCapMin, Int(value.rounded(.down))))
    }

    static func clampConfig(learningStepMinutes: Double?, easyBonus: Double?,
                            intervalModifier: Double?, maxIntervalDays: Double?,
                            dailyNewCardCap: Double?) -> SrsConfig {
        let d = SrsConfig.defaults
        return SrsConfig(
            learningStepMinutes: clampNumber(learningStepMinutes, min: 1, max: 60,
                                             fallback: d.learningStepMinutes),
            easyBonus: clampNumber(easyBonus, min: 1, max: 1.6, fallback: d.easyBonus),
            intervalModifier: clampNumber(intervalModifier, min: 0.5, max: 2,
                                          fallback: d.intervalModifier),
            maxIntervalDays: clampNumber(maxIntervalDays, min: 30, max: 730,
                                         fallback: d.maxIntervalDays),
            dailyNewCardCap: clampDailyNewCardCap(dailyNewCardCap))
    }

    static func clampConfig(_ config: SrsConfig?) -> SrsConfig {
        guard let config else { return .defaults }
        return clampConfig(
            learningStepMinutes: config.learningStepMinutes,
            easyBonus: config.easyBonus,
            intervalModifier: config.intervalModifier,
            maxIntervalDays: config.maxIntervalDays,
            dailyNewCardCap: Double(config.dailyNewCardCap))
    }

    // MARK: Scheduling

    private static func clampEase(_ ease: Double) -> Double {
        Swift.min(3, Swift.max(1.3, (ease * 100).rounded() / 100))
    }

    static func newCard(now: Double) -> SrsCard {
        SrsCard(ease: 2.5, interval: 0, due: now, reps: 0, lapses: 0,
                lastReviewed: 0, streak: 0)
    }

    static func previewInterval(card: SrsCard?, grade: SRSGrade,
                                config: SrsConfig? = nil) -> Double {
        let cfg = clampConfig(config)
        let c = card ?? newCard(now: 0)
        func clamp(_ days: Double) -> Double {
            Swift.min(cfg.maxIntervalDays, Swift.max(0, days))
        }
        switch grade {
        case .again:
            return 0
        case .hard:
            return clamp(c.reps == 0 ? 1
                : Swift.max(1, (c.interval * 1.2 * cfg.intervalModifier).rounded()))
        case .good:
            if c.reps == 0 { return clamp(1) }
            if c.interval <= 1 { return clamp(3) }
            return clamp(Swift.max(1, (c.interval * c.ease * cfg.intervalModifier).rounded()))
        case .easy:
            if c.reps == 0 { return clamp(3) }
            if c.interval <= 1 { return clamp(5) }
            return clamp(Swift.max(2, (c.interval * c.ease * cfg.easyBonus
                                        * cfg.intervalModifier).rounded()))
        }
    }

    static func schedule(card: SrsCard?, grade: SRSGrade, now: Double,
                         config: SrsConfig? = nil) -> SrsCard {
        let cfg = clampConfig(config)
        let c = card ?? newCard(now: now)
        let interval = previewInterval(card: c, grade: grade, config: cfg)
        let easeDelta: Double = grade == .again ? -0.2
            : grade == .hard ? -0.15 : grade == .easy ? 0.12 : 0
        return SrsCard(
            ease: clampEase(c.ease + easeDelta),
            interval: interval,
            due: grade == .again
                ? now + cfg.learningStepMinutes * 60_000
                : now + interval * dayMs,
            reps: c.reps + 1,
            lapses: c.lapses + (grade == .again ? 1 : 0),
            lastReviewed: now,
            streak: grade == .again ? 0 : c.streak + 1)
    }

    enum Stage: String { case new, learning, young, mature }

    static func stage(card: SrsCard?) -> Stage {
        guard let card, card.reps > 0 else { return .new }
        if card.interval < 1 { return .learning }
        if card.interval < 21 { return .young }
        return .mature
    }

    static func isDue(card: SrsCard?, now: Double) -> Bool {
        card == nil || card!.due <= now
    }

    /// Shared pause check (#8): suspended = out of every study surface.
    static func isCardActive(deck: DeckModel, questionID: String) -> Bool {
        !deck.suspended.contains(questionID)
    }

    // MARK: Deck stats

    struct DeckStats: Equatable {
        var total = 0
        var due = 0
        var dueReview = 0
        var fresh = 0
        var learning = 0
        var young = 0
        var mature = 0
        var health = 0
        var nextDue: Double?
        var ease = 2.5
        var retention = 0
    }

    static func deckStats(deck: DeckModel, now: Double) -> DeckStats {
        let map = deck.srs
        let paused = Set(deck.suspended)
        var stats = DeckStats()
        var easeSum = 0.0
        var seen = 0
        var lapsed = 0
        for question in deck.questions where !paused.contains(question.id) {
            stats.total += 1
            let card = map[question.id]
            switch stage(card: card) {
            case .new: stats.fresh += 1
            case .learning: stats.learning += 1
            case .young: stats.young += 1
            case .mature: stats.mature += 1
            }
            if let card, card.reps > 0 {
                seen += 1
                easeSum += card.ease
                if card.lapses > 0 { lapsed += 1 }
            }
            if isDue(card: card, now: now) {
                stats.due += 1
                if let card, card.reps > 0 { stats.dueReview += 1 }
            } else if let card, stats.nextDue == nil || card.due < stats.nextDue! {
                stats.nextDue = card.due
            }
        }
        stats.health = stats.total > 0
            ? Int((Double(stats.young + stats.mature) / Double(stats.total) * 100).rounded())
            : 0
        stats.ease = seen > 0 ? (easeSum / Double(seen) * 100).rounded() / 100 : 2.5
        stats.retention = seen > 0
            ? Int((Double(seen - lapsed) / Double(seen) * 100).rounded()) : 0
        return stats
    }

    // MARK: Queues

    /// Every due card across decks, oldest-due first (new cards sort first).
    static func collectDue(decks: [DeckModel], now: Double) -> [StudyItem] {
        var items: [StudyItem] = []
        for deck in decks {
            let map = deck.srs
            let paused = Set(deck.suspended)
            for question in deck.questions where !paused.contains(question.id) {
                let card = map[question.id]
                guard isDue(card: card, now: now) else { continue }
                items.append(StudyItem(deckId: deck.id, deckTitle: deck.title,
                                       question: question, card: card))
            }
        }
        return items.sorted { ($0.card?.due ?? 0) < ($1.card?.due ?? 0) }
    }

    struct DailyReviewQueue: Equatable {
        var queue: [StudyItem]
        var overdueReviews: Int
        var newIncluded: Int
        var deferredNew: Int
    }

    /// Feature 121: overdue reviews first (uncapped), then new cards to cap.
    static func buildDailyReviewQueue(decks: [DeckModel], now: Double,
                                      cap: Int = SrsConfig.defaults.dailyNewCardCap)
        -> DailyReviewQueue {
        let due = collectDue(decks: decks, now: now)
        let reviews = due.filter { ($0.card?.reps ?? 0) > 0 }
        let fresh = due.filter { ($0.card?.reps ?? 0) == 0 }
        let limit = clampDailyNewCardCap(Double(cap))
        let admitted = Array(fresh.prefix(limit))
        return DailyReviewQueue(
            queue: reviews + admitted,
            overdueReviews: reviews.count,
            newIncluded: admitted.count,
            deferredNew: fresh.count - admitted.count)
    }

    // MARK: Weak spots & leeches

    static func weakness(card: SrsCard) -> Double {
        Double(card.lapses) * 3 + Swift.max(0, 2.5 - card.ease) * 4
            - Double(Swift.min(card.streak, 5))
    }

    static func isWeak(card: SrsCard?) -> Bool {
        guard let card, card.reps > 0 else { return false }
        return card.lapses > 0 || card.ease < 2.4 || card.streak == 0
    }

    static func collectWeak(decks: [DeckModel], limit: Int = 200) -> [StudyItem] {
        var items: [StudyItem] = []
        for deck in decks {
            let map = deck.srs
            let paused = Set(deck.suspended)
            for question in deck.questions where !paused.contains(question.id) {
                let card = map[question.id]
                guard isWeak(card: card) else { continue }
                items.append(StudyItem(deckId: deck.id, deckTitle: deck.title,
                                       question: question, card: card))
            }
        }
        return Array(items.sorted {
            weakness(card: $0.card!) > weakness(card: $1.card!)
        }.prefix(limit))
    }

    struct LeechItem: Identifiable, Equatable {
        var item: StudyItem
        var lapses: Int
        var suspended: Bool
        var id: String { item.id }
    }

    /// Suspended leeches included (un-pause path); suspended non-leeches not.
    static func collectLeeches(decks: [DeckModel],
                               threshold: Int = leechThreshold) -> [LeechItem] {
        var items: [LeechItem] = []
        for deck in decks {
            let map = deck.srs
            let paused = Set(deck.suspended)
            for question in deck.questions {
                guard let card = map[question.id], card.reps > 0,
                      card.lapses >= threshold else { continue }
                items.append(LeechItem(
                    item: StudyItem(deckId: deck.id, deckTitle: deck.title,
                                    question: question, card: card),
                    lapses: card.lapses,
                    suspended: paused.contains(question.id)))
            }
        }
        return items.sorted {
            $0.lapses != $1.lapses ? $0.lapses > $1.lapses
                : weakness(card: $0.item.card!) > weakness(card: $1.item.card!)
        }
    }

    /// Feature 122 leech drill: weakest cards, short cap (default 5).
    static func leechDrill(decks: [DeckModel], limit: Int = 5) -> [StudyItem] {
        collectWeak(decks: decks, limit: limit)
    }

    // MARK: Forecast

    struct ForecastDay: Equatable, Identifiable {
        var key: String
        var label: String
        var count: Int
        var isToday: Bool
        var id: String { key }
    }

    static func dayKey(_ epochMs: Double, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: epochMs / 1000)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0,
                      parts.day ?? 0)
    }

    static func forecast(decks: [DeckModel], days: Int = 7, now: Double,
                         newCardCap: Int? = nil) -> [ForecastDay] {
        var buckets: [String: Int] = [:]
        var order: [String] = []
        for offset in 0..<days {
            let key = dayKey(now + Double(offset) * dayMs)
            buckets[key] = 0
            order.append(key)
        }
        let todayKey = dayKey(now)
        let lastKey = dayKey(now + Double(days - 1) * dayMs)
        let tomorrowKey = days > 1 ? dayKey(now + dayMs) : nil
        let cap = newCardCap.map { clampDailyNewCardCap(Double($0)) }
        var newAdmittedToday = 0

        for deck in decks {
            let map = deck.srs
            let paused = Set(deck.suspended)
            for question in deck.questions where !paused.contains(question.id) {
                let card = map[question.id]
                let isNew = card == nil || card!.reps == 0
                var key = isDue(card: card, now: now) ? todayKey : dayKey(card!.due)
                if let cap, isNew, isDue(card: card, now: now),
                   let tomorrowKey, newAdmittedToday >= cap {
                    key = tomorrowKey
                } else if cap != nil, isNew, isDue(card: card, now: now) {
                    newAdmittedToday += 1
                }
                if key > lastKey { continue }
                let bucketKey = key < todayKey ? todayKey : key
                buckets[bucketKey, default: 0] += 1
            }
        }
        let weekday = DateFormatter()
        weekday.dateFormat = "EEE"
        return order.enumerated().map { index, key in
            ForecastDay(
                key: key,
                label: index == 0 ? "Today" : index == 1 ? "Tmrw"
                    : weekday.string(from: Date(
                        timeIntervalSince1970: (now + Double(index) * dayMs) / 1000)),
                count: buckets[key] ?? 0,
                isToday: index == 0)
        }
    }

    // MARK: Formatting

    static func formatDue(_ due: Double?, now: Double) -> String {
        guard let due else { return "Not scheduled" }
        let diff = due - now
        if diff <= 0 { return "Due now" }
        let mins = Int((diff / 60_000).rounded())
        if mins < 60 { return "in \(mins)m" }
        let hours = Int((diff / 3_600_000).rounded())
        if hours < 24 { return "in \(hours)h" }
        let days = Int((diff / dayMs).rounded())
        if days == 1 { return "tomorrow" }
        if days < 30 { return "in \(days)d" }
        return "in \(Int((Double(days) / 30).rounded()))mo"
    }

    static func formatInterval(days: Double) -> String {
        if days <= 0 { return "10m" }
        if days == 1 { return "1d" }
        if days < 30 { return "\(Int(days))d" }
        let months = Int((days / 30).rounded())
        if months < 12 { return "\(months)mo" }
        return String(format: "%.1fy", days / 365)
    }

    // MARK: Outcome mapping / retry cap / amend

    /// #28: fast recall only counts as easy for flashcard/short-answer,
    /// never with a hint. Skip grades nothing.
    static func gradeFromOutcome(correct: Bool?, timeMs: Double?,
                                 type: QuestionType?,
                                 hintUsed: Bool = false) -> SRSGrade? {
        guard let correct else { return nil }
        if !correct { return .again }
        let fastRecall = (timeMs ?? .infinity) < 6000 && !hintUsed
            && (type == .flashcard || type == .shortAnswer)
        return fastRecall ? .easy : .good
    }

    /// Bug bash 2 #6: a correct in-round retry must not re-grade a card
    /// already graded again this round.
    static func capRetryGrade(_ grade: SRSGrade,
                              gradedAgainThisRound: Bool) -> SRSGrade? {
        gradedAgainThisRound ? nil : grade
    }

    /// Feature 125 amend-don't-stack (retry-incorrect / actually-right).
    static func amendGrade(card: SrsCard, previousGrade: SRSGrade,
                           newGrade: SRSGrade, now: Double,
                           config: SrsConfig? = nil) -> SrsCard {
        let easeDelta: Double = previousGrade == .again ? -0.2
            : previousGrade == .hard ? -0.15 : previousGrade == .easy ? 0.12 : 0
        var restored = card
        restored.ease = clampEase(card.ease - easeDelta)
        restored.interval = previousGrade == .again ? 0 : card.interval
        restored.reps = Swift.max(0, card.reps - 1)
        restored.lapses = Swift.max(0, card.lapses - (previousGrade == .again ? 1 : 0))
        restored.streak = previousGrade == .again ? 0 : Swift.max(0, card.streak - 1)
        return schedule(card: restored, grade: newGrade, now: now, config: config)
    }
}

/// Cram queue (web cram.tsx buildQueue): schedule-free, suspended excluded,
/// orders random / weakest / unseen, counts 10/20/50/100/all. Cram never
/// writes SRS dates.
enum CramEngine {
    enum Order: String, CaseIterable {
        case random, weakest, unseen
        var label: String {
            switch self {
            case .random: return "Shuffled"
            case .weakest: return "Weakest first"
            case .unseen: return "Unseen first"
            }
        }
    }

    static let counts = [10, 20, 50, 100, 0]

    static func buildQueue(decks: [DeckModel], deckIds: [String], order: Order,
                           count: Int, seed: UInt64? = nil) -> [StudyItem] {
        var items: [StudyItem] = []
        for deck in decks where deckIds.contains(deck.id) {
            let map = deck.srs
            for question in deck.questions
            where SrsEngine.isCardActive(deck: deck, questionID: question.id) {
                items.append(StudyItem(deckId: deck.id, deckTitle: deck.title,
                                       question: question, card: map[question.id]))
            }
        }
        switch order {
        case .random:
            items = seed.map { Shuffling.shuffled(items, seed: $0) }
                ?? Shuffling.shuffled(items)
        case .weakest:
            items.sort {
                ($0.card.map(SrsEngine.weakness) ?? 0)
                    > ($1.card.map(SrsEngine.weakness) ?? 0)
            }
        case .unseen:
            items.sort {
                (SrsEngine.stage(card: $0.card) == .new ? 0 : 1)
                    < (SrsEngine.stage(card: $1.card) == .new ? 0 : 1)
            }
        }
        return count > 0 ? Array(items.prefix(count)) : items
    }
}
