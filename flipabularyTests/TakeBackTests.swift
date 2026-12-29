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
            throw NotStarted()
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
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id), [card.id])

        XCTAssertTrue(harness.review.undoLastAnswer(in: session))
        XCTAssertEqual(session.status, .active)
        XCTAssertNil(session.endedAt)
        XCTAssertEqual(card.snapshot.lifecycle, .new)
        XCTAssertEqual(card.learningState?.totalGrades, 0)
        XCTAssertTrue(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).isEmpty)
        XCTAssertEqual(harness.review.grade(session, grade: .again, allowUnrevealed: true), .waiting(nextRetryAt: harness.clock.now.addingTimeInterval(60)))
        XCTAssertTrue(harness.review.undoLastAnswer(in: session), "from the waiting screen as well")
    }

    func testUndoDoesNotOverwriteAChangeMadeAfterTheAnswer() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "new", stack: stack)
        try harness.save()
        let session = try start(stack)
        _ = harness.review.grade(session, grade: .good, allowUnrevealed: true)
        _ = harness.library.setLadder(cardID: card.id, done: 6)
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
        card.learningState?.repeatCount = 3
        XCTAssertFalse(harness.library.canRestoreProgress(cardID: card.id))
    }

    func testMovingAWordOnItsLadder() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "half", stack: stack, lifecycle: .learning, repeatCount: 5, nextDueAt: harness.clock.now.addingTimeInterval(500))
        card.learningState?.stepIndex = 4
        try harness.save()
        let before = card.snapshot, now = harness.clock.now
        let rules = stack.effectiveRules(global: harness.library.preferences.preferences.rules)
        let count = RepeatLadder(rules: rules).count
        func move(_ done: Int) -> RepeatLadder {
            guard case .success = harness.library.setLadder(cardID: card.id, done: done) else { return RepeatLadder() }
            return RepeatLadder(rules: rules, snapshot: card.snapshot)
        }
        for done in 0...count where done != 4 {
            XCTAssertEqual(move(done).done, done)
            XCTAssertEqual(card.snapshot.isFullyMastered, done == count)
            XCTAssertEqual(card.snapshot.lifecycle, done < rules.steps.count ? .learning : .learned)
            XCTAssertEqual(card.snapshot.repeatCount, done + 1)
            if done < count { XCTAssertGreaterThan(try XCTUnwrap(card.snapshot.nextDueAt), now) } else { XCTAssertNil(card.snapshot.nextDueAt) }
        }
        XCTAssertEqual(move(6).currentText, RepeatLadder(rules: rules).text(6))
        XCTAssertEqual(card.snapshot.nextDueAt, now.addingTimeInterval(rules.steps[6]), "the interval runs from now")
        // Back where it was: with its old date.
        _ = move(4)
        XCTAssertEqual(card.snapshot, before)

        // An answer afterwards goes on from the new place.
        _ = move(1)
        harness.clock.advance(by: rules.steps[1])
        let next = LearningEngine.grade(card.snapshot, grade: .good, rules: rules, at: harness.clock.now, calendar: harness.calendar).after
        XCTAssertEqual(RepeatLadder(rules: rules, snapshot: next).done, 2)
        XCTAssertEqual(next.repeatCount, 3)
    }

    func testALearnedWordThatWentDownAndUpItsLadderCanBeReturned() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "half", stack: stack)
        try harness.save()
        let count = RepeatLadder(rules: stack.effectiveRules(global: harness.library.preferences.preferences.rules)).count
        // Learned by answers: there is no mark to take back.
        _ = harness.library.setLadder(cardID: card.id, done: count)
        harness.library.progressBeforeMark = [:]
        _ = harness.library.setLadder(cardID: card.id, done: count - 1)
        _ = harness.library.setLadder(cardID: card.id, done: count)
        XCTAssertTrue(card.snapshot.isFullyMastered)
        XCTAssertFalse(harness.library.canRestoreProgress(cardID: card.id), "the learner is asked about starting over")
        _ = harness.library.setFullyLearned(cardID: card.id, mastered: false)
        XCTAssertFalse(card.snapshot.isFullyMastered)
    }

    /// Three days are three days in every stack, whatever number the interval has there.
    func testAWordThatChangesItsStackKeepsItsInterval() throws {
        _ = harness.makeStack()
        let long = harness.makeStack(name: "long", isDefault: false), short = harness.makeStack(name: "short", isDefault: false)
        long.steps = [60, 600, 3_600, 86_400]
        short.steps = [600, 86_400]
        let edited = harness.makeCard(word: "edited", stack: long, lifecycle: .learning, repeatCount: 4)
        let merged = harness.makeCard(word: "merged", stack: long, lifecycle: .learning, repeatCount: 4)
        let left = harness.makeCard(word: "left", stack: short, lifecycle: .learning, repeatCount: 2)
        for card in [edited, merged] { card.learningState?.stepIndex = 3 }
        left.learningState?.stepIndex = 1
        try harness.save()

        var draft = CardDraft(card: edited)
        draft.stackID = short.id
        _ = try harness.library.saveCard(draft: draft, existing: edited).get()
        XCTAssertEqual(edited.learningState?.stepIndex, 1)
        draft.stackID = long.id
        _ = try harness.library.saveCard(draft: draft, existing: edited).get()
        XCTAssertEqual(edited.learningState?.stepIndex, 3)

        let result = try harness.library.mergeStacks([long.id, short.id], named: "both", deleteOriginals: true).get().stack
        XCTAssertEqual(result.steps, LearningRules.defaultSteps)
        let expected = LearningEngine.stepIndex(3, from: [60, 600, 3_600, 86_400], to: result.steps)
        for card in [edited, merged, left] { XCTAssertEqual(card.learningState?.stepIndex, expected, card.word) }

        // The stack is deleted and its words go to "My words".
        let home = try XCTUnwrap(harness.library.defaultStack())
        home.steps = [86_400, 172_800]
        _ = try harness.library.deleteStack(result, mode: .moveCardsToDefault).get()
        XCTAssertEqual(merged.learningState?.stepIndex, 0)
    }

    /// A word that waits one minute comes to steps that begin with a day: that day is not skipped.
    func testAShorterIntervalThanAllNewOnesBecomesTheFirst() throws {
        let short = harness.makeStack(), long = harness.makeStack(name: "long", isDefault: false)
        short.steps = [60, 600]
        long.steps = [86_400, 604_800]
        let card = harness.makeCard(word: "moved", stack: short, lifecycle: .learning, repeatCount: 1)
        let now = harness.clock.now
        card.learningState?.nextDueAt = now.addingTimeInterval(60)
        try harness.save()
        var draft = CardDraft(card: card)
        draft.stackID = long.id
        _ = try harness.library.saveCard(draft: draft, existing: card).get()
        XCTAssertEqual(card.learningState?.stepIndex, 0)
        XCTAssertEqual(card.learningState?.nextDueAt, now.addingTimeInterval(86_400))

        // An interval that is there keeps its date.
        _ = try harness.library.saveSteps([60, 86_400], for: long).get()
        XCTAssertEqual(card.learningState?.stepIndex, 1)
        XCTAssertEqual(card.learningState?.nextDueAt, now.addingTimeInterval(86_400))
    }

    func testANewWordCanBeMovedAndBroughtBack() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "new", stack: stack)
        try harness.save()
        let before = card.snapshot
        _ = harness.library.setLadder(cardID: card.id, done: 3)
        XCTAssertEqual(card.snapshot.lifecycle, .learning)
        _ = harness.library.setLadder(cardID: card.id, done: 0)
        XCTAssertEqual(card.snapshot, before, "new again")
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
        let first = UnsavedWord(id: UUID(), cardID: nil, opened: CardDraft(), draft: draft, date: Date(timeIntervalSince1970: 1))
        let second = UnsavedWord(id: UUID(), cardID: cardID, opened: CardDraft(), draft: CardDraft(), date: Date(timeIntervalSince1970: 2))
        store.save(first)
        store.save(second)
        XCTAssertNil(store.latest, "both editors are still open")
        XCTAssertNil(store.take(cardID: nil), "a second window does not get the text of the first")

        let next = DraftStore(defaults: defaults)
        XCTAssertEqual(next.latest, second)
        XCTAssertEqual(next.take(cardID: nil), first)
        next.detach(second.id)
        XCTAssertNil(next.latest?.cardID)
        next.remove(second.id)
        XCTAssertEqual(DraftStore(defaults: defaults).latest, first)
    }

    func testTwoWindowsKeepTheirOwnNewWord() throws {
        let suite = "flipabulary.tests.drafts.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DraftStore(defaults: defaults)
        let words = ["one", "two"].map { word -> UnsavedWord in
            var draft = CardDraft()
            draft.word = word
            return UnsavedWord(id: UUID(), cardID: nil, opened: CardDraft(), draft: draft, date: Date())
        }
        words.forEach(store.save)
        let next = DraftStore(defaults: defaults)
        let taken = [next.take(cardID: nil), next.take(cardID: nil)].compactMap { $0?.draft.word }
        XCTAssertEqual(Set(taken), ["one", "two"])
    }

    func testUndoAfterTheStepsWereChangedGoesBackToTheSameInterval() throws {
        let stack = harness.makeStack()
        _ = harness.library.saveSteps([60, 300, 600, 1800], for: stack)
        let card = harness.makeCard(word: "w", stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-1))
        card.learningState?.stepIndex = 1
        try harness.save()
        let session = try start(stack)
        _ = harness.review.grade(session, grade: .again, allowUnrevealed: true)
        _ = harness.library.saveSteps([60, 120, 300, 600, 1800], for: stack)
        XCTAssertTrue(harness.review.undoLastAnswer(in: session))
        XCTAssertEqual(card.learningState?.stepIndex, 2, "five minutes are the third step now")
        XCTAssertEqual(session.config?.rules.steps.count, 5)
    }

    func testUndoOfGoodAlsoWorksAfterAStepWasAdded() throws {
        let stack = harness.makeStack()
        _ = harness.library.saveSteps([60, 300, 600, 1800], for: stack)
        let card = harness.makeCard(word: "w", stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-1))
        card.learningState?.stepIndex = 1
        try harness.save()
        let session = try start(stack)
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        _ = harness.library.saveSteps([60, 120, 300, 600, 1800], for: stack)
        XCTAssertTrue(harness.review.undoLastAnswer(in: session))
        XCTAssertEqual(card.learningState?.stepIndex, 2)
        XCTAssertEqual(card.learningState?.repeatCount, 1)
    }

    func testMarkingTwiceKeepsTheProgressToGoBackTo() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "half", stack: stack, lifecycle: .learning, repeatCount: 5, nextDueAt: harness.clock.now)
        try harness.save()
        let before = card.snapshot
        _ = harness.library.setFullyLearned(cardID: card.id, mastered: true)
        _ = harness.library.setFullyLearned(cardID: card.id, mastered: true)
        _ = harness.library.setFullyLearned(cardID: card.id, mastered: false)
        XCTAssertEqual(card.snapshot, before)
        _ = harness.library.setFullyLearned(cardID: card.id, mastered: false)
        XCTAssertEqual(card.snapshot, before, "a late answer to an old question resets nothing")
    }

    /// The word that waits after "Again" keeps the date of the steps that count now.
    func testUndoAfterNewStepsKeepsTheNewDates() throws {
        let stack = harness.makeStack()
        let first = harness.makeCard(word: "a", stack: stack), second = harness.makeCard(word: "b", stack: stack)
        try harness.save()
        let session = try start(stack)
        let current = try XCTUnwrap(harness.review.currentCard(for: session)), other = current.id == first.id ? second : first
        XCTAssertEqual(harness.review.grade(session, grade: .again, allowUnrevealed: true), .advanced)
        guard case .waiting = harness.review.grade(session, grade: .good, allowUnrevealed: true) else { return XCTFail("one word waits") }
        _ = try harness.library.saveSteps([86_400, 604_800], for: stack).get()

        XCTAssertTrue(harness.review.undoLastAnswer(in: session))
        XCTAssertEqual(harness.review.currentCard(for: session)?.id, other.id)
        XCTAssertEqual(session.queue().presentations.first(where: \.isRetry)?.availableAt, current.snapshot.nextDueAt)
        harness.clock.advance(by: 3_600)
        guard case .waiting(let next) = harness.review.grade(session, grade: .good, allowUnrevealed: true) else { return XCTFail("too early") }
        XCTAssertEqual(next, current.snapshot.nextDueAt)
    }
}
