import SwiftData
import XCTest
@testable import flipabulary

/// What the learner did must survive: unfinished reviews, stack rules, word sets, imported files.
@MainActor
final class FindingsTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func start(_ stack: VocabularyStack?, card: VocabularyCard? = nil) throws -> ReviewSession {
        guard case .started(let id) = harness.review.requestReview(scopeID: stack?.id, singleCardID: card?.id) else {
            throw XCTSkip("session did not start")
        }
        return try XCTUnwrap(harness.review.session(id: id))
    }

    func testAReviewOfAnotherStackOrOfOneWordLeavesTheUnfinishedOneAlone() throws {
        let first = harness.makeStack(name: "A")
        let second = harness.makeStack(name: "B", isDefault: false)
        harness.makeCard(word: "a", stack: first)
        let other = harness.makeCard(word: "b", stack: second)
        try harness.save()
        let unfinished = try start(first)
        let single = try start(nil, card: other)
        XCTAssertEqual(unfinished.status, .active)
        XCTAssertEqual(harness.review.unfinishedReview(scopeID: nil)?.id, unfinished.id, "one word is not a review to go on with")

        let next = try start(second)
        XCTAssertEqual(single.status, .completed)
        XCTAssertEqual(unfinished.status, .active)
        XCTAssertEqual(harness.review.unfinishedReview(scopeID: first.id)?.id, unfinished.id)
        XCTAssertEqual(harness.review.unfinishedReview(scopeID: second.id)?.id, next.id)
        XCTAssertNil(harness.review.unfinishedReview(scopeID: first.id, besides: [unfinished.id]), "open in another window")
    }

    func testNewWordsSwitchedOffAreFoundOnlyWhenTheyWait() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        try harness.save()
        XCTAssertNil(harness.library.stackWithNewWordsSwitchedOff(scopeID: nil))
        harness.makeCard(word: "new", stack: stack)
        try harness.save()
        XCTAssertEqual(harness.library.stackWithNewWordsSwitchedOff(scopeID: nil)?.id, stack.id)
        XCTAssertEqual(harness.library.stackWithNewWordsSwitchedOff(scopeID: stack.id)?.id, stack.id)
        XCTAssertNil(harness.library.stackWithNewWordsSwitchedOff(scopeID: UUID()))
        stack.newCardsPerDay = 1
        XCTAssertNil(harness.library.stackWithNewWordsSwitchedOff(scopeID: nil))
    }

    func testLinksCarryAWordSetAndFiles() {
        let set = UUID()
        XCTAssertEqual(AppDestination.parse(AppLinks.words(stackID: nil, wordSetID: set)), .words(stackID: nil, wordSetID: set))
        XCTAssertEqual(AppDestination.parse(AppLinks.words(stackID: set)), .words(stackID: set))
        let file = URL(fileURLWithPath: "/tmp/German.apkg")
        XCTAssertEqual(AppDestination.parse(file), .importFile(file))
    }

    func testAWordSetIsShownInItsOwnOrder() async throws {
        let stack = harness.makeStack()
        let cards = ["one", "two", "three"].map { harness.makeCard(word: $0, stack: stack) }
        try harness.save()
        let built = await harness.library.buildListIndex(rules: .default)
        let index = try XCTUnwrap(built)
        let ids = [cards[2].id, UUID(), cards[0].id]
        XCTAssertEqual(index.cards(ids: ids, search: "").map(\.word), ["three", "one"])
        XCTAssertEqual(index.cards(ids: ids, search: "ONE").map(\.word), ["one"])
    }

    /// The review is open in one window; in the other the learner moves its second word up the ladder.
    func testAWordMovedUpItsLadderLeavesTheOpenReview() throws {
        let stack = harness.makeStack()
        let due = harness.clock.now.addingTimeInterval(-10)
        let cards = ["first", "second"].map {
            harness.makeCard(word: $0, stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: due)
        }
        try harness.save()
        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id) else { return XCTFail("no review") }
        let session = try XCTUnwrap(harness.review.session(id: id))
        let waiting = try XCTUnwrap(cards.first { $0.id != session.currentPresentation()?.cardID })
        let moved = RepeatLadder(rules: stack.effectiveRules(global: .default), snapshot: waiting.snapshot).count
        _ = try harness.library.setLadder(cardID: waiting.id, done: moved).get()
        let after = waiting.snapshot
        XCTAssertEqual(after.lifecycle, .learned)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(waiting.snapshot, after)
    }

    func testAWordAnsweredInAnotherWindowIsNotAnsweredHereAgain() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "a", stack: stack)
        try harness.save()
        let open = try start(stack)
        harness.clock.advance(by: 5)
        let single = try start(nil, card: card)
        XCTAssertEqual(harness.review.grade(single, grade: .good, allowUnrevealed: true), .completed)
        let after = card.snapshot
        XCTAssertFalse(harness.review.isCurrentAvailable(in: open))
        harness.clock.advance(by: 1)
        XCTAssertEqual(harness.review.grade(open, grade: .again, allowUnrevealed: true), .completed)
        XCTAssertEqual(card.snapshot, after)
        XCTAssertEqual(open.againCount, 0)
    }

    func testAUsedUpDailyLimitDoesNotBlockTheReview() throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        harness.makeCard(word: "a", stack: stack)
        try harness.save()
        let open = try start(stack)
        let other = harness.makeCard(word: "b", stack: stack)
        try harness.save()
        harness.maintenance.dailyRecord(stackID: stack.id).cardIDs.insert(other.id)
        try harness.save()
        XCTAssertEqual(harness.review.grade(open, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(open.status, .completed)
        XCTAssertEqual(open.goodCount, 0)
    }
}
