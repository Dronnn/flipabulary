import Foundation
import SwiftData

extension LibraryService {
    /// Learned words, counted the way statistics count them, stopping at `limit`.
    func learnedWordCount(limit: Int = RatingRequestRule.minimumLearnedWords) async -> Int {
        let container = modelContext.container
        return await Task.detached(priority: .utility) {
            let learned = CardLifecycle.learned.rawValue
            let words = FetchDescriptor<VocabularyCard>(
                predicate: #Predicate { $0.stack != nil && $0.learningState?.lifecycleRaw == learned }
            )
            return min((try? ModelContext(container).fetchCount(words)) ?? 0, limit)
        }.value
    }

    /// Different calendar days with at least one answer, stopping at `limit`. It reads at most one answer
    /// per day, so a large history does not load the whole table.
    func reviewedDayCount(limit: Int = RatingRequestRule.minimumDays, calendar: Calendar) async -> Int {
        let container = modelContext.container
        return await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            var count = 0
            var before = Date.distantFuture
            while count < limit {
                let end = before
                var latest = FetchDescriptor<ReviewEvent>(
                    predicate: #Predicate { $0.timestamp < end },
                    sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
                )
                latest.fetchLimit = 1
                guard let answer = try? context.fetch(latest).first else { break }
                count += 1
                before = calendar.startOfDay(for: answer.timestamp)
            }
            return count
        }.value
    }
}
