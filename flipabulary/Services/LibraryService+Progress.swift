import Foundation
import SwiftData

/// What the learner changes by hand: the place on the ladder, the marks "learned" and "difficult".
extension LibraryService {
    /// Puts the word on another place of its ladder. Going back to where it was brings the old progress back.
    func setLadder(cardID: UUID, done: Int) -> Result<Void, LibraryWriteError> {
        guard let card = card(id: cardID), let stack = card.stack else { return .failure(.missingStack) }
        let rules = stack.effectiveRules(global: preferences.preferences.rules)
        let state = learningState(of: card)
        let before = state.snapshot
        let ladder = RepeatLadder(rules: rules, snapshot: before)
        guard done != ladder.done, (0...ladder.count).contains(done) else { return .success(()) }
        let origin = canRestoreProgress(cardID: cardID) ? progressBeforeMark[cardID] : nil
        var saved = origin ?? ProgressBeforeMark(progress: before, rulesVersion: state.rulesVersion, steps: rules.steps, marked: before)
        if let origin, RepeatLadder(rules: rules, snapshot: origin.restored(for: rules)).done == done {
            state.apply(origin.restored(for: rules), rulesVersion: origin.rulesVersion)
        } else {
            state.apply(
                LearningEngine.moved(before, toDone: done, rules: rules, at: clock.now, calendar: maintenance.calendar),
                rulesVersion: rules.version
            )
        }
        card.updatedAt = clock.now
        if let error = saveError("The learning state could not be saved. %@") { return .failure(error) }
        saved.marked = state.snapshot
        // Back at "fully learned": returning the word to learning from there has nothing to bring back.
        progressBeforeMark[cardID] = saved.marked.isFullyMastered && saved.progress.isFullyMastered ? nil : saved
        maintenance.publishSnapshot()
        return .success(())
    }

    private func learningState(of card: VocabularyCard) -> CardLearningState {
        if let existing = card.learningState { return existing }
        let created = CardLearningState(card: card)
        modelContext.insert(created)
        card.learningState = created
        return created
    }

    func setDifficult(cardID: UUID, isDifficult: Bool) -> Result<Void, LibraryWriteError> {
        guard let card = card(id: cardID) else {
            return .failure(.missingStack)
        }
        card.difficultOverride = isDifficult
        card.updatedAt = clock.now
        if let error = saveError("The word could not be updated. %@") { return .failure(error) }
        maintenance.publishSnapshot()
        return .success(())
    }

    /// True when taking the mark back brings the old progress back. Otherwise the word starts over.
    func canRestoreProgress(cardID: UUID) -> Bool {
        guard let saved = progressBeforeMark[cardID] else { return false }
        return card(id: cardID)?.learningState?.snapshot == saved.marked
    }

    func setFullyLearned(cardID: UUID, mastered: Bool) -> Result<Void, LibraryWriteError> {
        guard let card = card(id: cardID), let stack = card.stack else {
            return .failure(.missingStack)
        }
        let rules = stack.effectiveRules(global: preferences.preferences.rules)
        let state = learningState(of: card)
        let before = state.snapshot
        let beforeRulesVersion = state.rulesVersion
        // Already so, by another window or an answer: a second change would lose what the first one kept.
        guard before.isFullyMastered != mastered else { return .success(()) }
        if mastered {
            state.repeatCount = max(state.repeatCount, rules.correctThreshold)
            state.lifecycle = .learned
            state.stepIndex = rules.steps.count
            state.reviewStageIndex = LearningEngine.decayMilestones.count
            state.learnedAnchor = state.learnedAnchor ?? clock.now
            state.appliedMilestones = Set(LearningEngine.decayMilestones.map(\.index))
            state.nextDueAt = nil
            state.mistakeReturn = false
        } else if canRestoreProgress(cardID: cardID), let saved = progressBeforeMark[cardID] {
            state.apply(saved.restored(for: rules), rulesVersion: saved.rulesVersion)
        } else {
            var reset = LearningSnapshot.fresh
            reset.lifecycle = .learning
            reset.nextDueAt = clock.now.addingTimeInterval(rules.stepInterval(at: 0))
            state.apply(reset, rulesVersion: rules.version)
        }
        card.updatedAt = clock.now
        if let error = saveError("The learning state could not be saved. %@") { return .failure(error) }
        progressBeforeMark[cardID] = mastered
            ? ProgressBeforeMark(progress: before, rulesVersion: beforeRulesVersion, steps: rules.steps, marked: state.snapshot)
            : nil
        maintenance.publishSnapshot()
        return .success(())
    }
}

struct ProgressBeforeMark {
    let progress: LearningSnapshot
    let rulesVersion: Int
    let steps: [TimeInterval]
    /// The state right after the mark. Any later change means that there is nothing to take back.
    var marked: LearningSnapshot

    /// The steps of the stack may have changed meanwhile: go on from the same interval.
    func restored(for rules: LearningRules) -> LearningSnapshot {
        LearningEngine.carried(progress, from: steps, to: rules.steps)
    }
}
