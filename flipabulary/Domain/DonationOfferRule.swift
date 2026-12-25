import Foundation

/// When the one and only offer to support the app may be shown. Plain values, like `RatingRequestRule`.
enum DonationOfferRule {
    static let minimumLearnedWords = 20
    static let minimumLockScreenDays = 7
    static let minimumLockScreenPeriod = 14

    /// The words on the Lock Screen have become a habit.
    static func usesLockScreen(_ usage: LockScreenUsage, now: Date, calendar: Calendar) -> Bool {
        guard usage.days >= minimumLockScreenDays, let since = usage.since,
              let day = calendar.date(byAdding: .day, value: minimumLockScreenPeriod, to: since) else { return false }
        return day <= now
    }

    /// The request to rate the app comes first, on an earlier day. Who only looks at the Lock Screen may never get one.
    static func shouldOffer(
        learnedWords: Int,
        usesLockScreen: Bool = false,
        hasPaid: Bool,
        lastOffer: Date?,
        lastRatingRequest: Date?,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        guard learnedWords >= minimumLearnedWords || usesLockScreen, !hasPaid, lastOffer == nil else { return false }
        guard let lastRatingRequest else { return usesLockScreen }
        return calendar.startOfDay(for: lastRatingRequest) < calendar.startOfDay(for: now)
    }
}
