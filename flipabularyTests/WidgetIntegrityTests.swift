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

    func testAWidgetOfSomethingRemovedShowsTheDefaultAndSaysSo() async throws {
        let stack = harness.makeStack()
        let set = WidgetWordSet(name: "Set", cardIDs: [harness.makeCard(word: "word", stack: stack).id])
        harness.preferences.preferences.widgetWordSets = [set]
        harness.preferences.preferences.widgetDefaults.stackID = stack.id
        try harness.save()

        func entry(_ kind: WidgetSourceEntity.Kind, _ id: UUID, defaultSet: UUID?) async throws -> FlipWidgetEntry {
            harness.preferences.preferences.widgetDefaults.wordSetID = defaultSet
            harness.maintenance.publishSnapshot()
            let snapshot = await harness.publishedSnapshot()
            return WidgetData.makeEntry(date: harness.clock.now, snapshot: try XCTUnwrap(snapshot), source: WidgetSourceEntity(id: id.uuidString, name: "", kind: kind))
        }
        let removed = UUID()
        var shown = try await entry(.wordSet, set.id, defaultSet: nil)
        XCTAssertEqual(shown.wordSetID, set.id)
        XCTAssertFalse(shown.missingConfiguredWordSet)
        shown = try await entry(.wordSet, removed, defaultSet: set.id)
        XCTAssertEqual(shown.wordSetID, set.id)
        XCTAssertTrue(shown.missingConfiguredWordSet)
        shown = try await entry(.wordSet, removed, defaultSet: removed)
        XCTAssertNil(shown.wordSetID, "a default pointing at a removed set is dropped")
        XCTAssertNil(shown.stackID)
        XCTAssertTrue(shown.missingConfiguredWordSet)
        shown = try await entry(.stack, removed, defaultSet: set.id)
        XCTAssertEqual(shown.stackID, stack.id)
        XCTAssertNil(shown.wordSetID)
        XCTAssertTrue(shown.missingConfiguredStack)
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
