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
