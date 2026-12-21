import XCTest
import SwiftData
@testable import flipabulary

@MainActor
final class RatingRequestTests: XCTestCase {
    private let now = testDate("2026-11-07T10:00:00Z")

    private func shouldAsk(
        days: Int,
        words: Int,
        daysSinceLast: Int? = nil,
        lastVersion: String? = nil,
        currentVersion: String = "1.6"
    ) -> Bool {
        RatingRequestRule.shouldAsk(
            daysReviewed: days,
            learnedWords: words,
            lastRequestDate: daysSinceLast.map { now.addingTimeInterval(-Double($0) * 86_400) },
            lastRequestVersion: lastVersion,
            currentVersion: currentVersion,
            now: now
        )
    }

    func testRuleTable() {
        XCTAssertFalse(shouldAsk(days: 4, words: 4), "4 days and 4 words are not enough")
        XCTAssertTrue(shouldAsk(days: 5, words: 0), "5 days are enough")
        XCTAssertTrue(shouldAsk(days: 0, words: 5), "5 learned words are enough")
        XCTAssertFalse(shouldAsk(days: 5, words: 5, daysSinceLast: 119, lastVersion: "1.5"), "119 days is too soon")
        XCTAssertTrue(shouldAsk(days: 5, words: 5, daysSinceLast: 120, lastVersion: "1.5"), "120 days from an older version is enough")
        XCTAssertFalse(shouldAsk(days: 5, words: 5, daysSinceLast: 120, lastVersion: "1.6"), "the same version is not older")
        XCTAssertFalse(shouldAsk(days: 5, words: 5, daysSinceLast: 120, lastVersion: "1.7"), "a newer version is not older")
        XCTAssertFalse(shouldAsk(days: 0, words: 5, daysSinceLast: 10, lastVersion: "1.5"), "a recent request blocks even with 5 words")
        XCTAssertTrue(shouldAsk(days: 0, words: 5, daysSinceLast: 120, lastVersion: "1.9", currentVersion: "1.10"), "versions compare as numbers")
        XCTAssertFalse(shouldAsk(days: 0, words: 5, daysSinceLast: 120, lastVersion: "1.6.0", currentVersion: "1.6"), "trailing zero is the same version")
    }

    func testCountingDistinctReviewDaysStopsAtFive() async throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "word", stack: stack)
        let calendar = testCalendar()

        harness.addEvent(to: card, grade: .good, at: testDate("2026-11-01T09:00:00Z"))
        harness.addEvent(to: card, grade: .again, at: testDate("2026-11-01T18:00:00Z"))
        harness.addEvent(to: card, grade: .good, at: testDate("2026-11-02T10:00:00Z"))
        harness.addEvent(to: card, grade: .good, at: testDate("2026-11-03T10:00:00Z"))
        harness.addEvent(to: card, grade: .good, at: testDate("2026-11-04T10:00:00Z"))
        try harness.save()
        let fourDays = await harness.library.reviewedDayCount(calendar: calendar)
        XCTAssertEqual(fourDays, 4)

        harness.addEvent(to: card, grade: .good, at: testDate("2026-11-05T10:00:00Z"))
        harness.addEvent(to: card, grade: .good, at: testDate("2026-11-06T10:00:00Z"))
        try harness.save()
        let cappedDays = await harness.library.reviewedDayCount(calendar: calendar)
        XCTAssertEqual(cappedDays, 5)
    }

    func testCountingLearnedWordsMatchesStatisticsAndStopsAtFive() async throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack()
        for index in 0..<4 {
            harness.makeCard(word: "learned \(index)", stack: stack, lifecycle: .learned, repeatCount: 9)
        }
        harness.makeCard(word: "learning", stack: stack, lifecycle: .learning, repeatCount: 1)
        harness.makeCard(word: "new", stack: stack)
        try harness.save()
        let fourWords = await harness.library.learnedWordCount()
        XCTAssertEqual(fourWords, 4)

        harness.makeCard(word: "learned 4", stack: stack, lifecycle: .learned, repeatCount: 9)
        harness.makeCard(word: "learned 5", stack: stack, lifecycle: .learned, repeatCount: 9)
        try harness.save()
        let cappedWords = await harness.library.learnedWordCount()
        XCTAssertEqual(cappedWords, 5)
    }

    func testLastRatingRequestRoundTripsInPreferences() throws {
        let suite = "rating.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults, reset: true)
        let recorded = RatingRequestRecord(date: now, version: "1.6")
        store.preferences.lastRatingRequest = recorded

        let reloaded = PreferencesStore(defaults: defaults)
        XCTAssertEqual(reloaded.preferences.lastRatingRequest, recorded)
    }
}
