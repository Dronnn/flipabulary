import Foundation

/// The way of a word: the learning steps of its stack, then the long-term reviews. A bar per interval.
struct RepeatLadder: Equatable, Sendable {
    enum Position: Equatable, Sendable {
        case start
        /// The interval that runs now, counted over both parts.
        case interval(Int)
        case finished
    }

    let steps: [TimeInterval]
    let position: Position

    init(rules: LearningRules = .default, position: Position = .start) {
        steps = rules.normalized.steps
        self.position = position
    }

    /// The place comes from the learning stage, not from the repeat counter: that one can be edited by hand.
    init(rules: LearningRules, snapshot: LearningSnapshot) {
        let steps = rules.normalized.steps
        let position: Position = switch snapshot.lifecycle {
        case .new: .start
        case .learning: .interval(min(max(snapshot.stepIndex, 0), steps.count - 1))
        case .learned where snapshot.reviewStageIndex >= LearningEngine.decayMilestones.count: .finished
        case .learned: .interval(steps.count + max(snapshot.reviewStageIndex, 0))
        }
        self.init(rules: rules, position: position)
    }

    var count: Int { steps.count + LearningEngine.decayMilestones.count }

    var current: Int? {
        if case .interval(let index) = position { return index }
        return nil
    }

    /// Bars that are done, the running one not included.
    var done: Int {
        switch position {
        case .start: 0
        case .interval(let index): index
        case .finished: count
        }
    }

    /// The running interval in words, like "1 h".
    var currentText: String? { current.map(text) }

    func text(_ index: Int) -> String {
        if steps.indices.contains(index) { return DurationFormatting.step(steps[index]) }
        let milestones = LearningEngine.decayMilestones
        let milestone = milestones[min(max(index - steps.count, 0), milestones.count - 1)]
        return milestone.days.map { DurationFormatting.step(TimeInterval($0) * 86_400) } ?? L10n.text("1 month")
    }
}
