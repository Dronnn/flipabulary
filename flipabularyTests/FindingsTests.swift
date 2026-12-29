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
            throw NotStarted()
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
        try harness.maintenance.dailyRecord(stackID: stack.id).cardIDs.insert(other.id)
        try harness.save()
        guard case .skipped(let reason) = harness.review.grade(open, grade: .good, allowUnrevealed: true) else {
            return XCTFail("the learner must be told why the answer was not taken")
        }
        XCTAssertNotNil(reason)
        XCTAssertEqual(open.status, .completed)
        XCTAssertEqual(open.goodCount, 0)
    }

    // MARK: Words that wait for a second try

    func testAWordMarkedAsLearnedAfterItsMistakeDoesNotComeBack() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "a", stack: stack)
        try harness.save()
        let open = try start(stack)
        guard case .waiting = harness.review.grade(open, grade: .again, allowUnrevealed: true) else { return XCTFail("no second try") }
        XCTAssertFalse(harness.review.waitsForLostWord(open))
        _ = try harness.library.setFullyLearned(cardID: card.id, mastered: true).get()
        let learned = card.snapshot
        XCTAssertTrue(harness.review.waitsForLostWord(open))
        XCTAssertTrue(harness.review.advanceIfPossible(open))
        XCTAssertEqual(open.status, .completed)
        XCTAssertEqual(card.snapshot, learned)
    }

    func testASecondTryComesBackBySoonerOrLaterSteps() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "a", stack: stack)
        try harness.save()
        let open = try start(stack)
        guard case .waiting = harness.review.grade(open, grade: .again, allowUnrevealed: true) else { return XCTFail("no second try") }
        _ = try harness.library.saveSteps([86_400, 604_800], for: stack).get()
        XCTAssertEqual(open.queue().nextRetryAt, card.snapshot.nextDueAt)
        harness.clock.advance(by: 3_600)
        XCTAssertFalse(harness.review.advanceIfPossible(open))
        harness.clock.advance(by: 86_400)
        XCTAssertTrue(harness.review.advanceIfPossible(open))
        XCTAssertEqual(harness.review.grade(open, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(card.snapshot.stepIndex, 1, "the answer counts")
    }

    /// Its answer would not count any more: the word waits for its new time.
    func testASecondTryOnTheScreenWaitsWhenTheStepsGetLonger() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "a", stack: stack)
        try harness.save()
        let open = try start(stack)
        guard case .waiting = harness.review.grade(open, grade: .again, allowUnrevealed: true) else { return XCTFail("no second try") }
        harness.clock.advance(by: 86_400)
        XCTAssertTrue(harness.review.advanceIfPossible(open))
        XCTAssertNotNil(open.currentPresentationID)
        _ = try harness.library.saveSteps([604_800, 1_209_600], for: stack).get()
        XCTAssertNil(open.currentPresentationID)
        harness.review.repair(open)
        XCTAssertNil(open.currentPresentationID)
        XCTAssertEqual(open.status, .active)
        XCTAssertEqual(open.queue().nextRetryAt, card.snapshot.nextDueAt)
        harness.clock.advance(by: 604_800)
        XCTAssertTrue(harness.review.advanceIfPossible(open))
        XCTAssertEqual(harness.review.grade(open, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(card.snapshot.stepIndex, 1, "the answer counts")
    }

    func testOneWordCanBeReviewedAfterTheClockWasSetBack() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "a", stack: stack)
        try harness.save()
        let first = try start(nil, card: card)
        XCTAssertEqual(harness.review.grade(first, grade: .good, allowUnrevealed: true), .completed)
        harness.clock.advance(by: -3_600)
        let second = try start(nil, card: card)
        XCTAssertTrue(harness.review.isCurrentAvailable(in: second))
    }

    // MARK: Merging, files, sets

    /// The third of long steps is farther than the fourth of short ones.
    func testMergingKeepsTheLongerInterval() throws {
        let long = harness.makeStack(name: "Long"), short = harness.makeStack(name: "Short", isDefault: false)
        let spare = harness.makeStack(name: "Spare", isDefault: false)
        long.isDefault = false
        spare.isDefault = true
        long.steps = [60, 3_600, 86_400]
        short.steps = [60, 300, 600, 1_800]
        let now = harness.clock.now
        let better = harness.makeCard(word: "dog", stack: long, lifecycle: .learning, repeatCount: 3, nextDueAt: now.addingTimeInterval(86_400))
        let worse = harness.makeCard(word: "dog", stack: short, lifecycle: .learning, repeatCount: 4, nextDueAt: now.addingTimeInterval(1_800))
        better.translation = "собака"
        worse.translation = "собака"
        better.learningState?.stepIndex = 2
        worse.learningState?.stepIndex = 3
        worse.createdAt = now.addingTimeInterval(-864_000)
        try harness.save()
        let merged = try harness.library.mergeStacks([long.id, short.id], named: "Both", deleteOriginals: true).get().stack
        let kept = try XCTUnwrap(merged.cards.first)
        XCTAssertEqual(merged.cards.count, 1)
        XCTAssertEqual(kept.id, better.id)
        XCTAssertEqual(kept.createdAt, now.addingTimeInterval(-864_000), "its history begins with the older word")
    }

    func testOwnFileWithManyTagsAndTabsAreRead() throws {
        let stack = harness.makeStack()
        for index in 0..<7 {
            harness.makeCard(word: "word \(index)", translation: "слово \(index)", stack: stack, tags: (0..<7).map { "t\($0)" })
        }
        try harness.save()
        let plan = try ImportExportService.parseCSV(data: ImportExportService.exportCSV(stack: stack), fileName: "own.csv")
        XCTAssertEqual(plan.totalCards, 7)
        XCTAssertEqual(plan.decks.first?.cards.first?.tags.count, 7)
        XCTAssertTrue(plan.decks.first?.cards.contains { $0.word == "word 3" && $0.translation == "слово 3" } == true)

        let tabs = try ImportExportService.parseCSV(data: Data("Hund\tdog, hound, pooch\nKatze\tcat, kitty, puss".utf8), fileName: "t.txt")
        XCTAssertEqual(tabs.decks.first?.cards.map(\.word), ["Hund", "Katze"])
        XCTAssertEqual(tabs.decks.first?.cards.first?.translation, "dog, hound, pooch")
    }

    func testAShortenedStackNameNeverMeetsAnotherOne() throws {
        let tail = String(repeating: "x", count: 59)
        let plan = try ImportExportService.parseCSV(
            data: Data("Word,Translation,Stack\na,b,long \(tail)\nc,d,…\(tail)".utf8), fileName: "n.csv"
        )
        XCTAssertEqual(Set(plan.decks.map(\.name)).count, 2)
    }

    func testAddingAWordKeepsTheOrderOfTheOtherWindow() {
        let (a, b, c, d) = (UUID(), UUID(), UUID(), UUID())
        XCTAssertEqual(WidgetWordSet.merge(edited: [a, b, c, d], base: [a, b, c], latest: [c, a, b]), [c, a, b, d])
        XCTAssertEqual(WidgetWordSet.merge(edited: [a, c], base: [a, b, c], latest: [c, a, b, d]), [c, a, d])
    }

    // MARK: Live words

    /// Words that could not be written for the Lock Screen are old ones: deleted words may be among them.
    func testWordsThatCouldNotBeWrittenAreNoticed() async throws {
        harness.makeCard(word: "a", stack: harness.makeStack())
        try harness.save()
        harness.maintenance.publishSnapshot()
        let isPublished = await harness.maintenance.isPublished()
        XCTAssertTrue(isPublished)
        let file = try XCTUnwrap(harness.snapshotStore.fileURL)
        let folder = file.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        harness.maintenance.publishSnapshot()
        let isStillPublished = await harness.maintenance.isPublished()
        XCTAssertFalse(isStillPublished)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let isPublishedAgain = await harness.maintenance.isPublished()
        XCTAssertTrue(isPublishedAgain, "one more attempt is made")
    }
}
