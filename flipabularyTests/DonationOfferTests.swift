import XCTest
@testable import flipabulary

/// The offer to support the app comes once, after the request to rate it, and never to those who paid.
@MainActor
final class DonationOfferTests: XCTestCase {
    private let now = testDate("2026-11-07T10:00:00Z")

    private func shouldOffer(
        words: Int = 20,
        hasPaid: Bool = false,
        lastOffer: Date? = nil,
        rated: Date? = testDate("2026-11-01T10:00:00Z")
    ) -> Bool {
        DonationOfferRule.shouldOffer(
            learnedWords: words, hasPaid: hasPaid, lastOffer: lastOffer, lastRatingRequest: rated,
            now: now, calendar: testCalendar()
        )
    }

    func testRuleTable() {
        XCTAssertTrue(shouldOffer())
        XCTAssertFalse(shouldOffer(words: 19), "19 learned words are not enough")
        XCTAssertFalse(shouldOffer(hasPaid: true), "nobody who paid is asked")
        XCTAssertFalse(shouldOffer(lastOffer: testDate("2020-01-01T10:00:00Z")), "only once, however long ago")
        XCTAssertFalse(shouldOffer(rated: nil), "the request to rate comes first")
        XCTAssertFalse(shouldOffer(rated: testDate("2026-11-07T01:00:00Z")), "not on the day of the request to rate")
        XCTAssertTrue(shouldOffer(rated: testDate("2026-11-06T22:00:00Z")), "the next day is another day")
    }

    func testTheOfferIsRemembered() throws {
        let suite = "donation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        PreferencesStore(defaults: defaults, reset: true).preferences.lastDonationOffer = now
        XCTAssertEqual(PreferencesStore(defaults: defaults).preferences.lastDonationOffer, now)
    }

    func testDeletingASetFreesTheWidgets() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        var preferences = harness.preferences.preferences
        let set = WidgetWordSet(name: "Trip", cardIDs: [UUID()])
        preferences.widgetWordSets = [set]
        preferences.widgetDefaults.wordSetID = set.id
        preferences.widgetDefaults.sort = .manual
        preferences.deleteWordSet(set.id)
        XCTAssertTrue(preferences.widgetWordSets.isEmpty)
        XCTAssertNil(preferences.widgetDefaults.wordSetID)
        XCTAssertEqual(preferences.widgetDefaults.sort, .dueFirst)
    }
}
