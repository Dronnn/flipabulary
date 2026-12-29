import Foundation
import SwiftData

/// What the last answer of a review changed. Kept in memory only: after a restart there is nothing to take back.
struct UndoableAnswer {
    let presentationID: UUID
    let cardID: UUID
    let before: LearningSnapshot
    let beforeRulesVersion: Int
    let after: LearningSnapshot
    /// The learning steps that the numbers in `before` count.
    let steps: [TimeInterval]
    /// The day whose limit the new word took a place in. Nil when it took none.
    let dailyScopeKey: String?
    let queueData: Data?
    let committedPresentationIDsData: Data?
    let goodCount: Int
    let againCount: Int
    let revealed: Bool
    let showingBack: Bool
    let frontSeconds: Double?
    let backSeconds: Double?

    /// Called before the answer changes the review.
    init(
        presentationID: UUID, cardID: UUID, before: LearningSnapshot, beforeRulesVersion: Int, after: LearningSnapshot,
        steps: [TimeInterval], dailyScopeKey: String?, session: ReviewSession
    ) {
        self.presentationID = presentationID
        self.cardID = cardID
        self.before = before
        self.beforeRulesVersion = beforeRulesVersion
        self.after = after
        self.steps = steps
        self.dailyScopeKey = dailyScopeKey
        queueData = session.queueData
        committedPresentationIDsData = session.committedPresentationIDsData
        goodCount = session.goodCount
        againCount = session.againCount
        revealed = session.revealed
        showingBack = session.showingBack
        frontSeconds = session.currentFrontSeconds
        backSeconds = session.currentBackSeconds
    }
}

extension ReviewService {
    func canUndoLastAnswer(in session: ReviewSession) -> Bool {
        undoableCard(in: session) != nil
    }

    /// Nil as well when the word was changed after the answer: that change must not be overwritten.
    private func undoableCard(in session: ReviewSession) -> VocabularyCard? {
        guard let answer = undoableAnswers[session.id],
              let card = library.card(id: answer.cardID),
              let stack = card.stack, stack.id == session.stackID else { return nil }
        let after = LearningEngine.carried(answer.after, from: answer.steps, to: stack.steps)
        return card.learningState?.snapshot == after ? card : nil
    }

    /// Takes back the last answer: the word, the counters, the history and the daily limit are as before,
    /// and the card is asked again. Also from the waiting screen and the summary.
    func undoLastAnswer(in session: ReviewSession) -> Bool {
        guard let answer = undoableAnswers[session.id],
              let card = undoableCard(in: session),
              let state = card.learningState else { return false }
        let now = clock.now
        // Read first: without the answer at hand nothing may be taken back.
        let presentationID = answer.presentationID
        let events = FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.presentationID == presentationID })
        guard let answers = try? modelContext.fetch(events), !answers.isEmpty else { return false }
        var admission: DailyAdmissionRecord?
        if let scopeKey = answer.dailyScopeKey {
            let records = FetchDescriptor<DailyAdmissionRecord>(predicate: #Predicate { $0.scopeKey == scopeKey })
            guard let found = try? modelContext.fetch(records) else { return false }
            admission = found.first
        }

        var before = answer.before
        let hasNewSteps = card.stack.map { $0.steps != answer.steps } ?? false
        if hasNewSteps, let steps = card.stack?.steps {
            // The steps were changed after the answer: the same interval has another number now.
            before = LearningEngine.carried(before, from: answer.steps, to: steps)
            session.setSteps(steps)
        }
        state.apply(before, rulesVersion: answer.beforeRulesVersion)
        state.totalGrades = max(0, state.totalGrades - 1)
        card.updatedAt = now
        admission?.cardIDs.remove(card.id)
        answers.forEach(modelContext.delete)

        session.status = .active
        session.endedAt = nil
        session.queueData = answer.queueData
        session.committedPresentationIDsData = answer.committedPresentationIDsData
        session.goodCount = answer.goodCount
        session.againCount = answer.againCount
        session.currentPresentationID = answer.presentationID
        session.revealed = answer.revealed
        session.showingBack = answer.showingBack
        session.currentFrontSeconds = answer.frontSeconds
        session.currentBackSeconds = answer.backSeconds
        session.currentFaceStartedAt = now
        session.activeReviewStartedAt = session.activeReviewStartedAt ?? now
        session.lastActiveAt = now
        if hasNewSteps {
            // The words that wait here have other dates since then.
            let waiting = session.queue().presentations.filter { $0.isRetry && $0.gradedAt == nil }.map(\.cardID)
            guard let cards = try? library.cards(ids: waiting) else {
                modelContext.rollback()
                return false
            }
            session.moveRetries(
                to: Dictionary(cards.compactMap { card in card.snapshot.nextDueAt.map { (card.id, $0) } }, uniquingKeysWith: { first, _ in first }), now: now
            )
        }

        guard saveSilently() else { return false }
        advanceIfPossible(session)
        undoableAnswers[session.id] = nil
        hasUnpublishedAnswers = true
        return true
    }
}
