import XCTest
@testable import flipabulary

@MainActor
final class WidgetPublicationIntegrationTests: XCTestCase {
    /// Without the shared folder nothing is written, and that is no success.
    func testAMissingFolderIsAFailure() throws {
        let snapshot = LibraryProjection.widgetSnapshot(stacks: [], cards: [], records: [], preferences: AppPreferences(), now: Date(), calendar: .current)
        XCTAssertThrowsError(try WidgetSnapshotStore(fileURL: nil).save(snapshot))
    }

    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    func testCardChangesPublishSnapshotWithCountsAndProjection() async throws {
        let stack = harness.makeStack(newCardsPerDay: 10)
        harness.prefer(stack)
        harness.makeCard(word: "due-one", stack: stack, lifecycle: .learning, repeatCount: 2, nextDueAt: harness.clock.now.addingTimeInterval(-10))
        harness.makeCard(word: "due-two", stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-20))
        harness.makeCard(word: "new", stack: stack, lifecycle: .new, repeatCount: 0)
        try harness.save()

        harness.maintenance.publishSnapshot()
        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
        XCTAssertEqual(snapshot.schemaVersion, WidgetSnapshot.currentSchemaVersion)
        XCTAssertEqual(snapshot.stacks.count, 1)
        XCTAssertEqual(snapshot.stacks[0].savedCount, 3)
        XCTAssertEqual(snapshot.stacks[0].dueCount, 3)
        XCTAssertEqual(snapshot.stacks[0].cards.count, 3)
        XCTAssertEqual(snapshot.defaultStackID, stack.id)

        let entry = WidgetData.makeEntry(date: harness.clock.now, snapshot: snapshot)
        XCTAssertEqual(entry.summary.saved, 3)
        XCTAssertEqual(entry.summary.due, 3)
        XCTAssertFalse(entry.missingConfiguredStack)
    }

    func testAllStacksInWidgetSettingsMeansAllStacks() async throws {
        let stack = harness.makeStack()
        harness.makeCard(word: "a", stack: stack)
        try harness.save()
        harness.preferences.preferences.selectedStackID = stack.id
        harness.preferences.preferences.widgetDefaults.stackID = nil
        harness.maintenance.publishSnapshot()
        let published = await harness.publishedSnapshot()
        XCTAssertNil(try XCTUnwrap(published).defaultStackID)
    }

    func testWordSetsPublishAcrossStacksInManualOrder() async throws {
        let stackA = harness.makeStack(name: "A", newCardsPerDay: 0)
        let stackB = harness.makeStack(name: "B", isDefault: false, newCardsPerDay: 0)
        _ = harness.makeCard(word: "a1", stack: stackA)
        let b1 = harness.makeCard(word: "b1", stack: stackB)
        let a2 = harness.makeCard(word: "a2", stack: stackA)
        try harness.save()

        let set = WidgetWordSet(name: "Mix", cardIDs: [b1.id, a2.id])
        harness.preferences.preferences.widgetWordSets = [set]
        harness.preferences.preferences.widgetDefaults.wordSetID = set.id
        harness.preferences.preferences.widgetDefaults.sort = .manual
        harness.maintenance.publishSnapshot()

        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
        XCTAssertEqual(snapshot.wordSets.count, 1)
        XCTAssertEqual(snapshot.wordSets[0].name, "Mix")
        XCTAssertEqual(snapshot.wordSets[0].cards.map(\.word), ["b1", "a2"])
        XCTAssertEqual(snapshot.defaultWordSetID, set.id)

        let entry = WidgetData.makeEntry(
            date: harness.clock.now,
            snapshot: snapshot,
            sortOverride: .manual
        )
        XCTAssertEqual(entry.wordSetID, set.id)
        XCTAssertEqual(entry.scopeName, "Mix")
        XCTAssertEqual(entry.cards.map(\.word), ["b1", "a2"])
        XCTAssertFalse(entry.missingConfiguredWordSet)
    }

    func testRatingAndDeletionRepublishSnapshot() async throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        harness.prefer(stack)
        harness.makeCard(word: "first", stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-10))
        try harness.save()

        let session: ReviewSession
        switch harness.review.requestReview(scopeID: stack.id) {
        case .started(let id): session = try XCTUnwrap(harness.review.session(id: id))
        default:
            return XCTFail("Session should start")
        }
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)

        let published1 = await harness.publishedSnapshot()
        var snapshot = try XCTUnwrap(published1)
        XCTAssertEqual(snapshot.stacks[0].dueCount, 0)
        XCTAssertEqual(snapshot.stacks[0].cards[0].repeatCount, 2)

        let card = try XCTUnwrap(harness.library.cards().first)
        _ = harness.library.deleteCard(card)
        let published2 = await harness.publishedSnapshot()
        snapshot = try XCTUnwrap(published2)
        XCTAssertEqual(snapshot.stacks[0].cards.count, 0)
        XCTAssertEqual(snapshot.stacks[0].savedCount, 0)
    }

    func testSettingsChangePublishesDefaultScopeSortAndTranslations() async throws {
        let stack = harness.makeStack()
        harness.prefer(stack)
        harness.makeCard(word: "first", stack: stack)
        try harness.save()

        var prefs = harness.preferences.preferences
        prefs.widgetDefaults.sort = .alphabetical
        prefs.widgetDefaults.showTranslations = true
        prefs.widgetDefaults.stackID = stack.id
        harness.preferences.preferences = prefs
        harness.maintenance.publishSnapshot()

        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
        XCTAssertEqual(snapshot.defaultSort, .alphabetical)
        XCTAssertTrue(snapshot.defaultShowTranslations)
        XCTAssertEqual(snapshot.defaultStackID, stack.id)
    }

    func testIsolatedSnapshotStoreRoundTrip() throws {
        let snapshot = WidgetSnapshot.galleryPlaceholder
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("widget-roundtrip-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(fileURL: directory.appendingPathComponent("snapshot.json"))
        try store.save(snapshot)
        XCTAssertEqual(store.load()?.stacks.count, snapshot.stacks.count)
        XCTAssertEqual(store.load()?.schemaVersion, snapshot.schemaVersion)
    }

    func testRemovedScopeFallsBackInProjection() async throws {
        let stack = harness.makeStack()
        harness.prefer(stack)
        harness.makeCard(word: "first", stack: stack)
        try harness.save()
        harness.maintenance.publishSnapshot()
        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)

        let missing = WidgetSourceEntity(id: UUID().uuidString, name: "Gone", kind: .stack)
        let entry = WidgetData.makeEntry(
            date: harness.clock.now,
            snapshot: snapshot,
            source: missing
        )
        XCTAssertTrue(entry.missingConfiguredStack)
        XCTAssertEqual(entry.stackID, stack.id)
    }
}
