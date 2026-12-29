import Foundation
import SwiftData

enum ReviewStartResult: Sendable {
    case started(UUID)
    case needsScope([StackDisplayModel])
    case empty(nextDueAt: Date?)
    case failure(String)
}

enum ReviewGradeResult: Equatable, Sendable {
    case advanced
    case waiting(nextRetryAt: Date)
    case completed
    case skipped(String?)
    case duplicate
    case failure(String)
}

@MainActor
final class ReviewService {
    let modelContext: ModelContext
    let preferences: PreferencesStore
    let library: LibraryService
    let maintenance: MaintenanceService
    let clock: DateProviding
    var calendar: Calendar
    let seedProvider: () -> UInt64

    var hasUnpublishedAnswers = false
    /// The clocks of reviews that were left or opened while nothing could be saved. Until the next save works they
    /// outlive every rollback: otherwise the time away would count.
    private var unsavedClocks: [UUID: ReviewClocks] = [:]
    /// The last answer of each open review, until the next one.
    var undoableAnswers: [UUID: UndoableAnswer] = [:]
    /// Test hook. When set, replaces the SwiftData save step so retry/failure paths can be verified.
    var saveOverride: (() throws -> Void)?

    init(
        modelContext: ModelContext,
        preferences: PreferencesStore,
        library: LibraryService,
        maintenance: MaintenanceService,
        clock: DateProviding = SystemClock(),
        calendar: Calendar = .autoupdatingCurrent,
        seedProvider: @escaping () -> UInt64 = { UInt64.random(in: 1...UInt64.max) }
    ) {
        self.modelContext = modelContext
        self.preferences = preferences
        self.library = library
        self.maintenance = maintenance
        self.clock = clock
        self.calendar = calendar
        self.seedProvider = seedProvider
    }

    // MARK: Lookup

    func session(id: UUID) -> ReviewSession? {
        let descriptor = FetchDescriptor<ReviewSession>(predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first
    }

    func latestActiveSession(besides excluded: Set<UUID> = []) -> ReviewSession? {
        activeSessions().first { !excluded.contains($0.id) }
    }

    /// The unfinished review that a start in this scope goes on with. A review of one word is not one.
    func unfinishedReview(scopeID: UUID?, besides excluded: Set<UUID> = []) -> ReviewSession? {
        activeSessions().first { session in
            session.singleCardID == nil
                && !excluded.contains(session.id)
                && (scopeID == nil || session.stackID == scopeID)
        }
    }

    /// Active sessions, newest first. Finished sessions are kept for statistics, so never fetch them all.
    func activeSessions() -> [ReviewSession] {
        let active = ReviewSessionStatus.active.rawValue
        let descriptor = FetchDescriptor<ReviewSession>(
            predicate: #Predicate { $0.statusRaw == active },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    // MARK: Starting

    /// `openElsewhere`: reviews that other windows show. They go on.
    func requestReview(scopeID: UUID?, singleCardID: UUID? = nil, keeping openElsewhere: Set<UUID> = []) -> ReviewStartResult {
        maintenance.reconcileDecay()

        if let singleCardID {
            guard let card = library.card(id: singleCardID), let stack = card.stack else {
                return .failure("This card is no longer available.")
            }
            return startSession(stack: stack, singleCard: card, keeping: openElsewhere)
        }

        if let scopeID {
            guard let stack = library.stack(id: scopeID) else {
                return .failure("This stack is no longer available.")
            }
            return startSession(stack: stack, keeping: openElsewhere)
        }

        let eligible = (maintenance.stackDisplays() ?? []).filter { $0.dueCount > 0 }
        if eligible.isEmpty {
            return .empty(nextDueAt: maintenance.nextDueDate(scopeID: nil))
        }
        if eligible.count == 1, let stack = library.stack(id: eligible[0].id) {
            return startSession(stack: stack, keeping: openElsewhere)
        }
        return .needsScope(eligible)
    }

    private func startSession(stack: VocabularyStack, singleCard: VocabularyCard? = nil, keeping openElsewhere: Set<UUID>) -> ReviewStartResult {
        let now = clock.now
        let seed = seedProvider()
        let config = stack.makeSessionConfig(globalRules: preferences.preferences.rules, seed: seed)

        let admittedIDs: [UUID]
        do {
            admittedIDs = try singleCard.map { [$0.id] } ?? maintenance.sessionQueue(of: stack, config: config, now: now)
        } catch {
            return .failure(L10n.format("The review session could not be started. %@", error.localizedDescription))
        }

        guard !admittedIDs.isEmpty else {
            return .empty(nextDueAt: maintenance.nextDueDate(scopeID: stack.id))
        }

        let presentations = admittedIDs.map {
            ReviewPresentation(
                id: UUID(),
                cardID: $0,
                isRetry: false,
                retryNumber: 0,
                availableAt: now,
                gradedAt: nil,
                translationFirst: config.nextShowsTranslationFirst()
            )
        }
        let queue = ReviewQueueEnvelope(
            presentations: presentations,
            admittedCardIDs: admittedIDs,
            retryCounts: [:],
            nextRetryAt: nil
        )
        let session = ReviewSession(
            stackID: stack.id,
            startedAt: now,
            config: config,
            queue: queue,
            singleCardID: singleCard?.id
        )
        resetFaceTiming(session, now: now)
        // Replaced: an unfinished review of one word, and one of the same words. The review of another stack
        // stays unfinished and is offered again, so nothing the learner started ends silently.
        let replaced = activeSessions().filter { old in
            !openElsewhere.contains(old.id) && (old.singleCardID != nil || (singleCard == nil && old.stackID == stack.id))
        }
        replaced.forEach { markEnded($0, now: now) }
        modelContext.insert(session)
        do {
            try persist()
        } catch {
            undoChanges()
            return .failure(L10n.format("The review session could not be started. %@", error.localizedDescription))
        }
        replaced.forEach { undoableAnswers[$0.id] = nil }
        return .started(session.id)
    }

    // MARK: Current content

    func currentCard(for session: ReviewSession) -> VocabularyCard? {
        guard let presentation = session.currentPresentation() else { return nil }
        return library.card(id: presentation.cardID)
    }

    /// Changes the visible face without creating an answer event.
    func setShowingBack(_ session: ReviewSession, showing: Bool) -> Bool {
        guard session.status == .active, session.currentPresentationID != nil else { return false }
        if session.showingBack != showing {
            accumulateFace(in: session, now: clock.now)
            session.showingBack = showing
            session.currentFaceStartedAt = clock.now
        }
        if showing {
            session.revealed = true
        }
        session.lastActiveAt = clock.now
        return saveSilently()
    }

    // MARK: Grading

    func grade(_ session: ReviewSession, grade: ReviewGrade, allowUnrevealed: Bool = false, expectedPresentationID: UUID? = nil) -> ReviewGradeResult {
        let now = clock.now
        guard session.status == .active else { return .completed }
        guard (session.revealed && session.showingBack) || allowUnrevealed else { return .failure("Show the answer before rating this card.") }
        guard let presentation = session.currentPresentation() else { return .completed }
        if let expectedPresentationID, presentation.id != expectedPresentationID { return .duplicate }
        if session.committedPresentationIDs.contains(presentation.id) {
            return .duplicate
        }
        guard let config = session.config else {
            return .failure("This session is missing its saved settings.")
        }
        // Only a stack that is really gone ends the review, not one that cannot be read right now.
        let found: VocabularyCard?, dailyRecord: DailyAdmissionRecord
        do {
            guard try library.findStack(id: session.stackID) != nil else {
                return endSession(session) ? .completed : .failure("The session could not be updated.")
            }
            found = try library.findCard(id: presentation.cardID)
            dailyRecord = try maintenance.dailyRecord(stackID: session.stackID, now: now)
        } catch {
            return .failure(L10n.format("The rating could not be saved. Nothing was lost. %@", error.localizedDescription))
        }
        guard let card = found else {
            return skipCurrent(session, reason: "A deleted card was skipped.")
        }
        var queue = session.queue()
        guard isAvailable(presentation, card: card, in: session, answered: queue.answered) else {
            return skipCurrent(session, reason: nil)
        }

        let before = card.snapshot
        let takesDailyPlace = before.lifecycle == .new && !dailyRecord.cardIDs.contains(card.id)
        if session.singleCardID == nil, takesDailyPlace, dailyRecord.cardIDs.count >= config.newCardsPerDay {
            return skipCurrent(session, reason: "Today's new-card limit is reached. The remaining new cards stay in your library.")
        }

        let beforeRulesVersion = card.learningState?.rulesVersion ?? config.rules.version
        let state = card.learningState ?? newState(of: card)
        let transition = LearningEngine.grade(before, grade: grade, rules: config.rules, at: now, calendar: calendar)
        state.apply(transition.after, rulesVersion: config.rules.version)
        state.totalGrades += 1
        if takesDailyPlace { dailyRecord.record(card.id) }
        card.updatedAt = now

        accumulateFace(in: session, now: now)
        let undoable = UndoableAnswer(
            presentationID: presentation.id, cardID: card.id, before: before, beforeRulesVersion: beforeRulesVersion, after: state.snapshot,
            steps: config.rules.steps, dailyScopeKey: takesDailyPlace ? dailyRecord.scopeKey : nil, session: session
        )
        modelContext.insert(ReviewEvent(
            presentationID: presentation.id,
            sessionID: session.id,
            cardID: card.id,
            grade: grade,
            timestamp: now,
            beforeRepeatCount: transition.before.repeatCount,
            afterRepeatCount: transition.after.repeatCount,
            beforeLifecycle: transition.before.lifecycle,
            afterLifecycle: transition.after.lifecycle,
            rulesVersion: config.rules.version,
            card: card,
            frontSeconds: session.currentFrontSeconds ?? 0,
            backSeconds: session.currentBackSeconds ?? 0
        ))

        queue.markAnswered(presentation.id, at: now)
        if grade == .again {
            addRetry(of: card.id, to: &queue, config: config, now: now)
            session.againCount += 1
        } else {
            session.goodCount += 1
        }
        session.addCommittedPresentationID(presentation.id)
        selectNext(in: session, queue: &queue, now: now)
        session.store(queue: queue)
        session.lastActiveAt = now
        session.revealed = false
        session.showingBack = false

        do {
            try persist()
        } catch {
            undoChanges()
            return .failure(L10n.format("The rating could not be saved. Nothing was lost. %@", error.localizedDescription))
        }

        undoableAnswers[session.id] = undoable
        hasUnpublishedAnswers = true
        return result(in: session, queue: queue) ?? .advanced
    }

    private func newState(of card: VocabularyCard) -> CardLearningState {
        let state = CardLearningState(card: card)
        modelContext.insert(state)
        card.learningState = state
        return state
    }

    /// A word answered Again comes once more in the same review, a few times at most.
    private func addRetry(of cardID: UUID, to queue: inout ReviewQueueEnvelope, config: SessionConfig, now: Date) {
        let retries = queue.retryCounts[cardID, default: 0]
        guard retries < LearningEngine.maximumRetryPresentations else { return }
        queue.retryCounts[cardID] = retries + 1
        queue.presentations.append(
            ReviewPresentation(
                id: UUID(),
                cardID: cardID,
                isRetry: true,
                retryNumber: retries + 1,
                availableAt: LearningEngine.retryDueAt(now: now, rules: config.rules),
                gradedAt: nil,
                translationFirst: config.nextShowsTranslationFirst()
            )
        )
    }

    /// Nil when there is a next word.
    private func result(in session: ReviewSession, queue: ReviewQueueEnvelope) -> ReviewGradeResult? {
        if session.status == .completed {
            publishAnswers()
            return .completed
        }
        guard session.currentPresentationID == nil else { return nil }
        return queue.nextRetryAt.map { .waiting(nextRetryAt: $0) }
    }

    func repair(_ session: ReviewSession) {
        guard session.status == .active else { return }
        do {
            guard try library.findStack(id: session.stackID) != nil else {
                endSession(session)
                return
            }
        } catch {
            // Cannot be read right now: the review stays as it is.
            return
        }
        guard let presentation = session.currentPresentation() else {
            var queue = session.queue()
            selectNext(in: session, queue: &queue, now: clock.now)
            session.store(queue: queue)
            _ = saveSilently()
            return
        }
        var queue = session.queue()
        if !isAvailable(presentation, in: session, queue: queue) {
            _ = skipCurrent(session, reason: nil)
        } else if removeUnavailable(from: &queue, in: session) {
            session.store(queue: queue)
            _ = saveSilently()
        }
    }

    /// A word moved to another stack leaves the session: it is learned there, by that stack's rules and limit.
    private func belongs(_ card: VocabularyCard, to session: ReviewSession) -> Bool {
        card.stack?.id == session.stackID
    }

    private func isAvailable(_ presentation: ReviewPresentation, in session: ReviewSession, queue: ReviewQueueEnvelope) -> Bool {
        do {
            guard let card = try library.findCard(id: presentation.cardID) else { return false }
            return isAvailable(presentation, card: card, in: session, answered: queue.answered)
        } catch {
            // A word that cannot be read right now stays in the review.
            return true
        }
    }

    /// - Parameter answered: when the words were answered in this review.
    private func isAvailable(_ presentation: ReviewPresentation, card: VocabularyCard, in session: ReviewSession, answered: [UUID: [Date]]) -> Bool {
        let answers = answered[card.id] ?? []
        return belongs(card, to: session)
            && !wasAnsweredElsewhere(card, session: session, answers: answers)
            && !wasPutOff(card, session: session, answers: answers)
            // Its place was changed by hand after the mistake: there is nothing to repeat any more.
            && !(presentation.isRetry && presentation.gradedAt == nil && !card.snapshot.mistakeReturn)
    }

    /// Moved up its ladder or marked as learned by hand while it waited in this review.
    private func wasPutOff(_ card: VocabularyCard, session: ReviewSession, answers: [Date]) -> Bool {
        let snapshot = card.snapshot
        return session.singleCardID == nil && snapshot.lifecycle != .new && !LearningEngine.isDue(snapshot, at: clock.now) && answers.isEmpty
    }

    /// Answered since the start of this review in another one: the word has a new date from there.
    private func wasAnsweredElsewhere(_ card: VocabularyCard, session: ReviewSession, answers: [Date]) -> Bool {
        // An answer in the future was given before the clock was set back.
        guard let answeredAt = card.snapshot.lastGradedAt, answeredAt > session.startedAt, answeredAt <= clock.now else { return false }
        return !answers.contains { abs($0.timeIntervalSince(answeredAt)) < 0.001 }
    }

    /// True while the word on the screen can still be answered here.
    func isCurrentAvailable(in session: ReviewSession) -> Bool {
        guard let presentation = session.currentPresentation() else { return true }
        return isAvailable(presentation, in: session, queue: session.queue())
    }

    /// While the learner waits for a word, it can be deleted or moved in another window.
    func waitsForLostWord(_ session: ReviewSession) -> Bool {
        var queue = session.queue()
        return session.status == .active && session.currentPresentationID == nil && removeUnavailable(from: &queue, in: session)
    }

    /// Words that left the review also leave its counters and its list of what comes next.
    private func removeUnavailable(from queue: inout ReviewQueueEnvelope, in session: ReviewSession) -> Bool {
        let count = queue.presentations.count, answered = queue.answered
        // All at once: one by one the words of a long review are read again after every answer.
        guard let cards = try? library.cards(ids: queue.presentations.filter { $0.gradedAt == nil }.map(\.cardID)) else { return false }
        let byID = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        queue.presentations.removeAll { presentation in
            guard presentation.gradedAt == nil else { return false }
            return byID[presentation.cardID].map { !isAvailable(presentation, card: $0, in: session, answered: answered) } ?? true
        }
        guard queue.presentations.count != count else { return false }
        dropCardsWithoutPresentation(from: &queue)
        return true
    }

    private func dropCardsWithoutPresentation(from queue: inout ReviewQueueEnvelope) {
        let left = Set(queue.presentations.map(\.cardID))
        queue.admittedCardIDs.removeAll { !left.contains($0) }
    }

    /// Widgets are out of sight during a review, so answers reach them when the learner leaves it.
    private func publishAnswers() {
        guard hasUnpublishedAnswers else { return }
        hasUnpublishedAnswers = false
        maintenance.publishSnapshot()
    }

    private func skipCurrent(_ session: ReviewSession, reason: String?) -> ReviewGradeResult {
        var queue = session.queue()
        if let id = session.currentPresentationID,
           let index = queue.presentations.firstIndex(where: { $0.id == id }) {
            queue.presentations.remove(at: index)
            dropCardsWithoutPresentation(from: &queue)
            session.addCommittedPresentationID(id)
        }
        selectNext(in: session, queue: &queue, now: clock.now)
        session.store(queue: queue)
        session.revealed = false
        session.showingBack = false
        guard saveSilently() else {
            return .failure("The session could not be updated.")
        }
        let ended = result(in: session, queue: queue)
        // Why an answer was not taken is told also when nothing comes after it.
        return reason == nil ? ended ?? .skipped(nil) : .skipped(reason)
    }

    private func selectNext(in session: ReviewSession, queue: inout ReviewQueueEnvelope, now: Date) {
        _ = removeUnavailable(from: &queue, in: session)
        let ungraded = queue.presentations.filter { $0.gradedAt == nil }
        // A word answered Again returns as soon as its time has come, before the words not shown yet.
        let dueRetries = ungraded
            .filter { $0.isRetry && $0.availableAt <= now }
            .sorted { $0.availableAt < $1.availableAt }
        let initials = ungraded.filter { !$0.isRetry }
        if let next = (dueRetries + initials).first {
            session.currentPresentationID = next.id
            session.revealed = false
            session.showingBack = false
            resetFaceTiming(session, now: now)
            queue.nextRetryAt = nil
            return
        }

        session.currentPresentationID = nil
        session.revealed = false
        session.showingBack = false
        session.currentFaceStartedAt = nil
        session.currentFrontSeconds = 0
        session.currentBackSeconds = 0
        let futureRetries = ungraded
            .filter { $0.isRetry && $0.availableAt > now }
            .map(\.availableAt)
        queue.nextRetryAt = futureRetries.min()
        if futureRetries.isEmpty {
            session.status = .completed
            session.endedAt = now
            pauseActive(session, now: now)
        }
    }

    // MARK: Waiting and ending

    @discardableResult
    func advanceIfPossible(_ session: ReviewSession) -> Bool {
        guard session.status == .active, session.currentPresentationID == nil else { return false }
        var queue = session.queue()
        selectNext(in: session, queue: &queue, now: clock.now)
        session.store(queue: queue)
        guard saveSilently() else { return false }
        if session.status == .completed {
            publishAnswers()
        }
        return session.currentPresentationID != nil || session.status == .completed
    }

    @discardableResult
    func endSession(_ session: ReviewSession) -> Bool {
        markEnded(session, now: clock.now)
        guard saveSilently() else { return false }
        hasUnpublishedAnswers = false
        maintenance.publishSnapshot()
        return true
    }

    private func markEnded(_ session: ReviewSession, now: Date) {
        pauseActive(session, now: now)
        session.status = .completed
        session.endedAt = now
        session.currentPresentationID = nil
        session.revealed = false
        session.showingBack = false
        session.lastActiveAt = now
    }

    func pause(_ session: ReviewSession) {
        defer { publishAnswers() }
        guard session.status == .active else { return }
        pauseActive(session, now: clock.now)
        session.lastActiveAt = clock.now
        saveClocks(of: session)
    }

    /// At the start of the app: reviews that were left open are brought in line with the library.
    func repairIfNeeded() {
        for session in activeSessions() {
            recoverAfterRelaunch(session)
            repair(session)
        }
        saveSilently()
    }

    private func recoverAfterRelaunch(_ session: ReviewSession) {
        // Preserve time known at the last save, but never count process downtime.
        pauseActive(session, now: min(clock.now, session.lastActiveAt))
    }

    func resume(_ session: ReviewSession) {
        guard session.status == .active else { return }
        if let clocks = unsavedClocks[session.id] { session.clocks = clocks }
        guard session.activeReviewStartedAt == nil else { return }
        session.activeReviewStartedAt = clock.now
        if session.currentPresentationID != nil {
            session.currentFaceStartedAt = clock.now
        }
        saveClocks(of: session)
    }

    private func saveClocks(of session: ReviewSession) {
        unsavedClocks[session.id] = session.clocks
        saveSilently()
    }

    /// After a save that failed.
    func undoChanges() {
        modelContext.rollback()
        for (id, clocks) in unsavedClocks { self.session(id: id)?.clocks = clocks }
    }

    private func pauseActive(_ session: ReviewSession, now: Date) {
        accumulateFace(in: session, now: now)
        session.currentFaceStartedAt = nil
        if let started = session.activeReviewStartedAt {
            session.activeSeconds += max(0, now.timeIntervalSince(started))
            session.activeReviewStartedAt = nil
        }
    }

    private func accumulateFace(in session: ReviewSession, now: Date) {
        guard let started = session.currentFaceStartedAt else { return }
        let elapsed = max(0, now.timeIntervalSince(started))
        if session.showingBack {
            session.currentBackSeconds = (session.currentBackSeconds ?? 0) + elapsed
        } else {
            session.currentFrontSeconds = (session.currentFrontSeconds ?? 0) + elapsed
        }
    }

    private func resetFaceTiming(_ session: ReviewSession, now: Date) {
        session.currentFrontSeconds = 0
        session.currentBackSeconds = 0
        session.currentFaceStartedAt = now
    }

    @discardableResult
    func saveSilently() -> Bool {
        do {
            try persist()
            return true
        } catch {
            undoChanges()
            return false
        }
    }

    private func persist() throws {
        if let saveOverride {
            try saveOverride()
        } else {
            try modelContext.save()
        }
        unsavedClocks = [:]
    }

    // MARK: Summary helpers

    func totalReviewed(_ session: ReviewSession) -> Int {
        session.goodCount + session.againCount
    }

    /// Words answered "Again" at least once, in the order of the answers.
    func missedCardIDs(_ session: ReviewSession) -> [UUID] {
        let id = session.id
        let again = ReviewGrade.again.rawValue
        let events = (try? modelContext.fetch(FetchDescriptor<ReviewEvent>(
            predicate: #Predicate { $0.sessionID == id && $0.gradeRaw == again },
            sortBy: [SortDescriptor(\.timestamp)]
        ))) ?? []
        var seen: Set<UUID> = []
        return events.map(\.cardID).filter { seen.insert($0).inserted }
    }

    func elapsedSeconds(_ session: ReviewSession, at now: Date) -> Double {
        var total = session.activeSeconds
        if let started = session.activeReviewStartedAt {
            total += max(0, now.timeIntervalSince(started))
        }
        return total
    }
}

/// How long a review has taken, and since when its clocks run.
private struct ReviewClocks {
    var activeSeconds: Double
    var activeReviewStartedAt: Date?
    var currentFaceStartedAt: Date?
    var currentFrontSeconds: Double?
    var currentBackSeconds: Double?
    var lastActiveAt: Date
}

private extension ReviewSession {
    var clocks: ReviewClocks {
        get {
            ReviewClocks(
                activeSeconds: activeSeconds, activeReviewStartedAt: activeReviewStartedAt, currentFaceStartedAt: currentFaceStartedAt,
                currentFrontSeconds: currentFrontSeconds, currentBackSeconds: currentBackSeconds, lastActiveAt: lastActiveAt
            )
        }
        set {
            activeSeconds = newValue.activeSeconds
            activeReviewStartedAt = newValue.activeReviewStartedAt
            currentFaceStartedAt = newValue.currentFaceStartedAt
            currentFrontSeconds = newValue.currentFrontSeconds
            currentBackSeconds = newValue.currentBackSeconds
            lastActiveAt = newValue.lastActiveAt
        }
    }
}
