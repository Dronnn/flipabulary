import XCTest
import SwiftData
@testable import flipabulary

@MainActor
final class ReviewIntegrationTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func dueCard(
        word: String,
        stack: VocabularyStack,
        count: Int = 1,
        createdAt: Date? = nil
    ) -> VocabularyCard {
        harness.makeCard(
            word: word,
            stack: stack,
            lifecycle: .learning,
            repeatCount: count,
            nextDueAt: harness.clock.now.addingTimeInterval(-10),
            createdAt: createdAt
        )
    }

    func testSingleCardReviewIgnoresDailyNewQuota() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let card = harness.makeCard(word: "single", stack: stack)
        try harness.save()

        guard case .started(let id) = harness.review.requestReview(scopeID: nil, singleCardID: card.id) else {
            return XCTFail("Expected a single-card review")
        }
        let session = try XCTUnwrap(harness.review.session(id: id))
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(session.goodCount, 1)
        XCTAssertEqual(harness.review.totalReviewed(session), 1)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 1)
        XCTAssertEqual(card.learningState?.repeatCount, 1)
    }

    func testTimedReviewRecordsFrontAndBackSeconds() throws {
        let stack = harness.makeStack()
        let card = dueCard(word: "timed", stack: stack)
        let session = try start(stack)

        harness.clock.advance(by: 2)
        XCTAssertTrue(harness.review.reveal(session))
        harness.clock.advance(by: 3)
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)

        let cardID = card.id
        let events = try harness.context.fetch(
            FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.cardID == cardID })
        )
        let event = try XCTUnwrap(events.first)
        XCTAssertEqual(event.frontSeconds ?? 0, 2, accuracy: 0.01)
        XCTAssertEqual(event.backSeconds ?? 0, 3, accuracy: 0.01)
    }

    func testManualMasteryCompletesEveryMilestoneAndCanBeUndone() throws {
        let stack = harness.makeStack()
        let card = dueCard(word: "mastered", stack: stack)

        guard case .success = harness.library.setFullyLearned(cardID: card.id, mastered: true) else {
            return XCTFail("Expected mastery update")
        }
        var state = try XCTUnwrap(card.learningState)
        XCTAssertEqual(state.lifecycle, .learned)
        XCTAssertEqual(state.appliedMilestones.count, LearningEngine.decayMilestones.count)
        XCTAssertNil(state.nextDueAt)

        guard case .success = harness.library.setFullyLearned(cardID: card.id, mastered: false) else {
            return XCTFail("Expected mastery undo")
        }
        state = try XCTUnwrap(card.learningState)
        XCTAssertEqual(state.lifecycle, .learning)
        XCTAssertTrue(state.appliedMilestones.isEmpty)
        XCTAssertNotNil(state.nextDueAt)
    }


    func testStackDirectionIsCapturedBySession() throws {
        let stack = harness.makeStack(translationFirst: false)
        stack.presentationMode = .backFirst
        try harness.save()
        _ = dueCard(word: "direction", stack: stack)

        let session = try start(stack)
        XCTAssertEqual(session.config?.effectivePresentationMode, .backFirst)
        let presentation = try XCTUnwrap(session.currentPresentation())
        XCTAssertEqual(presentation.translationFirst, true)
    }

    func testMixedDirectionCapturesAConcreteSidePerPresentation() throws {
        let stack = harness.makeStack(translationFirst: false)
        stack.presentationMode = .mixed
        try harness.save()
        _ = dueCard(word: "mixed", stack: stack)

        let session = try start(stack)
        XCTAssertEqual(session.config?.effectivePresentationMode, .mixed)
        let presentation = try XCTUnwrap(session.currentPresentation())
        XCTAssertNotNil(presentation.translationFirst)
    }

    private func start(_ stack: VocabularyStack) throws -> ReviewSession {
        switch harness.review.requestReview(scopeID: stack.id) {
        case .started(let id):
            return try XCTUnwrap(harness.review.session(id: id))
        case .failure(let message):
            XCTFail(message); throw NSError(domain: "test", code: 1)
        case .empty, .needsScope:
            XCTFail("Expected a session")
            throw NSError(domain: "test", code: 2)
        }
    }

    // MARK: IT-02

    func testStartRevealAndGradePersistOneConsistentTransaction() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let first = dueCard(word: "first", stack: stack, createdAt: harness.clock.now.addingTimeInterval(-200))
        _ = dueCard(word: "second", stack: stack, createdAt: harness.clock.now.addingTimeInterval(-100))
        try harness.save()

        let session = try start(stack)
        XCTAssertEqual(session.queue().admittedCardIDs.count, 2)
        XCTAssertEqual(Set(session.queue().presentations.map(\.cardID)).count, 2)
        XCTAssertEqual(session.config?.rules.correctThreshold, 9)

        let beforeCount = first.learningState?.repeatCount
        let eventsBefore = try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(first.learningState?.repeatCount, beforeCount)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, eventsBefore)
        XCTAssertTrue(session.revealed)

        guard let presentation = session.currentPresentation() else { return XCTFail("Missing presentation") }
        let result = harness.review.grade(session, grade: .good)
        XCTAssertEqual(result, .advanced)
        XCTAssertEqual(first.learningState?.repeatCount, 2)
        XCTAssertEqual(session.goodCount, 1)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 1)
        XCTAssertFalse(session.revealed)
        XCTAssertTrue(session.committedPresentationIDs.contains(presentation.id))

        // Replaying the same presentation ID must not grade twice.
        session.currentPresentationID = presentation.id
        session.revealed = true
        session.showingBack = true
        XCTAssertEqual(harness.review.grade(session, grade: .good), .duplicate)
        XCTAssertEqual(first.learningState?.repeatCount, 2)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 1)
        XCTAssertEqual(session.goodCount, 1)
    }

    func testRatingRequiresReveal() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        try harness.save()
        let session = try start(stack)
        if case .failure = harness.review.grade(session, grade: .good) {
            // Expected.
        } else {
            XCTFail("Expected a reveal guard")
        }
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 0)
    }

    func testDueLearnedReviewDecaysOnceAndGoodSchedulesThreeDays() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let card = harness.makeCard(word: "decay", stack: stack, lifecycle: .learned, repeatCount: 9, nextDueAt: harness.clock.now.addingTimeInterval(86400))
        try harness.save()
        harness.clock.advance(by: 86400)
        let session = try start(stack)
        XCTAssertEqual(harness.review.currentCard(for: session)?.id, card.id)
        XCTAssertEqual(card.snapshot.lifecycle, .learned)
        XCTAssertEqual(card.snapshot.repeatCount, 8)
        harness.maintenance.refresh()
        XCTAssertEqual(card.snapshot.repeatCount, 8)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(card.snapshot.reviewStageIndex, 1)
        XCTAssertEqual(card.snapshot.repeatCount, 9)
        XCTAssertEqual(card.snapshot.nextDueAt, harness.clock.now.addingTimeInterval(86400 * 3))
    }


    func testCustomStackIntervalsActuallyControlGoodAndAgain() throws {
        let stack = harness.makeStack(steps: [120, 900])
        let card = harness.makeCard(word: "custom", stack: stack)
        var session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(card.snapshot.nextDueAt, harness.clock.now.addingTimeInterval(120))
        harness.clock.advance(by: 120)
        session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(card.snapshot.nextDueAt, harness.clock.now.addingTimeInterval(900))
        harness.clock.advance(by: 900)
        session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .again), .waiting(nextRetryAt: harness.clock.now.addingTimeInterval(120)))
        XCTAssertEqual(card.snapshot.repeatCount, 0)
        XCTAssertEqual(card.snapshot.stepIndex, 0)
        XCTAssertEqual(card.snapshot.nextDueAt, harness.clock.now.addingTimeInterval(120))
    }


    func testSwipeRatingFromFrontDoesNotRequireReveal() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let card = dueCard(word: "front", stack: stack)
        try harness.save()
        let session = try start(stack)

        XCTAssertFalse(session.revealed)
        XCTAssertFalse(session.showingBack)
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(card.learningState?.repeatCount, 2)
        XCTAssertEqual(session.goodCount, 1)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 1)
    }

    func testPersistenceFailureLeavesAnswerUnapplied() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let card = dueCard(word: "first", stack: stack)
        try harness.save()
        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        let originalCount = card.learningState?.repeatCount
        let originalLifecycle = card.learningState?.lifecycle

        harness.review.saveOverride = { throw NSError(domain: "test", code: 99, userInfo: [NSLocalizedDescriptionKey: "simulated failure"]) }
        let result = harness.review.grade(session, grade: .good)
        guard case .failure = result else { return XCTFail("Expected failure") }
        harness.review.saveOverride = nil

        let events = try harness.context.fetch(FetchDescriptor<ReviewEvent>())
        XCTAssertTrue(events.isEmpty)
        let fetched = try XCTUnwrap(harness.library.card(id: card.id))
        XCTAssertEqual(fetched.learningState?.repeatCount, originalCount)
        XCTAssertEqual(fetched.learningState?.lifecycle, originalLifecycle)
    }

    func testTimeAwayDoesNotCountWhenThePauseCouldNotBeSaved() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        try harness.save()
        let session = try start(stack)
        harness.clock.advance(by: 10)
        harness.review.saveOverride = { throw CocoaError(.fileWriteOutOfSpace) }
        harness.review.pause(session)
        harness.review.saveOverride = nil
        harness.clock.advance(by: 3_600)
        harness.review.resume(session)
        harness.clock.advance(by: 5)
        harness.review.pause(session)
        XCTAssertEqual(session.activeSeconds, 15, accuracy: 0.5)

        // Still no room when it is opened again, and an answer cannot be saved either.
        harness.review.resume(session)
        harness.clock.advance(by: 10)
        harness.review.saveOverride = { throw CocoaError(.fileWriteOutOfSpace) }
        harness.review.pause(session)
        harness.clock.advance(by: 60)
        harness.review.pause(session)
        harness.clock.advance(by: 3_600)
        harness.review.resume(session)
        harness.clock.advance(by: 5)
        XCTAssertFalse(harness.review.reveal(session))
        harness.review.saveOverride = nil
        harness.review.pause(session)
        XCTAssertEqual(session.activeSeconds, 30, accuracy: 0.5)
        XCTAssertEqual((session.currentFrontSeconds ?? 0) + (session.currentBackSeconds ?? 0), 30, accuracy: 0.5)
    }

    /// A stack that cannot be read right now is not a deleted one.
    func testAReviewOutlivesALibraryThatCannotBeRead() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let card = dueCard(word: "first", stack: stack)
        try harness.save()
        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        let before = card.snapshot, current = session.currentPresentationID

        harness.library.readOverride = { throw CocoaError(.fileReadUnknown) }
        guard case .failure = harness.review.grade(session, grade: .good) else { return XCTFail("Expected failure") }
        harness.review.repair(session)
        XCTAssertEqual(session.status, .active)
        XCTAssertEqual(session.currentPresentationID, current)
        XCTAssertEqual(card.snapshot, before)

        harness.library.readOverride = nil
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
    }

    /// A day that cannot be read is not a day without new words.
    func testTheDailyLimitOutlivesALibraryThatCannotBeRead() throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        harness.makeCard(word: "first", stack: stack)
        harness.makeCard(word: "second", stack: stack)
        try harness.save()
        let session = try start(stack)
        harness.maintenance.readOverride = { throw CocoaError(.fileReadUnknown) }
        guard case .failure = harness.review.grade(session, grade: .good, allowUnrevealed: true) else { return XCTFail("Expected failure") }
        guard case .failure = harness.review.requestReview(scopeID: stack.id) else { return XCTFail("Expected failure") }
        XCTAssertEqual(session.status, .active)
        harness.maintenance.readOverride = nil
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 1)
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<DailyAdmissionRecord>()), 1)
    }

    /// A new review that could not be saved replaces nothing.
    func testTheLastAnswerCanBeTakenBackWhenANewReviewCouldNotStart() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        _ = dueCard(word: "second", stack: stack)
        try harness.save()
        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .advanced)

        harness.review.saveOverride = { throw CocoaError(.fileWriteOutOfSpace) }
        guard case .failure = harness.review.requestReview(scopeID: stack.id) else { return XCTFail("Expected failure") }
        harness.review.saveOverride = nil
        XCTAssertEqual(session.status, .active)
        XCTAssertTrue(harness.review.canUndoLastAnswer(in: session))
        XCTAssertTrue(harness.review.undoLastAnswer(in: session))
    }

    func testDailyNewQuotaAcrossSessionsAndNoConsumptionOnRevealOrAbandon() throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        harness.makeCard(word: "new-one", stack: stack)
        harness.makeCard(word: "new-two", stack: stack)
        try harness.save()

        let session = try start(stack)
        XCTAssertEqual(session.queue().admittedCardIDs.count, 1)
        let newCard = try XCTUnwrap(harness.review.currentCard(for: session))
        XCTAssertTrue(harness.review.reveal(session))

        // Abandoning/revealing does not consume the quota yet.
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 0)
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 1)
        XCTAssertEqual(newCard.learningState?.lifecycle, .learning)

        switch harness.review.requestReview(scopeID: stack.id) {
        case .empty:
            break
        default:
            XCTFail("The daily new-card quota should stop a second new card")
        }
    }

    func testOpeningSessionDoesNotConsumeNewQuota() throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        harness.makeCard(word: "new-one", stack: stack)
        try harness.save()
        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 0)
        XCTAssertTrue(harness.review.endSession(session))
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 0)
    }

    func testAgainSchedulesBoundedRetries() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "retry", stack: stack, count: 1)
        try harness.save()
        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))

        guard case .waiting = harness.review.grade(session, grade: .again) else {
            return XCTFail("Expected waiting for the first retry")
        }
        XCTAssertNil(session.currentPresentationID)
        XCTAssertEqual(session.queue().retryCounts.values.reduce(0, +), 1)

        for retry in 1...3 {
            harness.clock.advance(by: 61)
            XCTAssertTrue(harness.review.advanceIfPossible(session))
            XCTAssertTrue(harness.review.reveal(session))
            let result = harness.review.grade(session, grade: .again)
            if retry < 3 {
                guard case .waiting = result else { return XCTFail("Expected waiting on retry \(retry)") }
            } else {
                XCTAssertEqual(result, .completed)
            }
        }
        XCTAssertEqual(session.againCount, 4)
        XCTAssertEqual(session.queue().retryCounts.values.reduce(0, +), 3)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 4)
        XCTAssertEqual(session.status, .completed)
    }


    /// The counter counts session cards first, then only the cards repeated in the retry round.
    func testRetryRoundCounterCountsOnlyTheRepeatedCards() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        for word in ["one", "two", "three"] { _ = dueCard(word: word, stack: stack) }
        try harness.save()
        let session = try start(stack)

        for (index, grade) in [ReviewGrade.again, .good, .again].enumerated() {
            XCTAssertEqual(session.progressCounter.position, index + 1)
            XCTAssertEqual(session.progressCounter.total, 3)
            XCTAssertTrue(harness.review.reveal(session))
            _ = harness.review.grade(session, grade: grade)
        }

        harness.clock.advance(by: 61)
        for position in 1...2 {
            XCTAssertTrue(harness.review.advanceIfPossible(session) || session.currentPresentationID != nil)
            XCTAssertEqual(session.currentPresentation()?.isRetry, true)
            XCTAssertEqual(session.progressCounter.position, position)
            XCTAssertEqual(session.progressCounter.total, 2)
            XCTAssertTrue(harness.review.reveal(session))
            _ = harness.review.grade(session, grade: .good)
        }
        XCTAssertEqual(session.status, .completed)
    }

    /// A forgotten word comes back when its first interval is over, not after the whole session.
    func testForgottenWordReturnsAsSoonAsItsTimeHasCome() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        for word in ["one", "two", "three", "four"] { _ = dueCard(word: word, stack: stack) }
        try harness.save()
        let session = try start(stack)
        func answer(_ grade: ReviewGrade, after seconds: TimeInterval) {
            harness.clock.advance(by: seconds)
            XCTAssertTrue(harness.review.reveal(session))
            _ = harness.review.grade(session, grade: grade)
        }

        let forgotten = session.currentPresentation()?.cardID
        answer(.again, after: 5)
        answer(.good, after: 30)
        XCTAssertEqual(session.currentPresentation()?.isRetry, false, "its minute is not over yet")
        XCTAssertEqual(session.progressCounter.position, 3)
        answer(.good, after: 31)
        XCTAssertEqual(session.currentPresentation()?.cardID, forgotten)
        XCTAssertEqual(session.currentPresentation()?.isRetry, true)
        XCTAssertEqual(session.progressCounter.position, 3, "a repeat does not move the session back or forward")
        XCTAssertEqual(session.progressCounter.total, 4)
        answer(.good, after: 5)
        XCTAssertEqual(session.currentPresentation()?.isRetry, false)
        XCTAssertEqual(session.progressCounter.position, 4)
        answer(.good, after: 5)
        XCTAssertEqual(session.status, .completed)
    }

    func testRepeatedFlipsPersistWithoutCreatingAnswerEventsAndGateRating() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "flip", stack: stack)
        try harness.save()
        let session = try start(stack)
        let eventsBefore = try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count

        XCTAssertFalse(session.showingBack)
        XCTAssertFalse(session.revealed)
        if case .failure = harness.review.grade(session, grade: .good) {
            // Expected while the front is visible.
        } else {
            XCTFail("Rating must be unavailable on the front")
        }

        XCTAssertTrue(harness.review.setShowingBack(session, showing: true))
        XCTAssertTrue(session.revealed)
        XCTAssertTrue(session.showingBack)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, eventsBefore)

        for _ in 0..<4 {
            XCTAssertTrue(harness.review.setShowingBack(session, showing: false))
            XCTAssertTrue(session.revealed, "Flipping back must not forget that the answer was revealed")
            XCTAssertFalse(session.showingBack)
            if case .failure = harness.review.grade(session, grade: .again) {
                // Expected while the front is visible.
            } else {
                XCTFail("Rating must be unavailable on the front")
            }
            XCTAssertTrue(harness.review.setShowingBack(session, showing: true))
            XCTAssertTrue(session.showingBack)
        }
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, eventsBefore)

        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, eventsBefore + 1)
        XCTAssertFalse(session.showingBack)
        XCTAssertFalse(session.revealed)
    }

    // MARK: IT-03

    func testResumePreservesSideAndCapturedConfiguration() throws {
        let stack = harness.makeStack(cardsPerSession: 20, newCardsPerDay: 0, shuffle: false)
        _ = dueCard(word: "first", stack: stack, createdAt: harness.clock.now.addingTimeInterval(-200))
        let second = dueCard(word: "second", stack: stack, createdAt: harness.clock.now.addingTimeInterval(-100))
        try harness.save()

        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        _ = harness.review.grade(session, grade: .good)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertTrue(session.revealed)
        XCTAssertEqual(harness.review.currentCard(for: session)?.id, second.id)

        stack.cardsPerSession = 3
        stack.shuffleOrder = true
        stack.steps = [30]
        try harness.save()

        let resumedService = ReviewService(
            modelContext: harness.context,
            preferences: harness.preferences,
            library: harness.library,
            maintenance: harness.maintenance,
            clock: harness.clock,
            calendar: harness.calendar
        )
        let resumed = try XCTUnwrap(resumedService.latestActiveSession())
        XCTAssertEqual(resumed.id, session.id)
        XCTAssertEqual(resumed.config?.cardsPerSession, 20)
        XCTAssertEqual(resumed.config?.shuffle, false)
        XCTAssertEqual(resumed.config?.rules.correctThreshold, 9)
        XCTAssertTrue(resumed.revealed)
        XCTAssertEqual(resumedService.currentCard(for: resumed)?.id, second.id)
    }

    func testDeletedCurrentCardIsSkippedSafelyOnResume() throws {
        let stack = harness.makeStack(newCardsPerDay: 0, shuffle: false)
        let first = dueCard(word: "first", stack: stack, createdAt: harness.clock.now.addingTimeInterval(-200))
        let second = dueCard(word: "second", stack: stack, createdAt: harness.clock.now.addingTimeInterval(-100))
        try harness.save()

        let session = try start(stack)
        let current = try XCTUnwrap(harness.review.currentCard(for: session))
        let remaining = current.id == first.id ? second : first
        XCTAssertTrue(harness.library.deleteCard(current).isSuccess)
        harness.review.repair(session)
        XCTAssertEqual(session.status, .active)
        XCTAssertEqual(harness.review.currentCard(for: session)?.id, remaining.id)
        XCTAssertNotNil(session.currentPresentation())
    }

    func testDeletedStackEndsSessionWithoutCrash() throws {
        let defaultStack = harness.makeStack(name: "My words", isDefault: true)
        let stack = harness.makeStack(name: "Temporary", isDefault: false)
        _ = dueCard(word: "first", stack: stack)
        try harness.save()

        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        _ = harness.review.grade(session, grade: .good)
        _ = harness.library.deleteStack(stack, mode: .deleteCards)
        harness.review.repair(session)
        XCTAssertEqual(session.status, .completed)
        XCTAssertNotNil(harness.library.stack(id: defaultStack.id))
    }

    func testSingleCardReviewUsesSameRulesAndDoesNotDuplicateQuota() throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        let card = harness.makeCard(word: "single", stack: stack)
        try harness.save()

        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 1)

        switch harness.review.requestReview(scopeID: nil, singleCardID: card.id) {
        case .started(let id):
            let single = try XCTUnwrap(harness.review.session(id: id))
            XCTAssertEqual(single.singleCardID, card.id)
            XCTAssertTrue(harness.review.reveal(single))
            _ = harness.review.grade(single, grade: .good)
            XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 1)
        case .failure(let message):
            XCTFail(message)
        default:
            XCTFail("Single-card review should start")
        }
    }

    func testNewRequestEndsUnfinishedSessionKeepsItsAnswersAndStartsTheChoice() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        _ = dueCard(word: "second", stack: stack)
        try harness.save()
        let old = try start(stack)
        XCTAssertTrue(harness.review.reveal(old))
        XCTAssertEqual(harness.review.grade(old, grade: .good), .advanced)

        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id) else {
            return XCTFail("A new request must start a new session")
        }
        XCTAssertNotEqual(id, old.id)
        XCTAssertEqual(old.status, .completed)
        XCTAssertNotNil(old.endedAt)
        XCTAssertEqual(old.goodCount, 1)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 1, "answers from the old session are kept")
        XCTAssertEqual(harness.review.activeSessions().map(\.id), [id])
        XCTAssertEqual(harness.review.latestActiveSession()?.id, id)
    }

    /// On iPad another window may show its own review: a new one here must not end it.
    func testNewReviewKeepsTheOneOpenInAnotherWindow() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        _ = dueCard(word: "second", stack: stack)
        try harness.save()
        let other = try start(stack)

        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id, keeping: [other.id]) else {
            return XCTFail("A second window must get its own session")
        }
        XCTAssertEqual(other.status, .active)
        XCTAssertNotNil(other.currentPresentationID)
        XCTAssertEqual(Set(harness.review.activeSessions().map(\.id)), [id, other.id])
        XCTAssertEqual(harness.review.latestActiveSession(besides: [other.id])?.id, id)
        XCTAssertNil(harness.review.latestActiveSession(besides: [id, other.id]))
    }

    func testSingleCardRequestLeavesTheUnfinishedStackSessionAlone() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "queued", stack: stack)
        let chosen = dueCard(word: "chosen", stack: stack)
        try harness.save()
        let old = try start(stack)
        harness.clock.advance(by: 5)

        guard case .started(let id) = harness.review.requestReview(scopeID: nil, singleCardID: chosen.id),
              let session = harness.review.session(id: id) else {
            return XCTFail("Single-card review must start the chosen card")
        }
        XCTAssertEqual(session.singleCardID, chosen.id)
        XCTAssertEqual(harness.review.currentCard(for: session)?.id, chosen.id)
        XCTAssertEqual(old.status, .active)
        XCTAssertEqual(harness.review.activeSessions().count, 2)

        // The word answered on its own is not asked again when the first review goes on.
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        harness.review.repair(old)
        XCTAssertEqual(old.queue().presentations.count, 1)
        XCTAssertEqual(old.distinctCount, 1, "the counter does not promise a word that will not come")
        // Not later either, when the word is due by its own date again.
        harness.clock.advance(by: 86_400)
        harness.review.repair(old)
        XCTAssertNotEqual(harness.review.currentCard(for: old)?.id, chosen.id)
        XCTAssertEqual(harness.review.grade(old, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(chosen.learningState?.totalGrades, 1)
    }

    func testRequestWithNothingToStartKeepsTheUnfinishedSession() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        let other = harness.makeStack(name: "Other", isDefault: false, newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        try harness.save()
        let old = try start(stack)

        guard case .empty = harness.review.requestReview(scopeID: other.id) else {
            return XCTFail("Nothing is due in the other stack")
        }
        XCTAssertEqual(old.status, .active, "an empty request must not throw away the unfinished session")
        guard case .failure = harness.review.requestReview(scopeID: UUID()) else {
            return XCTFail("Unknown stack")
        }
        XCTAssertEqual(old.status, .active)
    }

    func testActiveSessionLookupIgnoresFinishedSessions() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        try harness.save()
        for _ in 0..<5 {
            let session = try start(stack)
            XCTAssertTrue(harness.review.endSession(session))
        }
        XCTAssertNil(harness.review.latestActiveSession())
        XCTAssertTrue(harness.review.activeSessions().isEmpty)
        let active = try start(stack)
        XCTAssertEqual(harness.review.latestActiveSession()?.id, active.id)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewSession>()).count, 6)
    }

    func testEndSessionPreservesCommittedAnswers() throws {
        let stack = harness.makeStack(newCardsPerDay: 0)
        _ = dueCard(word: "first", stack: stack)
        _ = dueCard(word: "second", stack: stack)
        try harness.save()
        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        _ = harness.review.grade(session, grade: .good)
        XCTAssertTrue(harness.review.reveal(session))
        let result = harness.review.endSession(session)
        XCTAssertTrue(result)
        XCTAssertEqual(session.status, .completed)
        XCTAssertEqual(session.goodCount, 1)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 1)
        XCTAssertNil(harness.review.latestActiveSession())
    }

    // MARK: - Session and face timing

    private func event(for cardID: UUID) throws -> ReviewEvent {
        let descriptor = FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.cardID == cardID })
        return try XCTUnwrap(try harness.context.fetch(descriptor).first)
    }

    func testElapsedSecondsTracksActiveAndPausedTime() throws {
        let stack = harness.makeStack()
        _ = dueCard(word: "elapsed", stack: stack)
        try harness.save()
        let session = try start(stack)

        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 0, accuracy: 0.01)
        harness.clock.advance(by: 5)
        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 5, accuracy: 0.01)
        harness.review.pause(session)
        harness.clock.advance(by: 10)
        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 5, accuracy: 0.01)
        harness.review.resume(session)
        harness.clock.advance(by: 3)
        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 8, accuracy: 0.01)
        _ = harness.review.endSession(session)
        harness.clock.advance(by: 100)
        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 8, accuracy: 0.01)
    }

    func testPauseAndResumeAccumulateSessionTime() throws {
        let stack = harness.makeStack()
        _ = dueCard(word: "pause", stack: stack)
        try harness.save()
        let session = try start(stack)

        harness.clock.advance(by: 2)
        harness.review.pause(session)
        harness.clock.advance(by: 3)
        harness.review.resume(session)
        harness.clock.advance(by: 4)
        harness.review.pause(session)

        XCTAssertEqual(session.activeSeconds, 6, accuracy: 0.01)
    }

    func testRepeatedRevealsDoNotDoubleCountFrontTime() throws {
        let stack = harness.makeStack()
        let card = dueCard(word: "reveal", stack: stack)
        try harness.save()
        let session = try start(stack)

        harness.clock.advance(by: 2)
        XCTAssertTrue(harness.review.reveal(session))
        harness.clock.advance(by: 3)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)

        let recorded = try event(for: card.id)
        XCTAssertEqual(recorded.frontSeconds ?? 0, 2, accuracy: 0.01)
        XCTAssertEqual(recorded.backSeconds ?? 0, 3, accuracy: 0.01)
    }

    func testSwitchingFacesAccumulatesEachSide() throws {
        let stack = harness.makeStack()
        let card = dueCard(word: "faces", stack: stack)
        try harness.save()
        let session = try start(stack)

        harness.clock.advance(by: 2)
        XCTAssertTrue(harness.review.setShowingBack(session, showing: true))
        XCTAssertEqual(session.currentFrontSeconds ?? 0, 2, accuracy: 0.01)
        harness.clock.advance(by: 3)
        XCTAssertTrue(harness.review.setShowingBack(session, showing: false))
        XCTAssertEqual(session.currentBackSeconds ?? 0, 3, accuracy: 0.01)
        harness.clock.advance(by: 4)
        XCTAssertTrue(harness.review.setShowingBack(session, showing: true))
        XCTAssertEqual(session.currentFrontSeconds ?? 0, 6, accuracy: 0.01)
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)

        let recorded = try event(for: card.id)
        XCTAssertEqual(recorded.frontSeconds ?? 0, 6, accuracy: 0.01)
        XCTAssertEqual(recorded.backSeconds ?? 0, 3, accuracy: 0.01)
    }

    func testPauseWhileShowingBackKeepsFaceTime() throws {
        let stack = harness.makeStack()
        let card = dueCard(word: "background", stack: stack)
        try harness.save()
        let session = try start(stack)

        harness.clock.advance(by: 2)
        XCTAssertTrue(harness.review.reveal(session))
        harness.clock.advance(by: 3)
        harness.review.pause(session)
        harness.clock.advance(by: 10)
        harness.review.resume(session)
        harness.clock.advance(by: 4)
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)

        let recorded = try event(for: card.id)
        XCTAssertEqual(recorded.frontSeconds ?? 0, 2, accuracy: 0.01)
        XCTAssertEqual(recorded.backSeconds ?? 0, 7, accuracy: 0.01)
        XCTAssertEqual(session.activeSeconds, 9, accuracy: 0.01)
    }

    func testGradeRecordsZeroTimingWhenClockDoesNotAdvance() throws {
        let stack = harness.makeStack()
        let card = dueCard(word: "instant", stack: stack)
        try harness.save()
        let session = try start(stack)

        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)

        let recorded = try event(for: card.id)
        XCTAssertEqual(recorded.frontSeconds ?? 0, 0, accuracy: 0.01)
        XCTAssertEqual(recorded.backSeconds ?? 0, 0, accuracy: 0.01)
    }

    func testEndSessionFreezesElapsedTime() throws {
        let stack = harness.makeStack()
        _ = dueCard(word: "end", stack: stack)
        try harness.save()
        let session = try start(stack)

        harness.clock.advance(by: 6)
        XCTAssertTrue(harness.review.endSession(session))
        harness.clock.advance(by: 60)

        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 6, accuracy: 0.01)
        XCTAssertEqual(session.activeSeconds, 6, accuracy: 0.01)
    }
    func testStaleSwipeCallbackCannotGradeNextUnrevealedCard() throws {
        let stack = harness.makeStack()
        _ = dueCard(word: "first", stack: stack)
        let second = dueCard(word: "second", stack: stack, createdAt: harness.clock.now.addingTimeInterval(1))
        let session = try start(stack)
        let presentationID = try XCTUnwrap(session.currentPresentationID)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good, expectedPresentationID: presentationID), .advanced)
        let before = second.snapshot
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true, expectedPresentationID: presentationID), .duplicate)
        XCTAssertEqual(second.snapshot, before)
        XCTAssertEqual(session.goodCount, 1)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 1)
    }

    func testQuotaChangeDoesNotSkipAlreadyAdmittedCards() throws {
        let stack = harness.makeStack(newCardsPerDay: 2)
        _ = harness.makeCard(word: "first", stack: stack)
        _ = harness.makeCard(word: "second", stack: stack)
        let session = try start(stack)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .advanced)
        stack.newCardsPerDay = 0
        try harness.save()
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        XCTAssertEqual(session.goodCount, 2)
        XCTAssertEqual(try harness.maintenance.consumedNewCardIDs(stackID: stack.id).count, 2)
    }

    func testColdStartDropsPersistedRunningClocksWithoutCountingDowntime() async throws {
        let stack = harness.makeStack()
        _ = dueCard(word: "clock", stack: stack)
        let session = try start(stack)
        harness.clock.advance(by: 86400)
        harness.review.repairIfNeeded()
        harness.review.resume(session)
        harness.clock.advance(by: 3)
        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 3)
        XCTAssertTrue(harness.review.reveal(session))
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        let event = try XCTUnwrap(harness.context.fetch(FetchDescriptor<ReviewEvent>()).first)
        XCTAssertEqual(event.frontSeconds, 3)
        XCTAssertEqual(event.backSeconds, 0)
    }

    func testEntireSequenceAcrossSessionsUpdatesQueuesWidgetsAndMastery() async throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "complete", stack: stack)
        for answer in 0..<14 {
            let due = card.snapshot.nextDueAt ?? harness.clock.now
            harness.clock.advance(by: due.timeIntervalSince(harness.clock.now))
            let session = try start(stack)
            XCTAssertEqual(harness.review.currentCard(for: session)?.id, card.id)
            XCTAssertTrue(harness.review.reveal(session))
            XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
            XCTAssertEqual(card.snapshot.isFullyMastered, answer == 13)
            let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
            XCTAssertEqual(snapshot.stacks.first?.dueCount, 0)
            if answer < 13 {
                XCTAssertNotNil(card.snapshot.nextDueAt)
                guard case .empty = harness.review.requestReview(scopeID: stack.id) else { return XCTFail("Future card must not be admitted") }
            }
        }
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<ReviewEvent>()).count, 14)
        XCTAssertEqual(card.snapshot.reviewStageIndex, 5)
        XCTAssertEqual(card.snapshot.appliedMilestones, [0, 1, 2, 3, 4])
        harness.clock.advance(by: 86400 * 365)
        harness.maintenance.refresh()
        guard case .empty(let next) = harness.review.requestReview(scopeID: stack.id) else { return XCTFail("Mastered card must not return") }
        XCTAssertNil(next)
        XCTAssertTrue(card.snapshot.isFullyMastered)
    }

    func testColdStartPreservesPreviouslySavedStudyTimeButExcludesDowntime() async throws {
        let stack = harness.makeStack()
        _ = dueCard(word: "saved-time", stack: stack)
        let session = try start(stack)
        harness.clock.advance(by: 5)
        XCTAssertTrue(harness.review.reveal(session))
        harness.clock.advance(by: 86400)
        harness.review.repairIfNeeded()
        harness.review.resume(session)
        harness.clock.advance(by: 2)
        XCTAssertEqual(harness.review.elapsedSeconds(session, at: harness.clock.now), 7)
        XCTAssertEqual(harness.review.grade(session, grade: .good), .completed)
        let event = try XCTUnwrap(harness.context.fetch(FetchDescriptor<ReviewEvent>()).first)
        XCTAssertEqual(event.frontSeconds, 5)
        XCTAssertEqual(event.backSeconds, 2)
    }

}

private extension Result {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
