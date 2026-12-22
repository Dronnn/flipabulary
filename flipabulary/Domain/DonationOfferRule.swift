import Foundation

/// When the one and only offer to support the app may be shown. Plain values, like `RatingRequestRule`.
enum DonationOfferRule {
    static let minimumLearnedWords = 20

    /// The request to rate the app comes first, on an earlier day.
    static func shouldOffer(
        learnedWords: Int,
        hasPaid: Bool,
        lastOffer: Date?,
        lastRatingRequest: Date?,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        guard learnedWords >= minimumLearnedWords, !hasPaid, lastOffer == nil, let lastRatingRequest else { return false }
        return calendar.startOfDay(for: lastRatingRequest) < calendar.startOfDay(for: now)
    }
}
