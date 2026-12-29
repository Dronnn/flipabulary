import Foundation
import SwiftData

extension LibraryService {
    func wordStatistics(cardID: UUID, now: Date, calendar: Calendar) async -> WordStatistics? {
        let container = modelContext.container
        let globalRules = preferences.preferences.rules
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            let targetID = cardID
            var cardDescriptor = FetchDescriptor<VocabularyCard>(predicate: #Predicate { $0.id == targetID })
            cardDescriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
            guard let card = try? context.fetch(cardDescriptor).first else { return nil }

            // Without its answers a word would look as if it was never learned.
            guard let events = try? context.fetch(FetchDescriptor<ReviewEvent>(
                predicate: #Predicate { $0.cardID == targetID }, sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
            )), let practiceAnswers = try? context.fetch(FetchDescriptor<PracticeAnswer>(predicate: #Predicate { $0.cardID == targetID }))
            else { return nil }

            var good = 0
            var again = 0
            var front = 0.0
            var back = 0.0
            var timedGrades = 0
            for event in events {
                switch event.grade {
                case .good: good += 1
                case .again: again += 1
                }
                let item = WordReviewHistoryItem(event)
                front += item.frontSeconds
                back += item.backSeconds
                if item.frontSeconds + item.backSeconds > 0 { timedGrades += 1 }
            }

            var practice = PracticeStatistics()
            practiceAnswers.forEach { practice.add($0) }

            let state = card.learningState
            let rules = card.stack?.effectiveRules(global: globalRules) ?? globalRules
            let mastered = state?.snapshot.isFullyMastered ?? false
            let automaticDifficult = events.prefix(5).filter { $0.grade == .again }.count >= 2
            return WordStatistics(
                cardID: card.id,
                word: card.word,
                translation: card.translation,
                lifecycle: state?.lifecycle ?? .new,
                totalGrades: events.count,
                timedGrades: timedGrades,
                goodCount: good,
                againCount: again,
                frontSeconds: front,
                backSeconds: back,
                lastReviewedAt: events.first?.timestamp,
                nextDueAt: state?.nextDueAt,
                isFullyMastered: mastered,
                isDifficult: card.difficultOverride ?? automaticDifficult,
                history: events.prefix(12).map(WordReviewHistoryItem.init),
                practice: practice,
                ladder: RepeatLadder(rules: rules, snapshot: state?.snapshot ?? .fresh)
            )
        }.value
    }

    /// One page of a word's answers, newest first. Equal timestamps keep a stable order.
    func answerHistory(cardID: UUID, offset: Int, limit: Int = 100) async -> [WordReviewHistoryItem] {
        guard limit > 0 else { return [] }
        let container = modelContext.container
        let start = max(0, offset)
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<ReviewEvent>(
                predicate: #Predicate { $0.cardID == cardID },
                sortBy: [
                    SortDescriptor(\.timestamp, order: .reverse),
                    SortDescriptor(\.id, order: .forward)
                ]
            )
            descriptor.fetchOffset = start
            descriptor.fetchLimit = limit
            return ((try? context.fetch(descriptor)) ?? []).map(WordReviewHistoryItem.init)
        }.value
    }

    /// One page of a word's answers in Practice, newest first.
    func practiceHistory(cardID: UUID, offset: Int, limit: Int = 100) async -> [PracticeHistoryItem] {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<PracticeAnswer>(
                predicate: #Predicate { $0.cardID == cardID },
                sortBy: [SortDescriptor(\.timestamp, order: .reverse), SortDescriptor(\.id)]
            )
            descriptor.fetchOffset = max(0, offset)
            descriptor.fetchLimit = max(1, limit)
            return ((try? context.fetch(descriptor)) ?? []).map {
                PracticeHistoryItem(id: $0.id, date: $0.timestamp, mode: $0.mode, result: $0.result, isRepeat: $0.isRepeat)
            }
        }.value
    }

    /// Throws when the library cannot be read: zeros would look like lost answers.
    func libraryStatistics(
        stackID: UUID?, rangeDays: Int, now: Date, calendar: Calendar, liveAppUsage: AppUsageInterval?
    ) async throws -> LibraryStatistics {
        let container = modelContext.container
        return try await Task.detached(priority: .userInitiated) {
            try LibraryStatisticsReport.make(
                in: ModelContext(container), stackID: stackID, rangeDays: rangeDays, now: now, calendar: calendar, liveAppUsage: liveAppUsage
            )
        }.value
    }
}

private extension WordReviewHistoryItem {
    init(_ event: ReviewEvent) {
        self.init(
            id: event.id, date: event.timestamp, grade: event.grade,
            frontSeconds: event.frontSeconds ?? 0, backSeconds: event.backSeconds ?? 0
        )
    }
}
