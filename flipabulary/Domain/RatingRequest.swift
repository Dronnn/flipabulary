import Foundation

/// When the App Store rating request may be shown. Plain values only, so the rule stays independent of
/// SwiftData, SwiftUI and StoreKit.
enum RatingRequestRule {
    static let minimumDays = 5
    static let minimumLearnedWords = 5
    static let cooldown: TimeInterval = 120 * 86_400

    static func shouldAsk(
        daysReviewed: Int,
        learnedWords: Int,
        lastRequestDate: Date?,
        lastRequestVersion: String?,
        currentVersion: String,
        now: Date
    ) -> Bool {
        guard daysReviewed >= minimumDays || learnedWords >= minimumLearnedWords else { return false }
        guard let lastRequestDate else { return true }
        guard let lastRequestVersion, isOlder(lastRequestVersion, than: currentVersion) else { return false }
        return now.timeIntervalSince(lastRequestDate) >= cooldown
    }

    /// Numeric parts compare as numbers, so 1.10 is newer than 1.9 and 1.6.0 equals 1.6.
    static func isOlder(_ version: String, than current: String) -> Bool {
        let lhs = parts(of: version)
        let rhs = parts(of: current)
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    private static func parts(of version: String) -> [Int] {
        version.split(separator: ".").map { part in
            Int(part.prefix { $0.isNumber }) ?? 0
        }
    }
}
