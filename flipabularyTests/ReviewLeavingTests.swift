import SwiftData
import XCTest
@testable import flipabulary

/// Words that leave a running session, widget data after a review, and the "next review" date.
@MainActor
final class ReviewLeavingTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func dueCard(word: String, stack: VocabularyStack) -> VocabularyCard {
        harness.makeCard(word: word, stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-10))
    }

    private func startedSession(_ stack: VocabularyStack) throws -> ReviewSession {
        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id) else {
            throw XCTSkip("session did not start")
        }
        return try XCTUnwrap(harness.review.session(id: id))
    }

    func testWordsMovedOrDeletedDuringASessionAreAllPassedOver() throws {
        let stack = harness.makeStack(name: "A")
        let other = harness.makeStack(name: "B", isDefault: false)
        stack.shuffleOrder = false
        let cards = (0..<5).map { dueCard(word: "w\($0)", stack: stack) }
        try harness.save()
        let session = try startedSession(stack)
        let order = session.queue().presentations.compactMap { harness.library.card(id: $0.cardID) }
        XCTAssertEqual(order.count, cards.count)

        order[0].stack = other
        order[1].stack = other
        harness.context.delete(order[2])
        try harness.save()
        harness.review.repair(session)

        XCTAssertEqual(harness.review.currentCard(for: session)?.id, order[3].id)
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .advanced)
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertTrue(order[0].reviewEvents.isEmpty, "a moved word is not graded by its old stack")
    }

    func testAnswersReachTheWidgetWhenTheLearnerLeavesTheReview() async throws {
        let stack = harness.makeStack()
        for index in 0..<3 { _ = dueCard(word: "w\(index)", stack: stack) }
        try harness.save()
        harness.maintenance.publishSnapshot()
        let before = await harness.publishedSnapshot()
        XCTAssertEqual(before?.stacks.first?.dueCount, 3)

        let session = try startedSession(stack)
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .advanced)
        harness.review.pause(session)
        let after = await harness.publishedSnapshot()
        XCTAssertEqual(after?.stacks.first?.dueCount, 2)
    }

    func testNextDateIsMidnightWhenOnlyTodaysLimitHoldsNewWordsBack() throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        harness.makeCard(word: "later", stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(3 * 86_400))
        harness.makeCard(word: "new 1", stack: stack)
        harness.makeCard(word: "new 2", stack: stack)
        try harness.save()
        let session = try startedSession(stack)
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        harness.clock.advance(by: 60)
        let first = try XCTUnwrap(harness.library.cards().first { $0.snapshot.lastGradedAt != nil && $0.word != "later" })
        first.learningState?.nextDueAt = harness.clock.now.addingTimeInterval(5 * 86_400)
        try harness.save()

        guard case .empty(let next) = harness.review.requestReview(scopeID: stack.id) else { return XCTFail("nothing should be waiting") }
        XCTAssertEqual(next, testDate("2026-11-08T00:00:00Z"))

        stack.newCardsPerDay = 0
        try harness.save()
        XCTAssertEqual(
            harness.maintenance.nextDueDate(scopeID: stack.id)?.timeIntervalSince(harness.clock.now) ?? 0,
            3 * 86_400 - 60, accuracy: 1
        )
    }

    func testNextMidnightAfterADayThatStartsAtOne() {
        // Cairo moves the clock at midnight: 24 April 2026 starts at 01:00, 25 April at 00:00.
        let calendar = testCalendar(timeZone: "Africa/Cairo")
        let noon = calendar.date(from: DateComponents(year: 2026, month: 4, day: 24, hour: 12))!
        XCTAssertEqual(
            CalendarTools.nextMidnight(after: noon, calendar: calendar),
            calendar.date(from: DateComponents(year: 2026, month: 4, day: 25, hour: 0))
        )
    }
}
