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
}
