import Foundation
import SwiftData

/// The database counts, the words themselves are not read.
extension ModelContext {
    func wordCount(in stackID: UUID) throws -> Int {
        try fetchCount(FetchDescriptor<VocabularyCard>(predicate: #Predicate { $0.stack?.id == stackID }))
    }

    func learnedCount(in stackID: UUID) throws -> Int {
        let learned = CardLifecycle.learned.rawValue
        return try fetchCount(FetchDescriptor<CardLearningState>(
            predicate: #Predicate { $0.card?.stack?.id == stackID && $0.lifecycleRaw == learned }
        ))
    }

    func newCount(in stackID: UUID) throws -> Int {
        let learning = CardLifecycle.learning.rawValue, learned = CardLifecycle.learned.rawValue
        let started = try fetchCount(FetchDescriptor<CardLearningState>(predicate: #Predicate { state in
            state.card?.stack?.id == stackID && (state.lifecycleRaw == learning || state.lifecycleRaw == learned)
        }))
        return try wordCount(in: stackID) - started
    }

    /// Words that come back by now, without the new ones.
    func dueCount(in stackID: UUID, at now: Date) throws -> Int {
        let learning = CardLifecycle.learning.rawValue, learned = CardLifecycle.learned.rawValue
        return try fetchCount(FetchDescriptor<CardLearningState>(predicate: #Predicate { state in
            if state.card?.stack?.id == stackID, state.lifecycleRaw == learning || state.lifecycleRaw == learned {
                if let date = state.nextDueAt { date <= now } else { state.lifecycleRaw == learning }
            } else {
                false
            }
        }))
    }

    /// When the next word comes back.
    func nextDueDate(in stackID: UUID, after moment: Date = .distantPast) throws -> Date? {
        let new = CardLifecycle.new.rawValue
        var next = FetchDescriptor<CardLearningState>(
            predicate: #Predicate { state in
                if state.card?.stack?.id == stackID, state.lifecycleRaw != new {
                    if let due = state.nextDueAt { due > moment } else { false }
                } else {
                    false
                }
            },
            sortBy: [SortDescriptor(\.nextDueAt)]
        )
        next.fetchLimit = 1
        return try fetch(next).first?.nextDueAt
    }

    /// The last five answers, the newest first, of every word that was missed twice or more. Only such a word can be
    /// difficult, and reading the whole history takes most of the time in a large library.
    func recentGrades() throws -> [UUID: [CardHistoryItem]] {
        let again = ReviewGrade.again.rawValue
        var mistakes = FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.gradeRaw == again })
        mistakes.propertiesToFetch = [\.cardID]
        let missed = try fetch(mistakes).reduce(into: [:]) { $0[$1.cardID, default: 0] += 1 }.filter { $0.value > 1 }.map(\.key)
        guard !missed.isEmpty else { return [:] }
        return try fetch(FetchDescriptor<ReviewEvent>(
            predicate: #Predicate { missed.contains($0.cardID) }, sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )).reduce(into: [:]) { recent, event in
            guard recent[event.cardID, default: []].count < 5 else { return }
            recent[event.cardID, default: []].append(CardHistoryItem(grade: event.grade, timestamp: event.timestamp))
        }
    }

    /// Answers in reviews on the day of `now`, by word.
    func answersToday(_ now: Date, calendar: Calendar) throws -> [String: Int] {
        let start = calendar.startOfDay(for: now)
        return try fetch(FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.timestamp >= start && $0.timestamp <= now }))
            .reduce(into: [:]) { $0[$1.cardID.uuidString, default: 0] += 1 }
    }

    /// Answers in reviews on each of the last days that has any.
    func answers(onLast days: Int, until now: Date, calendar: Calendar) throws -> [String: Int] {
        try (0..<days).reduce(into: [:]) { answers, back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: now), let day = calendar.dateInterval(of: .day, for: date) else { return }
            let (start, end) = (day.start, day.end)
            let count = try fetchCount(FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end }))
            if count > 0 { answers[CalendarTools.dayKey(for: date, calendar: calendar)] = count }
        }
    }
}
