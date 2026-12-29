import Foundation

struct DecayMilestone: Hashable, Sendable {
    let index: Int
    let days: Int?
    let months: Int?
}

enum LearningEngine {
    static let decayMilestones: [DecayMilestone] = [
        DecayMilestone(index: 0, days: 1, months: nil),
        DecayMilestone(index: 1, days: 3, months: nil),
        DecayMilestone(index: 2, days: 7, months: nil),
        DecayMilestone(index: 3, days: 14, months: nil),
        DecayMilestone(index: 4, days: nil, months: 1)
    ]

    // MARK: Grade transitions

    static func grade(
        _ snapshot: LearningSnapshot,
        grade: ReviewGrade,
        rules inputRules: LearningRules,
        at date: Date,
        calendar: Calendar = .current
    ) -> LearningTransition {
        let rules = inputRules.normalized
        var after = reconcileDecay(snapshot, rules: rules, at: date, calendar: calendar).after
        after.lastGradedAt = date

        if grade == .again {
            after = .fresh
            after.lifecycle = .learning
            after.lastGradedAt = date
            after.nextDueAt = date.addingTimeInterval(rules.stepInterval(at: 0))
            after.mistakeReturn = true
        } else if snapshot.lifecycle == .new {
            after.lifecycle = .learning
            after.repeatCount = 1
            after.stepIndex = 0
            after.nextDueAt = date.addingTimeInterval(rules.stepInterval(at: 0))
        } else if isDue(after, at: date) {
            after.repeatCount += 1
            after.mistakeReturn = false
            if after.lifecycle == .learning {
                let nextStep = after.stepIndex + 1
                if nextStep < rules.steps.count {
                    after.stepIndex = nextStep
                    after.nextDueAt = date.addingTimeInterval(rules.stepInterval(at: nextStep))
                } else {
                    after.lifecycle = .learned
                    after.stepIndex = rules.steps.count
                    after.reviewStageIndex = 0
                    after.learnedAnchor = date
                    after.appliedMilestones = []
                    after.nextDueAt = milestoneDate(index: 0, anchor: date, calendar: calendar)
                }
            } else {
                after.reviewStageIndex += 1
                after.learnedAnchor = date
                after.nextDueAt = milestoneDate(index: after.reviewStageIndex, anchor: date, calendar: calendar)
            }
        }

        return LearningTransition(
            before: snapshot,
            after: after,
            becameLearned: snapshot.lifecycle != .learned && after.lifecycle == .learned,
            returnedFromLearned: snapshot.lifecycle == .learned && after.lifecycle == .learning
        )
    }

    /// Where a word that waits for the interval `index` of the old steps stands in the new ones: at the longest
    /// interval that is not longer, so no new interval after it is skipped and none before it is repeated.
    static func stepIndex(_ index: Int, from old: [TimeInterval], to new: [TimeInterval]) -> Int {
        guard old.indices.contains(index) else { return index }
        return new.lastIndex { $0 <= old[index] } ?? 0
    }

    /// The same word under other steps. When all of them are longer than the interval it waits for,
    /// the first one runs instead, from the same moment: otherwise it would be skipped.
    static func carried(_ snapshot: LearningSnapshot, from old: [TimeInterval], to new: [TimeInterval]) -> LearningSnapshot {
        guard snapshot.lifecycle == .learning, old != new, old.indices.contains(snapshot.stepIndex) else { return snapshot }
        var after = snapshot
        after.stepIndex = stepIndex(snapshot.stepIndex, from: old, to: new)
        if let first = new.first, first > old[snapshot.stepIndex] {
            after.nextDueAt = snapshot.nextDueAt?.addingTimeInterval(first - old[snapshot.stepIndex])
        }
        return after
    }

    /// The learner puts the word on another place of its ladder: so many intervals are done, the next one runs from now.
    static func moved(
        _ snapshot: LearningSnapshot,
        toDone done: Int,
        rules inputRules: LearningRules,
        at date: Date,
        calendar: Calendar = .current
    ) -> LearningSnapshot {
        let rules = inputRules.normalized
        var after = LearningSnapshot.fresh
        after.lastGradedAt = snapshot.lastGradedAt
        // As after answers: the first one starts the first interval.
        after.repeatCount = done + 1
        guard done >= rules.steps.count else {
            after.lifecycle = .learning
            after.stepIndex = max(0, done)
            after.nextDueAt = date.addingTimeInterval(rules.stepInterval(at: after.stepIndex))
            return after
        }
        after.lifecycle = .learned
        after.stepIndex = rules.steps.count
        after.reviewStageIndex = min(done - rules.steps.count, decayMilestones.count)
        after.learnedAnchor = date
        after.appliedMilestones = Set(0..<after.reviewStageIndex)
        after.nextDueAt = milestoneDate(index: after.reviewStageIndex, anchor: date, calendar: calendar)
        return after
    }

    // MARK: Due review decay

    /// A long review decays once when due. Only an answer can move to the next stage.
    static func reconcileDecay(
        _ snapshot: LearningSnapshot,
        rules: LearningRules,
        at date: Date,
        calendar: Calendar = .current
    ) -> LearningTransition {
        var after = snapshot
        if snapshot.lifecycle == .learned,
           snapshot.reviewStageIndex < decayMilestones.count,
           isDue(snapshot, at: date),
           !snapshot.appliedMilestones.contains(snapshot.reviewStageIndex) {
            after.repeatCount = max(0, snapshot.repeatCount - 1)
            after.appliedMilestones.insert(snapshot.reviewStageIndex)
        }
        return LearningTransition(before: snapshot, after: after, becameLearned: false, returnedFromLearned: false)
    }

    static func milestoneDate(index: Int, anchor: Date, calendar: Calendar) -> Date? {
        guard decayMilestones.indices.contains(index) else { return nil }
        let milestone = decayMilestones[index]
        return calendar.date(byAdding: DateComponents(month: milestone.months, day: milestone.days), to: anchor)
    }

    static func isDue(_ snapshot: LearningSnapshot, at date: Date) -> Bool {
        isDue(snapshot.lifecycle, nextDueAt: snapshot.nextDueAt, at: date)
    }

    private static func isDue(_ lifecycle: CardLifecycle, nextDueAt: Date?, at date: Date) -> Bool {
        switch lifecycle {
        case .new: false
        case .learning: (nextDueAt ?? .distantPast) <= date
        case .learned: nextDueAt.map { $0 <= date } ?? false
        }
    }

    // MARK: Session admission

    struct QueueCandidate: Hashable, Sendable {
        var id: UUID
        var lifecycle: CardLifecycle
        var nextDueAt: Date?
        var createdAt: Date

        func isDue(at date: Date) -> Bool { LearningEngine.isDue(lifecycle, nextDueAt: nextDueAt, at: date) }

        /// The longest waiting first, then the oldest. A new word waits for no date.
        func comes(before other: QueueCandidate) -> Bool {
            let mine = (waitsSince, createdAt), others = (other.waitsSince, other.createdAt)
            return mine == others ? id.uuidString < other.id.uuidString : mine < others
        }

        private var waitsSince: Date { lifecycle == .new ? .distantPast : nextDueAt ?? .distantPast }
    }

    struct QueueResult: Equatable, Sendable {
        var admittedIDs: [UUID]
        var learningCount: Int
        var newCount: Int
    }

    static func buildQueue(
        candidates: [QueueCandidate],
        cardsPerSession: Int,
        newCardsPerDay: Int,
        consumedNewCardIDs: Set<UUID>,
        shuffle: Bool,
        seed: UInt64,
        now: Date
    ) -> QueueResult {
        let capacity = min(max(cardsPerSession, 1), 100)
        var due = candidates.filter { $0.isDue(at: now) }.sorted { $0.comes(before: $1) }
        let allowed = max(0, min(max(newCardsPerDay, 0), 100) - consumedNewCardIDs.count)
        let newCount = min(allowed, max(0, capacity - due.count))
        // A large stack is put in order only when a new word can come.
        var new = newCount == 0 ? [] : candidates.filter { $0.lifecycle == .new }.sorted { $0.comes(before: $1) }
        if shuffle {
            var generator = SeededGenerator(seed: seed)
            due.shuffle(using: &generator)
            new.shuffle(using: &generator)
        }
        let admittedDue = due.prefix(capacity)
        let admittedNew = new.prefix(newCount)
        return QueueResult(
            admittedIDs: (admittedDue + admittedNew).map(\.id),
            learningCount: admittedDue.count,
            newCount: admittedNew.count
        )
    }

    static func retryDueAt(now: Date, rules: LearningRules) -> Date {
        now.addingTimeInterval(rules.stepInterval(at: 0))
    }

    static let maximumRetryPresentations = 3
}

// MARK: - Deterministic RNG

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
