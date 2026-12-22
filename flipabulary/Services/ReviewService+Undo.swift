import Foundation
import SwiftData

/// What the last answer of a review changed. Kept in memory only: after a restart there is nothing to take back.
struct UndoableAnswer {
    let presentationID: UUID
    let cardID: UUID
    let timestamp: Date
    let before: LearningSnapshot
    let beforeRulesVersion: Int
    let after: LearningSnapshot
    /// The word was new and took a place in the daily limit.
    let usedDailyPlace: Bool
    let queueData: Data?
    let committedPresentationIDsData: Data?
    let goodCount: Int
    let againCount: Int
    let revealed: Bool
    let showingBack: Bool
    let frontSeconds: Double?
    let backSeconds: Double?
}

extension ReviewService {
    func canUndoLastAnswer(in session: ReviewSession) -> Bool {
        undoableCard(in: session) != nil
    }

    /// Nil as well when the word was changed after the answer: that change must not be overwritten.
    private func undoableCard(in session: ReviewSession) -> VocabularyCard? {
        guard let answer = undoableAnswers[session.id],
              let card = library.card(id: answer.cardID),
              card.stack?.id == session.stackID,
              card.learningState?.snapshot == answer.after else { return nil }
        return card
    }

    /// Takes back the last answer: the word, the counters, the history and the daily limit are as before,
    /// and the card is asked again. Also from the waiting screen and the summary.
    func undoLastAnswer(in session: ReviewSession) -> Bool {
        guard let answer = undoableAnswers[session.id],
              let card = undoableCard(in: session),
              let state = card.learningState else { return false }
        let now = clock.now

        state.apply(answer.before, rulesVersion: answer.beforeRulesVersion)
        state.totalGrades = max(0, state.totalGrades - 1)
        card.updatedAt = now
        if answer.usedDailyPlace {
            maintenance.dailyRecord(stackID: session.stackID, now: answer.timestamp).cardIDs.remove(card.id)
        }
        let presentationID = answer.presentationID
        let events = FetchDescriptor<ReviewEvent>(predicate: #Predicate { $0.presentationID == presentationID })
        for event in (try? modelContext.fetch(events)) ?? [] {
            modelContext.delete(event)
        }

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

        guard saveSilently() else { return false }
        undoableAnswers[session.id] = nil
        hasUnpublishedAnswers = true
        return true
    }
}
