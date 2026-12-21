import Foundation
import SwiftData

extension LibraryService {
    /// Learned words, counted the way statistics count them, stopping at `limit`.
    func learnedWordCount(limit: Int = RatingRequestRule.minimumLearnedWords) async -> Int {
        guard limit > 0 else { return 0 }
        let container = modelContext.container
        return await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            let learned = CardLifecycle.learned.rawValue
            var descriptor = FetchDescriptor<VocabularyCard>(
                predicate: #Predicate { $0.stack != nil && $0.learningState?.lifecycleRaw == learned }
            )
            descriptor.fetchLimit = limit
            descriptor.propertiesToFetch = [\.id]
            return min((try? context.fetch(descriptor).count) ?? 0, limit)
        }.value
    }

    /// Different calendar days with at least one answer, stopping at `limit`. It reads at most one answer
    /// per day, so a large history does not load the whole table.
    func reviewedDayCount(
        limit: Int = RatingRequestRule.minimumDays,
        calendar: Calendar
    ) async -> Int {
        guard limit > 0 else { return 0 }
        let container = modelContext.container
        return await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            var days = Set<String>()
            var before: Date?
            while days.count < limit {
                var descriptor: FetchDescriptor<ReviewEvent>
                if let before {
                    let cutoff = before
                    descriptor = FetchDescriptor<ReviewEvent>(
                        predicate: #Predicate { $0.timestamp < cutoff },
                        sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
                    )
                } else {
                    descriptor = FetchDescriptor<ReviewEvent>(
                        sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
                    )
                }
                descriptor.fetchLimit = 1
                descriptor.propertiesToFetch = [\.timestamp]
                guard let events = try? context.fetch(descriptor), let event = events.first else { break }
                let timestamp = event.timestamp
                days.insert(CalendarTools.dayKey(for: timestamp, calendar: calendar))
                before = calendar.startOfDay(for: timestamp)
            }
            return days.count
        }.value
    }
}
