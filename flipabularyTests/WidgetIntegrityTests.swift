import XCTest
import SwiftData
@testable import flipabulary

/// Widgets must keep rendering sensible content after the words or stacks they point at disappear.
@MainActor
final class WidgetIntegrityTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    func testWordSetSkipsDeletedCardsAndKeepsManualOrder() async throws {
        let stack = harness.makeStack()
        let first = harness.makeCard(word: "first", stack: stack)
        let gone = harness.makeCard(word: "gone", stack: stack)
        let last = harness.makeCard(word: "last", stack: stack)
        let set = WidgetWordSet(name: "Set", cardIDs: [last.id, gone.id, first.id, last.id])
        harness.preferences.preferences.widgetWordSets = [set]
        harness.preferences.preferences.widgetDefaults.wordSetID = set.id
        try harness.save()

        XCTAssertNoThrow(try harness.library.deleteCard(gone).get())
        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
        let projected = try XCTUnwrap(snapshot.wordSet(id: set.id))
        XCTAssertEqual(projected.cards.map(\.word), ["last", "first"], "deleted and repeated IDs are skipped, manual order is kept")
        XCTAssertEqual(projected.savedCount, 2)
        XCTAssertEqual(snapshot.projectedCards(stackID: nil, wordSetID: set.id, sort: .manual).map(\.word), ["last", "first"])
        XCTAssertEqual(snapshot.defaultWordSetID, set.id)
    }

    func testDeletingAStackWithItsCardsEmptiesWordSetsAndRepointsDefaults() async throws {
        let home = harness.makeStack()
        let doomed = harness.makeStack(name: "Doomed", isDefault: false)
        let kept = harness.makeCard(word: "kept", stack: home)
        let lost = harness.makeCard(word: "lost", stack: doomed)
        let set = WidgetWordSet(name: "Mixed", cardIDs: [lost.id, kept.id])
        harness.preferences.preferences.widgetWordSets = [set]
        harness.preferences.preferences.selectedStackID = doomed.id
        harness.preferences.preferences.widgetDefaults.stackID = doomed.id
        try harness.save()

        XCTAssertNoThrow(try harness.library.deleteStack(doomed, mode: .deleteCards).get())
        XCTAssertEqual(harness.preferences.preferences.selectedStackID, home.id)
        XCTAssertEqual(harness.preferences.preferences.widgetDefaults.stackID, home.id)

        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
        XCTAssertEqual(snapshot.stacks.map(\.id), [home.id])
        XCTAssertEqual(snapshot.wordSet(id: set.id)?.cards.map(\.word), ["kept"])
        XCTAssertTrue(snapshot.missingRequestedStack(doomed.id))
        XCTAssertEqual(snapshot.resolvedStackID(doomed.id), home.id, "a widget configured for the removed stack falls back to the default")
    }

    func testMovingCardsToDefaultKeepsThemInWordSets() async throws {
        let home = harness.makeStack()
        let other = harness.makeStack(name: "Other", isDefault: false)
        let moved = harness.makeCard(word: "moved", stack: other)
        let set = WidgetWordSet(name: "Set", cardIDs: [moved.id])
        harness.preferences.preferences.widgetWordSets = [set]
        try harness.save()

        XCTAssertNoThrow(try harness.library.deleteStack(other, mode: .moveCardsToDefault).get())
        XCTAssertEqual(moved.stack?.id, home.id)
        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
        XCTAssertEqual(snapshot.wordSet(id: set.id)?.cards.map(\.word), ["moved"])
        XCTAssertEqual(snapshot.stack(id: home.id)?.savedCount, 1)
    }

    func testRemovedWordSetFallsBackToDefaultThenFirstNonEmptySet() async throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "word", stack: stack)
        let empty = WidgetWordSet(name: "Empty", cardIDs: [])
        let filled = WidgetWordSet(name: "Filled", cardIDs: [card.id])
        harness.preferences.preferences.widgetWordSets = [empty, filled]
        try harness.save()
        harness.maintenance.publishSnapshot()

        let published1 = await harness.publishedSnapshot()
        var snapshot = try XCTUnwrap(published1)
        let removed = UUID()
        XCTAssertTrue(snapshot.missingRequestedWordSet(removed))
        XCTAssertFalse(snapshot.missingRequestedWordSet(nil))
        XCTAssertEqual(snapshot.resolvedWordSetID(removed), filled.id)
        XCTAssertEqual(snapshot.resolvedWordSetID(empty.id), empty.id, "an existing empty set is still honored")

        harness.preferences.preferences.widgetDefaults.wordSetID = empty.id
        harness.maintenance.publishSnapshot()
        let published2 = await harness.publishedSnapshot()
        snapshot = try XCTUnwrap(published2)
        XCTAssertEqual(snapshot.resolvedWordSetID(removed), empty.id, "the app default wins over the first non-empty set")

        harness.preferences.preferences.widgetDefaults.wordSetID = removed
        harness.maintenance.publishSnapshot()
        let published3 = await harness.publishedSnapshot()
        snapshot = try XCTUnwrap(published3)
        XCTAssertNil(snapshot.defaultWordSetID, "a default pointing at a removed set is dropped")
    }

    func testDeepLinksRoundTripAndRejectForeignOrMalformedURLs() throws {
        let id = UUID()
        XCTAssertEqual(AppDestination.parse(AppLinks.words(stackID: id)), .words(stackID: id))
        XCTAssertEqual(AppDestination.parse(AppLinks.words(stackID: nil)), .words(stackID: nil))
        XCTAssertEqual(AppDestination.parse(AppLinks.review(stackID: id)), .review(stackID: id))
        XCTAssertEqual(AppDestination.parse(AppLinks.card(id: id)), .card(id: id))
        XCTAssertEqual(AppDestination.parse(URL(string: "flipabulary://card?id=not-a-uuid")!), .words(stackID: nil))
        XCTAssertEqual(AppDestination.parse(URL(string: "flipabulary://review?stack=bad")!), .review(stackID: nil))
        XCTAssertEqual(AppDestination.parse(URL(string: "flipabulary://settings")!), .settings)
        XCTAssertNil(AppDestination.parse(URL(string: "https://words?stack=\(id.uuidString)")!))
        XCTAssertNil(AppDestination.parse(URL(string: "flipabulary://unknown")!))
    }
}
