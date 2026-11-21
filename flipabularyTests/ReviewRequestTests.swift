import XCTest
import SwiftData
@testable import flipabulary

/// Starting review from every entry point: All stacks, one stack, a single card, and recovery of a waiting session.
@MainActor
final class ReviewRequestTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func futureCard(_ word: String, stack: VocabularyStack, dueIn: TimeInterval) -> VocabularyCard {
        harness.makeCard(word: word, stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(dueIn))
    }

    func testAllStacksWithoutWorkReportsTheEarliestFutureDueDate() throws {
        let first = harness.makeStack(name: "A", newCardsPerDay: 0)
        let second = harness.makeStack(name: "B", isDefault: false, newCardsPerDay: 0)
        _ = futureCard("later", stack: first, dueIn: 7_200)
        _ = futureCard("sooner", stack: second, dueIn: 600)
        _ = harness.makeCard(word: "new but no quota", stack: second)
        try harness.save()

        guard case .empty(let next) = harness.review.requestReview(scopeID: nil) else {
            return XCTFail("Expected empty")
        }
        XCTAssertEqual(next, harness.clock.now.addingTimeInterval(600))
        XCTAssertTrue(harness.review.activeSessions().isEmpty)
    }

    func testAllStacksWithOneEligibleStackStartsItDirectly() throws {
        let idle = harness.makeStack(name: "Idle", newCardsPerDay: 0)
        let busy = harness.makeStack(name: "Busy", isDefault: false)
        _ = futureCard("idle", stack: idle, dueIn: 3_600)
        _ = harness.makeCard(word: "fresh", stack: busy)
        try harness.save()

        guard case .started(let id) = harness.review.requestReview(scopeID: nil) else {
            return XCTFail("Expected a started session")
        }
        XCTAssertEqual(harness.review.session(id: id)?.stackID, busy.id)
    }

    func testAllStacksWithSeveralEligibleStacksAsksForAScopeWithDueCounts() throws {
        let first = harness.makeStack(name: "A")
        let second = harness.makeStack(name: "B", isDefault: false, newCardsPerDay: 1)
        _ = harness.makeCard(word: "one", stack: first)
        _ = harness.makeCard(word: "two", stack: first)
        _ = harness.makeCard(word: "three", stack: second)
        _ = harness.makeCard(word: "four", stack: second)
        _ = harness.makeStack(name: "Empty", isDefault: false)
        try harness.save()

        guard case .needsScope(let stacks) = harness.review.requestReview(scopeID: nil) else {
            return XCTFail("Expected a scope picker")
        }
        let dueByID = Dictionary(uniqueKeysWithValues: stacks.map { ($0.id, $0.dueCount) })
        XCTAssertEqual(dueByID, [first.id: 2, second.id: 1], "the new-card quota caps the second stack and empty stacks are hidden")
        XCTAssertTrue(harness.review.activeSessions().isEmpty, "asking for a scope must not create a session")
    }

    func testUnknownStackAndMissingSingleCardFailWithoutCreatingSessions() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "gone", stack: stack)
        try harness.save()
        let cardID = card.id
        harness.context.delete(card)
        try harness.save()

        guard case .failure = harness.review.requestReview(scopeID: UUID()) else {
            return XCTFail("Expected failure for an unknown stack")
        }
        guard case .failure = harness.review.requestReview(scopeID: nil, singleCardID: cardID) else {
            return XCTFail("Expected failure for a deleted card")
        }
        XCTAssertTrue(harness.review.activeSessions().isEmpty)
    }

    func testSingleStackWithOnlyFutureWorkIsEmptyWithThatStacksNextDate() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let other = harness.makeStack(name: "Other", isDefault: false, newCardsPerDay: 0)
        _ = futureCard("mine", stack: stack, dueIn: 900)
        _ = futureCard("other", stack: other, dueIn: 60)
        try harness.save()

        guard case .empty(let next) = harness.review.requestReview(scopeID: stack.id) else {
            return XCTFail("Expected empty")
        }
        XCTAssertEqual(next, harness.clock.now.addingTimeInterval(900))
    }

    func testRepairPicksUpARetryThatBecameDueWhileTheSessionWaited() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "again", stack: stack)
        try harness.save()
        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id),
              let session = harness.review.session(id: id) else {
            return XCTFail("Expected a session")
        }
        XCTAssertTrue(harness.review.reveal(session))
        guard case .waiting(let retryAt) = harness.review.grade(session, grade: .again) else {
            return XCTFail("Expected to wait for the retry")
        }
        XCTAssertEqual(retryAt, harness.clock.now.addingTimeInterval(60))

        // Too early: repair keeps waiting.
        harness.review.repair(session)
        XCTAssertNil(session.currentPresentationID)
        XCTAssertEqual(session.status, .active)

        harness.clock.advance(by: 61)
        harness.review.repair(session)
        let presentation = try XCTUnwrap(session.currentPresentation())
        XCTAssertTrue(presentation.isRetry)
        XCTAssertEqual(presentation.cardID, card.id)
        XCTAssertFalse(session.revealed)
    }

    func testMasteredCardsAreNeverAdmittedButCanStillBeReviewedSingly() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let card = harness.makeCard(word: "mastered", stack: stack, lifecycle: .learned, repeatCount: 9, nextDueAt: nil)
        card.learningState?.reviewStageIndex = LearningEngine.decayMilestones.count
        try harness.save()
        XCTAssertTrue(card.snapshot.isFullyMastered)

        guard case .empty(let next) = harness.review.requestReview(scopeID: stack.id) else {
            return XCTFail("A mastered card is not due work")
        }
        XCTAssertNil(next)

        guard case .started(let id) = harness.review.requestReview(scopeID: nil, singleCardID: card.id),
              let session = harness.review.session(id: id) else {
            return XCTFail("Single-card practice should start")
        }
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertTrue(card.snapshot.isFullyMastered, "practice Good keeps mastery")
    }
}
