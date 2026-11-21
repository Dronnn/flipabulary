import XCTest
@testable import flipabulary

/// Edge cases of the agreed learning model: any number of user steps, one-time decay per long stage,
/// the monthly review as the final return, and Again restarting from the first step.
final class LearningEdgeCaseTests: XCTestCase {
    private let start = testDate("2026-11-07T10:00:00Z")
    private var calendar: Calendar { testCalendar() }

    private func grade(_ state: LearningSnapshot, _ grade: ReviewGrade, at date: Date, rules: LearningRules) -> LearningSnapshot {
        LearningEngine.grade(state, grade: grade, rules: rules, at: date, calendar: calendar).after
    }

    private func learned(rules: LearningRules) throws -> LearningSnapshot {
        var state = grade(.fresh, .good, at: start, rules: rules)
        while state.lifecycle == .learning {
            state = grade(state, .good, at: try XCTUnwrap(state.nextDueAt), rules: rules)
        }
        return state
    }

    private func mastered(rules: LearningRules = .default) throws -> LearningSnapshot {
        var state = try learned(rules: rules)
        while let due = state.nextDueAt {
            state = grade(state, .good, at: due, rules: rules)
        }
        return state
    }

    func testFiftyFiveCustomStepsMustAllBeCompletedBeforeLongReviews() throws {
        let steps = (1...55).map { TimeInterval($0 * 60) }
        let rules = LearningRules(steps: steps, version: 1)
        XCTAssertEqual(rules.normalized.steps, steps)
        XCTAssertEqual(rules.correctThreshold, 56)

        var state = grade(.fresh, .good, at: start, rules: rules)
        for index in 0..<steps.count {
            XCTAssertEqual(state.lifecycle, .learning, "step \(index)")
            XCTAssertEqual(state.stepIndex, index)
            let due = try XCTUnwrap(state.nextDueAt)
            // An early Good one second before the step is due changes nothing but the answer time.
            let early = grade(state, .good, at: due.addingTimeInterval(-1), rules: rules)
            XCTAssertEqual(early.stepIndex, state.stepIndex)
            XCTAssertEqual(early.repeatCount, state.repeatCount)
            XCTAssertEqual(early.nextDueAt, state.nextDueAt)
            state = grade(state, .good, at: due, rules: rules)
        }
        XCTAssertEqual(state.lifecycle, .learned)
        XCTAssertEqual(state.repeatCount, 56)
        XCTAssertEqual(state.reviewStageIndex, 0)
    }

    func testSingleStepNeedsTheFirstAnswerAndOneDelayedAnswer() throws {
        let rules = LearningRules(steps: [600], version: 1)
        let first = grade(.fresh, .good, at: start, rules: rules)
        XCTAssertEqual(first.lifecycle, .learning)
        XCTAssertEqual(first.nextDueAt, start.addingTimeInterval(600))
        let second = grade(first, .good, at: start.addingTimeInterval(600), rules: rules)
        XCTAssertEqual(second.lifecycle, .learned)
        XCTAssertEqual(second.repeatCount, 2)
        XCTAssertEqual(second.nextDueAt, calendar.date(byAdding: .day, value: 1, to: start.addingTimeInterval(600)))
    }

    func testShortStepsNeverDecayHoweverOverdue() throws {
        var state = grade(.fresh, .good, at: start, rules: .default)
        state = grade(state, .good, at: try XCTUnwrap(state.nextDueAt), rules: .default)
        let monthsLater = start.addingTimeInterval(86_400 * 90)
        let reconciled = LearningEngine.reconcileDecay(state, rules: .default, at: monthsLater, calendar: calendar).after
        XCTAssertEqual(reconciled, state)
        XCTAssertTrue(LearningEngine.isDue(state, at: monthsLater))
    }

    func testEachLongStageDecaysExactlyOnceAcrossManyAppOpens() throws {
        var state = try learned(rules: .default)
        let count = state.repeatCount
        let due = try XCTUnwrap(state.nextDueAt)
        let offsets: [TimeInterval] = [0, 1, 3_600, 86_400, 86_400 * 40]
        for offset in offsets {
            state = LearningEngine.reconcileDecay(state, rules: .default, at: due.addingTimeInterval(offset), calendar: calendar).after
            XCTAssertEqual(state.repeatCount, count - 1, "offset \(offset)")
            XCTAssertEqual(state.reviewStageIndex, 0, "an unanswered stage is never skipped")
            XCTAssertEqual(state.nextDueAt, due)
        }
        // Before the next stage is due, nothing decays even across many opens.
        state = grade(state, .good, at: due, rules: .default)
        let nextDue = try XCTUnwrap(state.nextDueAt)
        let beforeNext = LearningEngine.reconcileDecay(state, rules: .default, at: nextDue.addingTimeInterval(-1), calendar: calendar).after
        XCTAssertEqual(beforeNext, state)
    }

    func testMonthlyGoodMastersForeverAndLaterTimeNeverDecaysOrSchedules() throws {
        let state = try mastered()
        XCTAssertTrue(state.isFullyMastered)
        XCTAssertNil(state.nextDueAt)
        XCTAssertEqual(state.reviewStageIndex, LearningEngine.decayMilestones.count)
        let yearsLater = start.addingTimeInterval(86_400 * 365 * 5)
        XCTAssertEqual(LearningEngine.reconcileDecay(state, rules: .default, at: yearsLater, calendar: calendar).after, state)
        XCTAssertFalse(LearningEngine.isDue(state, at: yearsLater))

        // Manual practice Good on a mastered card keeps it mastered.
        let practiced = grade(state, .good, at: yearsLater, rules: .default)
        XCTAssertTrue(practiced.isFullyMastered)
        XCTAssertEqual(practiced.repeatCount, state.repeatCount)
    }

    func testAgainOnMasteredCardRestartsLearning() throws {
        let state = try mastered()
        let at = start.addingTimeInterval(86_400 * 400)
        let restarted = grade(state, .again, at: at, rules: .default)
        XCTAssertEqual(restarted.lifecycle, .learning)
        XCTAssertEqual(restarted.repeatCount, 0)
        XCTAssertEqual(restarted.stepIndex, 0)
        XCTAssertEqual(restarted.reviewStageIndex, 0)
        XCTAssertEqual(restarted.appliedMilestones, [])
        XCTAssertEqual(restarted.nextDueAt, at.addingTimeInterval(60))
        XCTAssertFalse(restarted.isFullyMastered)
    }

    func testAgainOnNewCardStartsLearningAtTheFirstStep() {
        let state = grade(.fresh, .again, at: start, rules: .default)
        XCTAssertEqual(state.lifecycle, .learning)
        XCTAssertEqual(state.repeatCount, 0)
        XCTAssertEqual(state.stepIndex, 0)
        XCTAssertTrue(state.mistakeReturn)
        XCTAssertEqual(state.nextDueAt, start.addingTimeInterval(60))
    }

    func testShorteningStepsWhileACardIsBeyondThemGraduatesSafely() throws {
        var state = grade(.fresh, .good, at: start, rules: .default)
        for _ in 0..<5 {
            state = grade(state, .good, at: try XCTUnwrap(state.nextDueAt), rules: .default)
        }
        XCTAssertEqual(state.stepIndex, 5)
        let shorter = LearningRules(steps: [60, 600], version: 1)
        XCTAssertEqual(shorter.stepInterval(at: 5), 600, "out-of-range indexes clamp to the last step")
        let next = grade(state, .good, at: try XCTUnwrap(state.nextDueAt), rules: shorter)
        XCTAssertEqual(next.lifecycle, .learned)
        XCTAssertEqual(next.reviewStageIndex, 0)
        XCTAssertNotNil(next.nextDueAt)
    }

    func testLengtheningStepsKeepsTheCardOnItsCurrentStep() throws {
        let short = LearningRules(steps: [60, 600], version: 1)
        var state = grade(.fresh, .good, at: start, rules: short)
        state = grade(state, .good, at: try XCTUnwrap(state.nextDueAt), rules: short)
        XCTAssertEqual(state.stepIndex, 1)
        let longer = LearningRules(steps: [60, 600, 3_600, 86_400], version: 1)
        let due = try XCTUnwrap(state.nextDueAt)
        let next = grade(state, .good, at: due, rules: longer)
        XCTAssertEqual(next.lifecycle, .learning)
        XCTAssertEqual(next.stepIndex, 2)
        XCTAssertEqual(next.nextDueAt, due.addingTimeInterval(3_600))
    }

    func testDecayClampsAtZeroAndGoodStillAdvancesTheStage() throws {
        var state = try learned(rules: .default)
        state.repeatCount = 0
        let due = try XCTUnwrap(state.nextDueAt)
        let decayed = LearningEngine.reconcileDecay(state, rules: .default, at: due, calendar: calendar).after
        XCTAssertEqual(decayed.repeatCount, 0)
        let answered = grade(decayed, .good, at: due, rules: .default)
        XCTAssertEqual(answered.repeatCount, 1)
        XCTAssertEqual(answered.reviewStageIndex, 1)
    }

    func testLongStageDatesFollowTheCalendarFromEachAnswer() throws {
        var state = try learned(rules: .default)
        var anchor = try XCTUnwrap(state.lastGradedAt)
        let expected: [DateComponents] = [
            DateComponents(day: 1), DateComponents(day: 3), DateComponents(day: 7),
            DateComponents(day: 14), DateComponents(month: 1)
        ]
        for (index, components) in expected.enumerated() {
            let due = try XCTUnwrap(state.nextDueAt)
            XCTAssertEqual(due, calendar.date(byAdding: components, to: anchor), "stage \(index)")
            anchor = due.addingTimeInterval(TimeInterval(index * 1_000))
            state = grade(state, .good, at: anchor, rules: .default)
        }
        XCTAssertTrue(state.isFullyMastered)
    }
}
