import Foundation
import SwiftData

/// Counts what was done in a period, for the whole library or for one stack. Throws when something cannot be read:
/// numbers without a part of the answers would be wrong.
struct LibraryStatisticsReport {
    private let context: ModelContext
    /// Nil for the whole library.
    private let stackID: UUID?
    private let now: Date
    private let calendar: Calendar
    private let start: Date

    private var days: [String: DayStatistics] = [:]
    private var stacks: [UUID: StackStatistics] = [:]
    private var appSeconds = 0.0
    private var good = 0
    private var again = 0
    private var reviewSeconds = 0.0
    private var practice = PracticeStatistics()

    static func make(
        in context: ModelContext, stackID: UUID?, rangeDays: Int, now: Date, calendar: Calendar, liveAppUsage: AppUsageInterval?
    ) throws -> LibraryStatistics {
        var report = LibraryStatisticsReport(context: context, stackID: stackID, rangeDays: rangeDays, now: now, calendar: calendar)
        return try report.read(liveAppUsage)
    }

    private init(context: ModelContext, stackID: UUID?, rangeDays: Int, now: Date, calendar: Calendar) {
        self.context = context
        self.stackID = stackID
        self.now = now
        self.calendar = calendar
        let dates = (0..<min(max(rangeDays, 1), 366)).compactMap { back in
            // Where the clocks skip midnight a day starts at 01:00: every day has its own start.
            calendar.date(byAdding: .day, value: -back, to: now).map(calendar.startOfDay)
        }
        start = dates.last ?? calendar.startOfDay(for: now)
        for date in dates {
            let key = key(of: date)
            days[key] = DayStatistics(date: date, dayKey: key)
        }
    }

    private func key(of date: Date) -> String { CalendarTools.dayKey(for: date, calendar: calendar) }

    private mutating func read(_ liveAppUsage: AppUsageInterval?) throws -> LibraryStatistics {
        let allStacks = try context.fetch(FetchDescriptor<VocabularyStack>()), known = Set(allStacks.map(\.id))
        for stack in allStacks where stackID == nil || stack.id == stackID {
            stacks[stack.id] = StackStatistics(id: stack.id, name: stack.displayName)
        }
        let cards = try readCards(), stackOfCard = count(cards)
        if stackID == nil { try readAppUse(liveAppUsage) }

        let (start, now) = (start, now)
        let events = try context.fetch(FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.timestamp >= start && $0.timestamp <= now }))
        try readReviews(events, known: known, stackOfCard: stackOfCard)
        try readPractice(stackOfCard)
        countLearned(cards, events: events)
        return result()
    }

    // MARK: Words

    private func readCards() throws -> [VocabularyCard] {
        var descriptor = FetchDescriptor<VocabularyCard>()
        if let stackID { descriptor.predicate = #Predicate { $0.stack?.id == stackID } }
        descriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
        return try context.fetch(descriptor)
    }

    /// Returns the stack of every word.
    private mutating func count(_ cards: [VocabularyCard]) -> [UUID: UUID] {
        var stackOfCard: [UUID: UUID] = [:]
        for card in cards {
            guard let id = card.stack?.id else { continue }
            stackOfCard[card.id] = id
            stacks[id]?.saved += 1
            guard let state = card.learningState, state.lifecycle == .learned else { continue }
            stacks[id]?.learned += 1
            if state.snapshot.isFullyMastered { stacks[id]?.mastered += 1 }
        }
        return stackOfCard
    }

    private mutating func countLearned(_ cards: [VocabularyCard], events: [ReviewEvent]) {
        let learned = CardLifecycle.learned.rawValue
        let changes = Dictionary(grouping: events, by: \.cardID).mapValues { events in
            events.sorted { $0.timestamp < $1.timestamp }.map {
                LearnedHistory.Change(date: $0.timestamp, before: $0.beforeLifecycleRaw == learned, after: $0.afterLifecycleRaw == learned)
            }
        }
        let histories = cards.compactMap { card -> LearnedHistory? in
            let isLearned = card.learningState?.lifecycle == .learned, changes = changes[card.id] ?? []
            guard card.stack != nil, isLearned || changes.contains(where: { $0.before || $0.after }) else { return nil }
            return LearnedHistory(isLearned: isLearned, since: card.learningState?.learnedAnchor, created: card.createdAt, changes: changes)
        }
        let sorted = days.values.sorted { $0.date < $1.date }
        let ends = sorted.map { CalendarTools.nextMidnight(after: $0.date, calendar: calendar) }
        for (day, count) in zip(sorted, LearnedHistory.counts(of: histories, ends: ends)) { days[day.dayKey]?.learned = count }
    }

    // MARK: Time and answers

    private mutating func readAppUse(_ live: AppUsageInterval?) throws {
        var used = try context.fetch(FetchDescriptor<AppUsageRecord>()).map { (dayKey: $0.dayKey, seconds: max(0, $0.seconds)) }
        if let live, min(live.end, now) > live.start {
            used += AppUsageDaySplitter.split(from: live.start, to: min(live.end, now), calendar: calendar).map { ($0.dayKey, $0.seconds) }
        }
        for (dayKey, seconds) in used where days[dayKey] != nil {
            appSeconds += seconds
            days[dayKey]?.appSeconds += seconds
        }
    }

    private mutating func readReviews(_ events: [ReviewEvent], known: Set<UUID>, stackOfCard: [UUID: UUID]) throws {
        var descriptor = FetchDescriptor<ReviewSession>()
        // Not the queues: they are many times larger than the rest.
        descriptor.propertiesToFetch = [\.id, \.stackID, \.startedAt, \.activeSeconds]
        let sessions = try context.fetch(descriptor)
        let stackOfSession = Dictionary(sessions.map { ($0.id, $0.stackID) }, uniquingKeysWith: { first, _ in first })

        var stackOfAnswers: [UUID: UUID] = [:]
        for event in events {
            // A stack merged or deleted later no longer exists: its answers count where the word lives now.
            let id = stackOfSession[event.sessionID].flatMap { known.contains($0) ? $0 : nil } ?? stackOfCard[event.cardID]
            stackOfAnswers[event.sessionID] = id
            if stackID == nil || id == stackID { add(event, to: id) }
        }
        for session in sessions where session.startedAt >= start && session.startedAt <= now {
            // The time goes to the same stack as the answers given in it.
            guard let id = known.contains(session.stackID) ? session.stackID : stackOfAnswers[session.id] else { continue }
            stacks[id]?.activeSessionSeconds += session.activeSeconds
        }
    }

    private mutating func add(_ event: ReviewEvent, to id: UUID?) {
        let isGood = event.grade == .good, day = key(of: event.timestamp)
        let seconds = (event.frontSeconds ?? 0) + (event.backSeconds ?? 0)
        reviewSeconds += seconds
        days[day]?.reviewSeconds += seconds
        if isGood {
            good += 1
            days[day]?.good += 1
        } else {
            again += 1
            days[day]?.again += 1
        }
        guard let id else { return }
        stacks[id]?.reviews += 1
        stacks[id]?.good += isGood ? 1 : 0
        stacks[id]?.reviewSeconds += seconds
    }

    /// Practice belongs to the stack its word is in now.
    private mutating func readPractice(_ stackOfCard: [UUID: UUID]) throws {
        let (start, now) = (start, now)
        let answers = try context.fetch(FetchDescriptor<PracticeAnswer>(predicate: #Predicate { $0.timestamp >= start && $0.timestamp <= now }))
        for answer in answers where stackOfCard[answer.cardID] != nil {
            practice.add(answer)
            days[key(of: answer.timestamp)]?.practiceSeconds += answer.seconds
        }
    }

    private func result() -> LibraryStatistics {
        let stacks = stacks.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return LibraryStatistics(
            days: days.values.sorted { $0.date < $1.date }, stacks: stacks,
            totalAppSeconds: appSeconds, totalReviewSeconds: reviewSeconds, totalReviews: good + again, totalGood: good, totalAgain: again,
            saved: stacks.reduce(0) { $0 + $1.saved }, learned: stacks.reduce(0) { $0 + $1.learned }, mastered: stacks.reduce(0) { $0 + $1.mastered },
            practice: practice
        )
    }
}
