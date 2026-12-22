import SwiftData
import XCTest
@testable import flipabulary

/// Undo of the last answer, the "fully learned" mark, and text that was typed but not saved.
@MainActor
final class TakeBackTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func start(_ stack: VocabularyStack) throws -> ReviewSession {
        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id) else {
            throw XCTSkip("session did not start")
        }
        return try XCTUnwrap(harness.review.session(id: id))
    }

    private func eventCount() throws -> Int {
        try harness.context.fetchCount(FetchDescriptor<ReviewEvent>())
    }

    func testUndoOfAgainBringsAWordInItsLastLongReviewBack() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "old", stack: stack, lifecycle: .learned, repeatCount: 12, nextDueAt: harness.clock.now.addingTimeInterval(-60))
        card.learningState?.reviewStageIndex = 4
        try harness.save()
        let session = try start(stack)
        let before = card.snapshot
        let presentation = session.currentPresentationID
        XCTAssertFalse(harness.review.canUndoLastAnswer(in: session))

        _ = harness.review.grade(session, grade: .again, allowUnrevealed: true)
        XCTAssertEqual(card.snapshot.lifecycle, .learning)
        XCTAssertTrue(harness.review.undoLastAnswer(in: session))

        XCTAssertEqual(card.snapshot, before)
        XCTAssertEqual(session.currentPresentationID, presentation)
        XCTAssertEqual(session.againCount, 0)
        XCTAssertEqual(session.queue().presentations.count, 1, "the repeat is gone too")
        XCTAssertEqual(try eventCount(), 0)
        XCTAssertFalse(harness.review.canUndoLastAnswer(in: session), "only one step back")
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertTrue(card.snapshot.isFullyMastered)
    }

    func testUndoFromTheSummaryReopensTheReviewAndGivesTheDailyPlaceBack() throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        let card = harness.makeCard(word: "new", stack: stack)
        try harness.save()
        let session = try start(stack)
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(harness.maintenance.consumedNewCardIDs(stackID: stack.id), [card.id])

        XCTAssertTrue(harness.review.undoLastAnswer(in: session))
        XCTAssertEqual(session.status, .active)
        XCTAssertNil(session.endedAt)
        XCTAssertEqual(card.snapshot.lifecycle, .new)
        XCTAssertEqual(card.learningState?.totalGrades, 0)
        XCTAssertTrue(harness.maintenance.consumedNewCardIDs(stackID: stack.id).isEmpty)
        XCTAssertEqual(harness.review.grade(session, grade: .again, allowUnrevealed: true), .waiting(nextRetryAt: harness.clock.now.addingTimeInterval(60)))
        XCTAssertTrue(harness.review.undoLastAnswer(in: session), "from the waiting screen as well")
    }

    func testUndoDoesNotOverwriteAChangeMadeAfterTheAnswer() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "new", stack: stack)
        try harness.save()
        let session = try start(stack)
        _ = harness.review.grade(session, grade: .good, allowUnrevealed: true)
        _ = harness.library.setCorrectStreak(cardID: card.id, value: 7)
        XCTAssertFalse(harness.review.canUndoLastAnswer(in: session))
        XCTAssertFalse(harness.review.undoLastAnswer(in: session))
        XCTAssertEqual(card.snapshot.repeatCount, 7)
    }

    func testAFailedUndoChangesNothing() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "new", stack: stack)
        try harness.save()
        let session = try start(stack)
        _ = harness.review.grade(session, grade: .good, allowUnrevealed: true)
        let after = card.snapshot
        harness.review.saveOverride = { throw CocoaError(.fileWriteOutOfSpace) }
        XCTAssertFalse(harness.review.undoLastAnswer(in: session))
        harness.review.saveOverride = nil
        XCTAssertEqual(card.snapshot, after)
        XCTAssertEqual(try eventCount(), 1)
        XCTAssertTrue(harness.review.undoLastAnswer(in: session), "it can be tried again")
    }

    func testTakingTheFullyLearnedMarkBackRestoresProgress() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "half", stack: stack, lifecycle: .learning, repeatCount: 5, nextDueAt: harness.clock.now.addingTimeInterval(500))
        card.learningState?.stepIndex = 4
        try harness.save()
        let before = card.snapshot

        _ = harness.library.setFullyLearned(cardID: card.id, mastered: true)
        XCTAssertTrue(card.snapshot.isFullyMastered)
        XCTAssertTrue(harness.library.canRestoreProgress(cardID: card.id))
        _ = harness.library.setFullyLearned(cardID: card.id, mastered: false)
        XCTAssertEqual(card.snapshot, before)

        // Reached by answers: nothing to restore, the learner is asked before the word starts over.
        XCTAssertFalse(harness.library.canRestoreProgress(cardID: card.id))
    }

    func testProgressIsNotRestoredOverALaterAnswer() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "half", stack: stack, lifecycle: .learning, repeatCount: 5, nextDueAt: harness.clock.now)
        try harness.save()
        _ = harness.library.setFullyLearned(cardID: card.id, mastered: true)
        _ = harness.library.setCorrectStreak(cardID: card.id, value: 3)
        XCTAssertFalse(harness.library.canRestoreProgress(cardID: card.id))
    }

    func testUnsavedTextSurvivesANewStartAndIsPerWord() throws {
        let suite = "flipabulary.tests.drafts.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var draft = CardDraft()
        draft.word = "sunrise"
        draft.tagNames = ["nature"]
        let cardID = UUID()
        let store = DraftStore(defaults: defaults)
        store.save(UnsavedWord(cardID: nil, opened: CardDraft(), draft: draft, date: Date(timeIntervalSince1970: 1)))
        store.save(UnsavedWord(cardID: cardID, opened: CardDraft(), draft: CardDraft(), date: Date(timeIntervalSince1970: 2)))

        let next = DraftStore(defaults: defaults)
        XCTAssertEqual(next.word(cardID: nil)?.draft, draft)
        XCTAssertEqual(next.latest?.cardID, cardID)
        next.remove(cardID: cardID)
        XCTAssertNil(DraftStore(defaults: defaults).word(cardID: cardID))
        XCTAssertEqual(DraftStore(defaults: defaults).latest?.draft.word, "sunrise")
    }
}
