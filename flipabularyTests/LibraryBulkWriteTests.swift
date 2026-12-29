import SwiftData
import XCTest
@testable import flipabulary

/// Deleting, moving, merging and importing on a real library file: the learner's words, progress, answers
/// and tags must be there after the app is closed and opened again.
final class LibraryBulkWriteTests: XCTestCase {
    private var directory: URL!
    private var storeURL: URL { directory.appendingPathComponent("library.store") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("bulk-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    /// "Home" (starting stack) with 1 word, "A" with 60 words, "B" with 30 of them again plus 10 of its own.
    /// Every word of A is learning with 2 repeats, one answer and a tag; B is new and tagged "b".
    @MainActor
    private func seed() throws {
        let harness = try TestHarness(storeURL: storeURL)
        defer { harness.finish() }
        let home = harness.makeStack(name: "Home", isDefault: true)
        harness.makeCard(word: "home", stack: home)
        let a = harness.makeStack(name: "A", isDefault: false), b = harness.makeStack(name: "B", isDefault: false)
        let tagA = VocabularyTag(name: "a"), tagB = VocabularyTag(name: "b")
        harness.context.insert(tagA)
        harness.context.insert(tagB)
        for index in 0..<60 {
            let card = harness.makeCard(word: "word \(index)", translation: "t \(index)", stack: a, lifecycle: .learning, repeatCount: 2)
            card.tags = [tagA]
            harness.context.insert(ReviewEvent(
                presentationID: UUID(), sessionID: UUID(), cardID: card.id, grade: .good, timestamp: harness.clock.now,
                beforeRepeatCount: 1, afterRepeatCount: 2, beforeLifecycle: .learning, afterLifecycle: .learning,
                rulesVersion: 1, card: card
            ))
        }
        for index in 30..<70 {
            harness.makeCard(word: "word \(index)", translation: "t \(index)", stack: b).tags = [tagB]
        }
        try harness.save()
    }

    @MainActor
    private func reopen(_ work: (TestHarness) throws -> Void) throws {
        let harness = try TestHarness(storeURL: storeURL)
        defer { harness.finish() }
        try work(harness)
    }

    @MainActor
    private func stack(_ name: String, in harness: TestHarness) throws -> VocabularyStack {
        try XCTUnwrap(harness.library.stacks().first { $0.name == name })
    }

    @MainActor
    private func count<T: PersistentModel>(_ type: T.Type, in harness: TestHarness) throws -> Int {
        try harness.context.fetchCount(FetchDescriptor<T>())
    }

    @MainActor
    func testDeletingAStackKeepsItsWordsInTheStartingStack() throws {
        try seed()
        try reopen { harness in
            _ = try harness.library.deleteStack(stack("A", in: harness), mode: .moveCardsToDefault).get()
        }
        try reopen { harness in
            let home = try stack("Home", in: harness)
            XCTAssertEqual(Set(home.cards.map(\.word)), Set(["home"] + (0..<60).map { "word \($0)" }))
            let moved = home.cards.filter { $0.word != "home" }
            XCTAssertTrue(moved.allSatisfy { $0.learningState?.repeatCount == 2 && $0.reviewEvents.count == 1 && $0.tags.map(\.name) == ["a"] })
            XCTAssertEqual(try stack("B", in: harness).cards.count, 40)
            XCTAssertEqual(try count(VocabularyCard.self, in: harness), 101)
        }
    }

    @MainActor
    func testDeletingAStackWithItsWordsLeavesOtherStacksAlone() throws {
        try seed()
        try reopen { harness in
            _ = try harness.library.deleteStack(stack("A", in: harness), mode: .deleteCards).get()
        }
        try reopen { harness in
            XCTAssertEqual(try count(VocabularyCard.self, in: harness), 41)
            XCTAssertEqual(try count(CardLearningState.self, in: harness), 41)
            XCTAssertEqual(try count(ReviewEvent.self, in: harness), 0)
            XCTAssertEqual(try stack("B", in: harness).cards.filter { $0.tags.map(\.name) == ["b"] }.count, 40)
            XCTAssertEqual(harness.library.tags().map(\.name), ["b"])
        }
    }

    @MainActor
    func testMergingStacksKeepsEveryWordWithItsProgressAnswersAndTags() throws {
        try seed()
        try reopen { harness in
            let ids = try [stack("A", in: harness).id, stack("B", in: harness).id]
            let result = try harness.library.mergeStacks(ids, named: "All", deleteOriginals: true).get()
            XCTAssertEqual(result.mergedCardCount, 70)
            XCTAssertEqual(result.duplicateCount, 30)
        }
        try reopen { harness in
            XCTAssertEqual(Set(harness.library.stacks().map(\.name)), ["Home", "All"])
            let cards = try stack("All", in: harness).cards
            XCTAssertEqual(Set(cards.map(\.word)), Set((0..<70).map { "word \($0)" }))
            XCTAssertEqual(cards.count, 70)
            XCTAssertEqual(cards.filter { $0.learningState?.repeatCount == 2 && $0.reviewEvents.count == 1 }.count, 60)
            let shared = try XCTUnwrap(cards.first { $0.word == "word 40" })
            XCTAssertEqual(Set(shared.tags.map(\.name)), ["a", "b"])
            XCTAssertEqual(try count(ReviewEvent.self, in: harness), 60)
        }
    }

    @MainActor
    func testMergingIntoACopyLeavesTheOriginalsAsTheyWere() throws {
        try seed()
        try reopen { harness in
            let ids = try [stack("A", in: harness).id, stack("B", in: harness).id]
            _ = try harness.library.mergeStacks(ids, named: "All", deleteOriginals: false).get()
        }
        try reopen { harness in
            XCTAssertEqual(try stack("A", in: harness).cards.filter { $0.reviewEvents.count == 1 && $0.tags.count == 1 }.count, 60)
            XCTAssertEqual(try stack("B", in: harness).cards.count, 40)
            let copies = try stack("All", in: harness).cards
            XCTAssertEqual(copies.count, 70)
            XCTAssertEqual(copies.filter { $0.learningState?.repeatCount == 2 }.count, 60)
            XCTAssertTrue(copies.allSatisfy { !$0.tags.isEmpty })
        }
    }

    @MainActor
    func testImportAddsWordsWithTagsAndKeepsTheOldOnes() throws {
        try seed()
        let cards = (50..<90).map {
            ImportedCard(word: "word \($0)", translation: "t \($0)", example: nil, translatedExample: nil, phonetic: nil, partOfSpeech: nil, tags: ["a", "A", "new"])
        }
        let plan = ImportPlan(format: .csv, sourceName: "A", decks: [ImportedDeck(name: "A", cards: cards)], skippedRows: 0, usesDeckNames: true)
        try reopen { harness in
            let summary = try harness.library.importPlan(plan, destinationStackID: nil).get()
            XCTAssertEqual(summary.imported, 30)
            XCTAssertEqual(summary.skipped, 10)
        }
        try reopen { harness in
            let a = try stack("A", in: harness).cards
            XCTAssertEqual(Set(a.map(\.word)), Set((0..<90).map { "word \($0)" }))
            XCTAssertEqual(a.filter { $0.reviewEvents.count == 1 }.count, 60)
            let added = try XCTUnwrap(a.first { $0.word == "word 80" })
            XCTAssertEqual(Set(added.tags.map(\.name)), ["a", "new"])
            XCTAssertEqual(added.tags.count, 2)
            XCTAssertEqual(added.learningState?.lifecycle, .new)
        }
    }

    @MainActor
    func testImportIntoAStackThatIsGoneChangesNothing() throws {
        try seed()
        let plan = ImportPlan(
            format: .csv, sourceName: "A",
            decks: [ImportedDeck(name: "A", cards: [ImportedCard(word: "x", translation: "y", example: nil, translatedExample: nil, phonetic: nil, partOfSpeech: nil, tags: [])])],
            skippedRows: 0, usesDeckNames: false
        )
        try reopen { harness in
            guard case .failure = harness.library.importPlan(plan, destinationStackID: UUID()) else { return XCTFail("must not import elsewhere") }
            XCTAssertEqual(try count(VocabularyCard.self, in: harness), 101)
        }
    }

    /// The library rolls back when a save fails; nothing may be half moved afterwards.
    @MainActor
    func testRollingBackABulkMoveRestoresBothStacks() throws {
        try seed()
        try reopen { harness in
            let a = try stack("A", in: harness), home = try stack("Home", in: harness)
            home.cards.append(contentsOf: harness.library.detachCards(from: a))
            harness.context.delete(a)
            harness.context.rollback()
            XCTAssertEqual(try stack("A", in: harness).cards.count, 60)
            XCTAssertEqual(try stack("Home", in: harness).cards.count, 1)
            try harness.context.save()
        }
        try reopen { harness in
            XCTAssertEqual(try stack("A", in: harness).cards.count, 60)
            XCTAssertEqual(try stack("Home", in: harness).cards.count, 1)
            XCTAssertEqual(try count(VocabularyCard.self, in: harness), 101)
        }
    }

    @MainActor
    func testStatisticsFollowTheWordsIntoTheMergedStack() async throws {
        let harness = try TestHarness(storeURL: storeURL)
        defer { harness.finish() }
        harness.makeStack(name: "Home", isDefault: true)
        let a = harness.makeStack(name: "A", isDefault: false), b = harness.makeStack(name: "B", isDefault: false)
        for index in 0..<3 {
            harness.makeCard(word: "a\(index)", stack: a, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-10))
        }
        harness.makeCard(word: "b", stack: b)
        try harness.save()
        guard case .started(let id) = harness.review.requestReview(scopeID: a.id),
              let session = harness.review.session(id: id) else { return XCTFail("session should start") }
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .advanced)
        harness.clock.advance(by: 30)
        XCTAssertTrue(harness.review.endSession(session))

        let merged = try harness.library.mergeStacks([a.id, b.id], named: "All", deleteOriginals: true).get().stack
        let statistics = try await harness.library.libraryStatistics(
            stackID: merged.id, rangeDays: 7, now: harness.clock.now, calendar: harness.calendar, liveAppUsage: nil
        )
        XCTAssertEqual(statistics.totalReviews, 1)
        XCTAssertEqual(statistics.stacks.first?.activeSessionSeconds ?? 0, 30, accuracy: 0.1)
    }

    func testJoinedExamplesKeepBothOnce() {
        XCTAssertEqual(CardDraft.joinedExamples("One.", "Two."), "One.\nTwo.")
        XCTAssertEqual(CardDraft.joinedExamples("One.\nTwo.", " Two. "), "One.\nTwo.")
        XCTAssertEqual(CardDraft.joinedExamples("Two.", "One.\nTwo."), "One.\nTwo.")
        XCTAssertEqual(CardDraft.joinedExamples("  ", "Two."), "Two.")
        XCTAssertNil(CardDraft.joinedExamples(nil, ""))
        let long = String(repeating: "a", count: 1_500)
        XCTAssertEqual(CardDraft.joinedExamples(long, String(repeating: "b", count: 1_500))?.count, 3_001, "a merge never cuts")
    }

    /// "hotel" to "hotel" matches in both directions; the examples must stay on their own sides.
    @MainActor
    func testMergeOfAWordEqualToItsTranslationKeepsExampleSides() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        harness.makeStack()
        let first = harness.makeStack(name: "A", isDefault: false)
        let second = harness.makeStack(name: "B", isDefault: false)
        for (stack, number) in [(first, 1), (second, 2)] {
            let card = harness.makeCard(word: "hotel", translation: "hotel", stack: stack)
            card.sourceExample = "source \(number)"
            card.translatedExample = "translated \(number)"
        }
        try harness.save()
        let result = try harness.library.mergeStacks([first.id, second.id], named: "M", deleteOriginals: true).get()
        let card = try XCTUnwrap(result.stack.cards.first)
        XCTAssertEqual(Set(card.sourceExample?.components(separatedBy: "\n") ?? []), ["source 1", "source 2"])
        XCTAssertEqual(Set(card.translatedExample?.components(separatedBy: "\n") ?? []), ["translated 1", "translated 2"])
    }

    /// Changing the steps must not skip an interval for words that are being learned, nor repeat one.
    @MainActor
    func testChangedStepsKeepThePlaceOfWordsInProgress() throws {
        let minutes: ([Double]) -> [TimeInterval] = { $0.map { $0 * 60 } }
        XCTAssertEqual(LearningEngine.stepIndex(1, from: minutes([1, 5, 10]), to: minutes([1, 10])), 0)
        XCTAssertEqual(LearningEngine.stepIndex(1, from: minutes([1, 10]), to: minutes([1, 5, 10])), 2)
        XCTAssertEqual(LearningEngine.stepIndex(0, from: minutes([1, 10]), to: minutes([2, 10])), 0)
        XCTAssertEqual(LearningEngine.stepIndex(2, from: minutes([1, 5, 10]), to: minutes([1, 5])), 1)

        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack()
        stack.steps = minutes([1, 5, 10])
        let due = harness.clock.now.addingTimeInterval(300)
        let card = harness.makeCard(word: "a", stack: stack, lifecycle: .learning, repeatCount: 2, nextDueAt: due)
        card.learningState?.stepIndex = 1
        try harness.save()
        XCTAssertNoThrow(try harness.library.saveSteps(minutes([1, 10]), for: stack).get())
        XCTAssertEqual(stack.steps, minutes([1, 10]))
        XCTAssertEqual(card.snapshot.stepIndex, 0, "the 10 minute interval is still ahead")
        XCTAssertEqual(card.snapshot.repeatCount, 2)
        XCTAssertEqual(card.snapshot.nextDueAt, due)

        harness.clock.now = due
        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id),
              let session = harness.review.session(id: id) else { return XCTFail("session should start") }
        harness.review.pause(session)
        XCTAssertNoThrow(try harness.library.saveSteps(minutes([1, 10, 30]), for: stack).get())
        harness.review.resume(session)
        _ = harness.review.grade(session, grade: .good, allowUnrevealed: true)
        XCTAssertEqual(card.snapshot.stepIndex, 1)
        XCTAssertEqual(card.snapshot.nextDueAt, due.addingTimeInterval(600), "a paused review goes on with the new steps")
    }

    /// Libraries merged by version 1.5 have sessions that point at a stack that is gone.
    @MainActor
    func testStatisticsFindAnswersOfAStackThatNoLongerExists() async throws {
        let harness = try TestHarness(storeURL: storeURL)
        defer { harness.finish() }
        let stack = harness.makeStack()
        harness.makeCard(word: "a", stack: stack, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-10))
        try harness.save()
        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id),
              let session = harness.review.session(id: id) else { return XCTFail("session should start") }
        XCTAssertEqual(harness.review.grade(session, grade: .good, allowUnrevealed: true), .completed)
        session.stackID = UUID()
        session.activeSeconds = 42
        try harness.save()
        let statistics = try await harness.library.libraryStatistics(
            stackID: stack.id, rangeDays: 7, now: harness.clock.now, calendar: harness.calendar, liveAppUsage: nil
        )
        XCTAssertEqual(statistics.totalReviews, 1)
        XCTAssertEqual(statistics.stacks.first?.reviews, 1)
        XCTAssertEqual(statistics.stacks.first?.activeSessionSeconds, 42)
    }
}
