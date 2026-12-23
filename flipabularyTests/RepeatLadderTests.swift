import XCTest
@testable import flipabulary

final class RepeatLadderTests: XCTestCase {
    private let start = testDate("2026-12-22T10:00:00Z")

    func testAWordClimbsEveryStepAndFallsBack() {
        var snapshot = LearningSnapshot.fresh
        XCTAssertEqual(RepeatLadder(rules: .default, snapshot: snapshot).position, .start)
        var date = start
        for expected in 0..<13 {
            snapshot = LearningEngine.grade(snapshot, grade: .good, rules: .default, at: date).after
            let ladder = RepeatLadder(rules: .default, snapshot: snapshot)
            XCTAssertEqual(ladder.current, expected)
            XCTAssertEqual(ladder.done, expected)
            date = snapshot.nextDueAt ?? date
        }
        let again = LearningEngine.grade(snapshot, grade: .again, rules: .default, at: date).after
        XCTAssertEqual(RepeatLadder(rules: .default, snapshot: again).current, 0)

        snapshot = LearningEngine.grade(snapshot, grade: .good, rules: .default, at: date).after
        let finished = RepeatLadder(rules: .default, snapshot: snapshot)
        XCTAssertEqual(finished.position, .finished)
        XCTAssertEqual(finished.done, 13)
        XCTAssertNil(finished.currentText)
    }

    /// The ladder in the word, the bars in the list and in the widget: one place, over the steps of the word's own stack.
    @MainActor
    func testTheListAndTheWidgetShowTheLadderOfTheStack() async throws {
        let harness = try TestHarness(now: start)
        let usual = harness.makeStack(name: "usual"), own = harness.makeStack(name: "own")
        own.steps = [120, 7_200, 172_800]
        let words = [usual, own].map { harness.makeCard(word: $0.name, stack: $0, lifecycle: .new) }
        try harness.save()

        func check(_ card: VocabularyCard, count: Int, reached: Int, line: UInt = #line) async throws {
            let loaded = await harness.library.wordStatistics(cardID: card.id, now: harness.clock.now, calendar: testCalendar())
            let ladder = try XCTUnwrap(loaded).ladder
            XCTAssertEqual(ladder.steps, card.stack?.steps, line: line)
            XCTAssertEqual([ladder.reached, ladder.count], [reached, count], line: line)
            let list = await harness.library.buildListIndex(rules: harness.preferences.preferences.rules)
            let row = try XCTUnwrap(list?.entries.first { $0.card.id == card.id }?.card)
            XCTAssertEqual([row.repeatCount, row.threshold], [reached, count], "list", line: line)
            harness.maintenance.publishSnapshot()
            let published = await harness.publishedSnapshot()
            let widget = try XCTUnwrap(published?.stacks.flatMap(\.cards).first { $0.id == card.id })
            XCTAssertEqual([widget.repeatCount, widget.threshold], [reached, count], "widget", line: line)
        }

        for (card, count) in zip(words, [13, 8]) {
            try await check(card, count: count, reached: 0)
            for done in 0...count {
                _ = try harness.library.setLadder(cardID: card.id, done: done).get()
                // Earlier versions let the learner type any number.
                card.learningState?.repeatCount = 99
                try harness.save()
                try await check(card, count: count, reached: done == 0 && card.learningState?.lifecycle == .new ? 0 : min(done + 1, count))
            }
        }

        // The steps of the stack change while the word is in the middle of them.
        _ = try harness.library.setLadder(cardID: words[1].id, done: 2).get()
        _ = try harness.library.saveSteps([120, 172_800], for: own).get()
        try await check(words[1], count: 7, reached: 2)
        _ = try harness.library.saveSteps([120, 300, 7_200, 172_800, 200_000], for: own).get()
        try await check(words[1], count: 10, reached: 4)

        let mistake = LearningEngine.grade(.fresh, grade: .again, rules: .default, at: start).after
        XCTAssertEqual(RepeatLadder(rules: .default, snapshot: mistake).reached, 1, "back at the first bar")
    }

    func testItIsShownWhereTheFingerIs() {
        let fresh = RepeatLadder()
        XCTAssertEqual(fresh.moved(to: 0), fresh, "a word that was never repeated stays so")
        for done in 1..<13 { XCTAssertEqual(fresh.moved(to: done).position, .interval(done)) }
        XCTAssertEqual(fresh.moved(to: 13).position, .finished)
        XCTAssertEqual(fresh.moved(to: 5).moved(to: 0).position, .interval(0))
    }

    func testItTakesTheStepsOfTheStack() {
        let rules = LearningRules(steps: [120, 7_200, 172_800], version: 2)
        let ladder = RepeatLadder(rules: rules, position: .interval(3))
        XCTAssertEqual(ladder.count, 8)
        XCTAssertEqual(ladder.text(1), DurationFormatting.step(7_200))
        XCTAssertEqual(ladder.currentText, DurationFormatting.step(86_400), "the first long-term review")
        XCTAssertEqual(ladder.text(7), L10n.text("1 month"))
        // The steps became fewer in the settings of the stack.
        var snapshot = LearningSnapshot.fresh
        snapshot.lifecycle = .learning
        snapshot.stepIndex = 7
        XCTAssertEqual(RepeatLadder(rules: rules, snapshot: snapshot).current, 2)
    }
}
