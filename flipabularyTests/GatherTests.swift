import XCTest
@testable import flipabulary

/// A new stack made of words out of other stacks: copied or moved, and taken back.
@MainActor
final class GatherTests: XCTestCase {
    private var harness: TestHarness!
    private var travel: VocabularyStack!
    private var kitchen: VocabularyStack!

    override func setUp() async throws {
        harness = try TestHarness()
        _ = harness.makeStack()
        travel = harness.makeStack(name: "Travel", isDefault: false)
        kitchen = harness.makeStack(name: "Kitchen", isDefault: false)
        (travel.wordLanguageCode, kitchen.wordLanguageCode) = ("en", "en")
        (travel.translationLanguageCode, kitchen.translationLanguageCode) = ("ru", "de")
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func word(_ word: String, in stack: VocabularyStack, step: Int = 0) -> VocabularyCard {
        let card = harness.makeCard(
            word: word, stack: stack, lifecycle: step == 0 ? .new : .learning, repeatCount: step, nextDueAt: step == 0 ? nil : harness.clock.now.addingTimeInterval(3_600)
        )
        card.learningState?.stepIndex = step
        card.sourceExample = "The \(word)."
        card.recording = Data([1, 2, 3])
        return card
    }

    private func gather(_ cards: [VocabularyCard], moves: Bool, line: UInt = #line) throws -> (GatheredStack, VocabularyStack) {
        try harness.save()
        guard case .success(let made) = harness.library.gather(cards.map(\.id), named: "For the test", moves: moves) else {
            XCTFail("not made", line: line)
            throw CancellationError()
        }
        return (made, try XCTUnwrap(harness.library.stack(id: made.stackID)))
    }

    func testCopiesBeginAnewAndTheOldWordsStay() throws {
        let ticket = word("ticket", in: travel, step: 2), spoon = word("spoon", in: kitchen)
        ticket.tags = harness.library.resolveTags(["B1"])
        let before = ticket.snapshot
        let (made, stack) = try gather([ticket, spoon], moves: false)
        XCTAssertEqual(made.count, 2)
        XCTAssertEqual(stack.cards.map(\.word).sorted(), ["spoon", "ticket"])
        XCTAssertTrue(stack.cards.allSatisfy { $0.snapshot.lifecycle == .new && $0.snapshot.repeatCount == 0 })
        let copy = try XCTUnwrap(stack.cards.first { $0.word == "ticket" })
        XCTAssertNotEqual(copy.id, ticket.id)
        XCTAssertEqual(copy.sourceExample, "The ticket.")
        XCTAssertEqual(copy.recording, Data([1, 2, 3]))
        XCTAssertEqual(copy.tags.map(\.name), ["B1"])
        XCTAssertEqual(ticket.stack?.id, travel.id)
        XCTAssertEqual(ticket.tags.map(\.name), ["B1"])
        XCTAssertEqual(ticket.snapshot, before)
        // Only what all stacks agree on.
        XCTAssertEqual(stack.wordLanguageCode, "en")
        XCTAssertNil(stack.translationLanguageCode)
    }

    func testMovedWordsKeepTheirProgressAndTheirPlaceInSets() throws {
        let ticket = word("ticket", in: travel, step: 2), bridge = word("bridge", in: travel)
        harness.preferences.preferences.widgetWordSets = [WidgetWordSet(id: UUID(), name: "Set", cardIDs: [ticket.id])]
        let due = ticket.snapshot.nextDueAt
        let (_, stack) = try gather([ticket], moves: true)
        XCTAssertEqual(stack.cards.map(\.id), [ticket.id])
        XCTAssertEqual(travel.cards.map(\.id), [bridge.id])
        XCTAssertEqual(ticket.snapshot.nextDueAt, due)
        XCTAssertEqual(ticket.snapshot.lifecycle, .learning)
        XCTAssertEqual(harness.preferences.preferences.widgetWordSets[0].cardIDs, [ticket.id])
    }

    func testAnEmptiedStackStays() throws {
        let ticket = word("ticket", in: travel)
        _ = try gather([ticket], moves: true)
        XCTAssertNotNil(harness.library.stack(id: travel.id))
        XCTAssertTrue(travel.cards.isEmpty)
    }

    func testARepeatedWordIsTakenOnce() throws {
        let first = word("knife", in: travel), second = word("Knife ", in: kitchen)
        let (made, stack) = try gather([first, second], moves: true)
        XCTAssertEqual(made.count, 1)
        XCTAssertEqual(stack.cards.map(\.id), [first.id])
        XCTAssertEqual(second.stack?.id, kitchen.id, "The other one stays where it is")
    }

    func testUndoOfACopyLeavesTheLibraryAsItWas() throws {
        let cards = [word("ticket", in: travel, step: 1), word("spoon", in: kitchen)]
        let (made, _) = try gather(cards, moves: false)
        guard case .success(let stayed) = harness.library.takeBack(made) else { return XCTFail() }
        XCTAssertEqual(stayed, 0)
        XCTAssertNil(harness.library.stack(id: made.stackID))
        XCTAssertEqual(Set(harness.library.cards().map(\.id)), Set(cards.map(\.id)))
    }

    func testUndoOfAMoveBringsEverythingBack() throws {
        travel.steps = [60, 7_200, 90_000]
        let ticket = word("ticket", in: travel, step: 2), spoon = word("spoon", in: kitchen, step: 1), bridge = word("bridge", in: travel)
        let before = [ticket, spoon].map(\.snapshot), changed = ticket.updatedAt
        let (made, _) = try gather([ticket, spoon], moves: true)
        guard case .success(let stayed) = harness.library.takeBack(made) else { return XCTFail() }
        XCTAssertEqual(stayed, 0)
        XCTAssertNil(harness.library.stack(id: made.stackID))
        XCTAssertEqual(Set(travel.cards.map(\.id)), [ticket.id, bridge.id])
        XCTAssertEqual(kitchen.cards.map(\.id), [spoon.id])
        XCTAssertEqual([ticket, spoon].map(\.snapshot), before)
        XCTAssertEqual(ticket.updatedAt, changed)
    }

    /// The steps of the old stack were changed while its word was away.
    func testUndoOfAMoveFindsTheIntervalInTheNewSteps() throws {
        travel.steps = [60, 7_200, 90_000]
        kitchen.steps = [60, 90_000]
        let ticket = word("ticket", in: travel, step: 2), spoon = word("spoon", in: kitchen, step: 1)
        let (made, _) = try gather([ticket, spoon], moves: true)
        _ = try harness.library.saveSteps([90_000, 604_800], for: travel).get()
        _ = try harness.library.saveSteps([60, 7_200, 90_000], for: kitchen).get()
        _ = try harness.library.takeBack(made).get()
        XCTAssertEqual(ticket.snapshot.stepIndex, 0)
        XCTAssertEqual(spoon.snapshot.stepIndex, 2)
    }

    func testUndoKeepsWhatWasChangedOrAdded() throws {
        let cards = [word("ticket", in: travel), word("spoon", in: kitchen)]
        let (made, stack) = try gather(cards, moves: false)
        let changed = try XCTUnwrap(stack.cards.first { $0.word == "ticket" })
        changed.updatedAt = harness.clock.now.addingTimeInterval(5)
        let own = word("bread", in: stack)
        try harness.save()
        guard case .success(let stayed) = harness.library.takeBack(made) else { return XCTFail() }
        XCTAssertEqual(stayed, 1)
        XCTAssertEqual(Set(harness.library.stack(id: made.stackID)?.cards.map(\.id) ?? []), [changed.id, own.id])
    }

    func testUndoAfterTheOldStackIsGoneLosesNoWord() throws {
        let ticket = word("ticket", in: travel)
        let (made, _) = try gather([ticket], moves: true)
        guard case .success = harness.library.deleteStack(travel, mode: .deleteCards) else { return XCTFail() }
        guard case .success(let stayed) = harness.library.takeBack(made) else { return XCTFail() }
        XCTAssertEqual(stayed, 1)
        XCTAssertEqual(harness.library.card(id: ticket.id)?.stack?.id, made.stackID)
    }

    func testATakenNameMakesNothing() throws {
        let ticket = word("ticket", in: travel)
        try harness.save()
        guard case .failure = harness.library.gather([ticket.id], named: "travel", moves: true) else { return XCTFail() }
        XCTAssertEqual(ticket.stack?.id, travel.id)
        XCTAssertEqual(harness.library.stacks().count, 3)
    }

    func testThousandsOfWordsMoveInOneStep() throws {
        let cards = (0..<3_000).map { harness.makeCard(word: "word \($0)", stack: travel) }
        try harness.save()
        let start = Date()
        let (made, stack) = try gather(cards, moves: true)
        XCTAssertEqual(stack.cards.count, 3_000)
        guard case .success = harness.library.takeBack(made) else { return XCTFail() }
        XCTAssertEqual(travel.cards.count, 3_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }

    func testStacksWithOneRhythmHandItOnAndNoWordChangesItsDay() throws {
        (travel.steps, kitchen.steps) = ([3_600, 86_400, 604_800], [3_600, 86_400, 604_800])
        let ticket = word("ticket", in: travel, step: 1), spoon = word("spoon", in: kitchen, step: 1)
        let due = [ticket.snapshot.nextDueAt, spoon.snapshot.nextDueAt]
        let (made, stack) = try gather([ticket, spoon], moves: true)
        XCTAssertEqual(stack.steps, travel.steps)
        XCTAssertEqual([ticket.snapshot.nextDueAt, spoon.snapshot.nextDueAt], due)
        harness.clock.now += 60
        XCTAssertEqual(try harness.library.takeBack(made).get(), 0)
        XCTAssertEqual([ticket.snapshot.nextDueAt, spoon.snapshot.nextDueAt], due)
    }

    func testNothingIsMovedOutOfALibraryThatCannotBeRead() throws {
        let ticket = word("ticket", in: travel)
        harness.maintenance.readOverride = { throw CocoaError(.fileReadUnknown) }
        guard case .failure = harness.library.gather([ticket.id], named: "New", moves: true) else { return XCTFail("moved") }
        harness.maintenance.readOverride = nil
        XCTAssertEqual(ticket.stack?.id, travel.id)
    }

    func testAStackWithWaitingWordsStaysAtTheUndo() throws {
        let (made, _) = try gather([word("ticket", in: travel)], moves: false)
        XCTAssertEqual(try harness.library.takeBack(made, keepsStack: true).get(), 0)
        XCTAssertEqual(harness.library.stack(id: made.stackID)?.cards.count, 0)
    }

    func testACopyThatWasPutIntoASetStaysAtTheUndo() throws {
        let ticket = word("ticket", in: travel), spoon = word("spoon", in: kitchen)
        let (made, stack) = try gather([ticket, spoon], moves: false)
        let copy = try XCTUnwrap(stack.cards.first { $0.word == "ticket" })
        harness.preferences.preferences.widgetWordSets = [WidgetWordSet(id: UUID(), name: "Set", cardIDs: [copy.id])]
        XCTAssertEqual(try harness.library.takeBack(made).get(), 1)
        XCTAssertEqual(harness.library.stack(id: made.stackID)?.cards.map(\.word), ["ticket"])
    }
}
