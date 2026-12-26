import XCTest
@testable import flipabulary

/// The choice of words in Edit Widget. iOS keeps only the identifier and asks for the rest every time.
@MainActor
final class WidgetSourceChoiceTests: XCTestCase {
    private var group: BorrowedAppGroup!
    private var data = WidgetSnapshot.empty
    private let home = UUID(), travel = UUID(), verbs = UUID(), gone = UUID()

    override func setUp() async throws {
        group = try await BorrowedAppGroup()
        data.stacks = [stack(home, "Home"), stack(travel, "Travel")]
        data.wordSets = [set(verbs, "Verbs")]
        try group.publish(data)
    }

    override func tearDown() async throws { group.giveBack() }

    private func stack(_ id: UUID, _ name: String) -> WidgetStackSnapshot {
        WidgetStackSnapshot(id: id, name: name, savedCount: 0, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0, cards: [])
    }

    private func set(_ id: UUID, _ name: String) -> WidgetWordSetSnapshot {
        WidgetWordSetSnapshot(id: id, name: name, cards: [], savedCount: 0, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0)
    }

    func testAChosenStackOrSetIsFoundAgainUnderItsNewName() async throws {
        data.stacks[1].name = "Journeys"
        data.wordSets[0].name = "Strong verbs"
        try group.publish(data)

        let stacks = try await WidgetStackQuery().entities(for: ["all", travel.uuidString, gone.uuidString])
        XCTAssertEqual(stacks.map(\.stackID), [nil, travel])
        XCTAssertEqual(stacks.map(\.isAllStacks), [true, false])
        XCTAssertEqual(stacks.last?.name, "Journeys")

        let sources = try await WidgetSourceQuery().entities(for: [verbs.uuidString, gone.uuidString, travel.uuidString, "all"])
        XCTAssertEqual(sources.map(\.name).prefix(2), ["Strong verbs", "Journeys"])
        XCTAssertEqual(sources.map(data.source), [.wordSet(verbs), .stack(travel), .all])
    }

    func testOnTheLockScreenARemovedChoiceIsKept() async throws {
        let ids = [LockScreenSource.stack(travel), .wordSet(verbs), .stack(gone)].map(\.text) + ["app", "nonsense"]
        let sources = try await LockSourceQuery().entities(for: ids)
        XCTAssertEqual(sources.map(\.source), [.stack(travel), .wordSet(verbs), .stack(gone), nil, nil])
        XCTAssertEqual(sources.map(\.name), ["Travel", "Verbs", "", "", ""], "without a name the widget says that it was deleted")
        XCTAssertEqual(sources.map(\.isSet), [false, true, false, false, false])
    }

    func testEverythingOfTheLibraryIsOffered() async throws {
        let stacks = try await WidgetStackQuery().suggestedEntities()
        XCTAssertEqual(stacks.map(\.stackID), [nil, home, travel])
        let sources = try await WidgetSourceQuery().suggestedEntities()
        XCTAssertEqual(sources.map(data.source), [.all, .stack(home), .stack(travel), .wordSet(verbs)])
        let lock = try await LockSourceQuery().suggestedEntities()
        XCTAssertEqual(lock.map(\.source), [nil, .all, .stack(home), .stack(travel), .wordSet(verbs)])
        let review = try await LockStackOptions().results()
        XCTAssertEqual(review.map(\.source), [nil, .all, .stack(home), .stack(travel)], "a review runs through no word set")
    }

    func testANewWidgetBeginsWithTheChoiceOfTheApp() async throws {
        func defaults() async -> (stack: UUID?, source: LockScreenSource?, widget: LockScreenSource) {
            let stack = await WidgetStackQuery().defaultResult(), source = await WidgetSourceQuery().defaultResult()
            return (stack?.stackID, source.map(data.source), data.source(nil))
        }
        var found = await defaults()
        XCTAssertTrue(found == (nil, .all, .all))

        data.defaultStackID = travel
        try group.publish(data)
        found = await defaults()
        XCTAssertTrue(found == (travel, .stack(travel), .stack(travel)))

        data.defaultWordSetID = verbs
        try group.publish(data)
        found = await defaults()
        XCTAssertTrue(found == (travel, .wordSet(verbs), .wordSet(verbs)), "a set goes before a stack")

        data.defaultWordSetID = gone
        data.defaultStackID = gone
        try group.publish(data)
        found = await defaults()
        XCTAssertTrue(found == (nil, .all, .all), "what was removed is no choice")
    }

    func testBeforeTheFirstUnlockThereIsStillAChoice() async throws {
        group.removeFile()
        let stacks = try await WidgetStackQuery().suggestedEntities(), stack = await WidgetStackQuery().defaultResult()
        XCTAssertEqual(stacks.map(\.isAllStacks), [true])
        XCTAssertEqual(stack?.isAllStacks, true)
        let sources = try await WidgetSourceQuery().suggestedEntities(), source = await WidgetSourceQuery().defaultResult()
        XCTAssertEqual(sources.map(\.kind), [.all])
        XCTAssertEqual(source?.kind, .all)
        let lock = try await LockSourceQuery().entities(for: [LockScreenSource.stack(travel).text])
        XCTAssertEqual(lock.map(\.source), [.stack(travel)], "the choice is not lost")
    }

    /// Removed words stay chosen: the widget says so instead of showing others.
    func testAWidgetKeepsItsRemovedChoice() {
        data.defaultStackID = home
        XCTAssertEqual(data.source(WidgetSourceEntity(id: gone.uuidString, name: "", kind: .stack)), .stack(gone))
        XCTAssertEqual(data.source(WidgetSourceEntity(id: gone.uuidString, name: "", kind: .wordSet)), .wordSet(gone))
        XCTAssertEqual(data.source(.all), .all, "all words, not the stack of the app")
    }
}
