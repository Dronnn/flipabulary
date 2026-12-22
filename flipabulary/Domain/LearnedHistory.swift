import Foundation

/// How many words were learned at the end of each day, word by word: a merged word counts once.
struct LearnedHistory {
    struct Change {
        let date: Date
        let before: Bool
        let after: Bool
    }

    let isLearned: Bool
    /// Since when, if it is known: marked by hand or imported, there is no answer that tells it.
    let since: Date?
    /// The word was not in the library before.
    let created: Date
    /// Answers of the period, the oldest first.
    let changes: [Change]

    func wasLearned(at end: Date) -> Bool {
        guard created < end else { return false }
        if isLearned, let since, since < end { return true }
        if let last = changes.last(where: { $0.date < end }) { return last.after }
        if let next = changes.first { return next.before }
        return isLearned && since == nil
    }

    /// - Parameter ends: the end of every day; the last one is today, which shows the words as they are now.
    static func counts(of words: [LearnedHistory], ends: [Date]) -> [Int] {
        ends.enumerated().map { index, end in
            words.reduce(0) { $0 + ((index == ends.count - 1 ? $1.isLearned : $1.wasLearned(at: end)) ? 1 : 0) }
        }
    }
}
