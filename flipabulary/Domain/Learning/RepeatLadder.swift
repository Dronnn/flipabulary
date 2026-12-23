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
    private(set) var position: Position

    init(rules: LearningRules = .default, position: Position = .start) {
        steps = rules.normalized.steps
        self.position = position
    }

    /// The place comes from the learning stage, not from the repeat counter: that one can be edited by hand.
    init(rules: LearningRules, snapshot: LearningSnapshot) {
        self.init(rules: rules, lifecycle: snapshot.lifecycle, stepIndex: snapshot.stepIndex, stage: snapshot.reviewStageIndex)
    }

    init(rules: LearningRules, lifecycle: CardLifecycle, stepIndex: Int, stage: Int) {
        let count = rules.normalized.steps.count
        let position: Position = switch lifecycle {
        case .new: .start
        case .learning: .interval(min(max(stepIndex, 0), count - 1))
        case .learned where stage >= LearningEngine.decayMilestones.count: .finished
        case .learned: .interval(count + max(stage, 0))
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

    /// Coloured bars, the running one included: the "3" of "3 of 13" in the lists, on the card and in the widgets.
    var reached: Int { current.map { $0 + 1 } ?? done }

    /// The same ladder with this number of intervals done.
    func moved(to done: Int) -> RepeatLadder {
        var ladder = self
        if done != self.done { ladder.position = done == count ? .finished : .interval(done) }
        return ladder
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
