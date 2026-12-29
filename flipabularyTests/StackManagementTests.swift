import XCTest
import SwiftData
@testable import flipabulary

/// Stack rename/settings writes and the per-stack due counts shown in Words, Stacks and the scope picker.
@MainActor
final class StackManagementTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func invalidMessage(_ result: Result<Void, LibraryWriteError>) -> String? {
        if case .failure(.invalidName(let message)) = result { return message }
        return nil
    }

    func testRenameValidatesAndPublishesTheNewName() async throws {
        let stack = harness.makeStack(name: "My words")
        let other = harness.makeStack(name: "Español", isDefault: false)
        try harness.save()

        XCTAssertNotNil(invalidMessage(harness.library.renameStack(other, to: "   ")))
        XCTAssertNotNil(invalidMessage(harness.library.renameStack(other, to: String(repeating: "a", count: 61))))
        XCTAssertNotNil(invalidMessage(harness.library.renameStack(other, to: " my WORDS ")), "names are unique ignoring case and spaces")
        XCTAssertEqual(other.name, "Español")

        XCTAssertNoThrow(try harness.library.renameStack(other, to: "ESPANOL").get(), "renaming a stack to a variant of its own name is allowed")
        XCTAssertNoThrow(try harness.library.renameStack(other, to: String(repeating: "б", count: 60)).get())
        XCTAssertNoThrow(try harness.library.renameStack(stack, to: "  Basics  ").get())
        XCTAssertEqual(stack.name, "Basics")

        let snapshotData = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(snapshotData)
        XCTAssertEqual(Set(snapshot.stacks.map(\.name)), ["Basics", String(repeating: "б", count: 60)])
    }

    func testSaveStackSettingsClampsAndRejectsInvalidSteps() throws {
        let stack = harness.makeStack()
        try harness.save()

        stack.cardsPerSession = 0
        stack.newCardsPerDay = -4
        XCTAssertNoThrow(try harness.library.saveStackSettings(stack).get())
        XCTAssertEqual(stack.cardsPerSession, 1)
        XCTAssertEqual(stack.newCardsPerDay, 0)

        stack.cardsPerSession = 500
        stack.newCardsPerDay = 101
        stack.stepsData = try JSONEncoder().encode([600.0, 60.0])
        XCTAssertNoThrow(try harness.library.saveStackSettings(stack).get())
        XCTAssertEqual(stack.cardsPerSession, 100)
        XCTAssertEqual(stack.newCardsPerDay, 100)
        XCTAssertEqual(stack.steps, LearningRules.defaultSteps, "decreasing steps fall back to the defaults")

        stack.steps = [30, 90, 86_400]
        XCTAssertNoThrow(try harness.library.saveStackSettings(stack).get())
        let stackID = stack.id
        let refetched = try XCTUnwrap(harness.context.fetch(FetchDescriptor<VocabularyStack>(predicate: #Predicate { $0.id == stackID })).first)
        XCTAssertEqual(refetched.steps, [30, 90, 86_400])
    }

    func testDueCountsPerScopeHonorTodaysQuotaOnly() async throws {
        let first = harness.makeStack(name: "A", newCardsPerDay: 2)
        let second = harness.makeStack(name: "B", isDefault: false, newCardsPerDay: 5)
        let consumed = harness.makeCard(word: "consumed", stack: first)
        _ = harness.makeCard(word: "new-1", stack: first)
        _ = harness.makeCard(word: "new-2", stack: first)
        _ = harness.makeCard(word: "due", stack: first, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(-1))
        _ = harness.makeCard(word: "future", stack: first, lifecycle: .learning, repeatCount: 1, nextDueAt: harness.clock.now.addingTimeInterval(60))
        _ = harness.makeCard(word: "b-new", stack: second)
        _ = harness.makeCard(word: "b-learned-due", stack: second, lifecycle: .learned, repeatCount: 9, nextDueAt: harness.clock.now)

        // Yesterday's record must not reduce today's quota; today's record does.
        let yesterday = try harness.maintenance.dailyRecord(stackID: first.id, now: harness.clock.now.addingTimeInterval(-86_400))
        yesterday.record(UUID())
        yesterday.record(UUID())
        try harness.maintenance.dailyRecord(stackID: first.id).record(consumed.id)
        try harness.save()

        // A: 1 due learning card + min(3 new, 2 - 1 consumed) = 2. B: 1 new + 1 due learned = 2.
        XCTAssertEqual(harness.maintenance.dueCount(scopeID: first.id), 2)
        XCTAssertEqual(harness.maintenance.dueCount(scopeID: second.id), 2)
        XCTAssertEqual(harness.maintenance.dueCount(scopeID: nil), 4)
        XCTAssertEqual(try harness.maintenance.remainingNewAllowance(stack: first), 1)

        let displays = try XCTUnwrap(harness.maintenance.stackDisplays())
        let byID = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0) })
        XCTAssertEqual(byID[first.id]?.savedCount, 5)
        XCTAssertEqual(byID[first.id]?.dueCount, 2)
        XCTAssertEqual(byID[first.id]?.learnedCount, 0)
        XCTAssertEqual(byID[second.id]?.savedCount, 2)
        XCTAssertEqual(byID[second.id]?.dueCount, 2)
        XCTAssertEqual(byID[second.id]?.learnedCount, 1)
    }

    /// The counts of the database against the words themselves, one by one.
    func testCountsAgreeWithTheWords() throws {
        var random = SeededGenerator(seed: 5)
        let stacks = [0, 3, 100].map { harness.makeStack(name: "new per day \($0)", newCardsPerDay: $0) }
        let dates: [Date?] = [nil, harness.clock.now, harness.clock.now.addingTimeInterval(-90), harness.clock.now.addingTimeInterval(90)]
        for index in 0..<240 {
            let card = harness.makeCard(
                word: "\(index)", stack: stacks.randomElement(using: &random)!,
                lifecycle: [.new, .learning, .learned].randomElement(using: &random)!,
                nextDueAt: dates.randomElement(using: &random)!
            )
            if index % 40 == 0 { try harness.maintenance.dailyRecord(stackID: card.stack!.id).record(card.id) }
        }
        try harness.save()
        for stack in stacks {
            let counts = try harness.maintenance.display(of: stack)
            XCTAssertEqual(counts.savedCount, stack.cards.count)
            XCTAssertEqual(counts.learnedCount, stack.cards.filter { $0.snapshot.lifecycle == .learned }.count)
            XCTAssertEqual(counts.dueCount, LearningEngine.actionableDueCount(
                candidates: LibraryProjection.candidates(stack.cards),
                newCardsPerDay: stack.newCardsPerDay,
                consumedNewCardIDs: try harness.maintenance.consumedNewCardIDs(stackID: stack.id),
                now: harness.clock.now
            ), stack.name)
        }
    }

    func testStackStatsMatchTheDueCountForTheSameStack() async throws {
        let stack = harness.makeStack(newCardsPerDay: 1)
        _ = harness.makeCard(word: "a", stack: stack)
        _ = harness.makeCard(word: "b", stack: stack)
        _ = harness.makeCard(word: "c", stack: stack, lifecycle: .learned, repeatCount: 9, nextDueAt: harness.clock.now.addingTimeInterval(86_400))
        try harness.save()

        let counts = try harness.maintenance.display(of: stack)
        XCTAssertEqual(counts.savedCount, 3)
        XCTAssertEqual(counts.learnedCount, 1)
        XCTAssertEqual(counts.dueCount, 1)
        XCTAssertEqual(harness.maintenance.dueCount(scopeID: stack.id), 1)
        XCTAssertEqual(harness.maintenance.dueCount(scopeID: UUID()), 0)
    }
}
