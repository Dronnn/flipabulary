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

    var onSessionCompleted: (() -> Void)?
    var hasUnpublishedAnswers = false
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

        let displays = LibraryProjection.stackDisplays(
            stacks: maintenance.stacks(),
            records: maintenance.records(),
            globalRules: preferences.preferences.rules,
            now: clock.now,
            calendar: calendar
        )
        let eligible = displays.filter { $0.dueCount > 0 }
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
        if let singleCard {
            admittedIDs = [singleCard.id]
        } else {
            let consumed = maintenance.consumedNewCardIDs(stackID: stack.id, now: now)
            let candidates = LibraryProjection.candidates(
                stack: stack,
                globalRules: preferences.preferences.rules,
                now: now,
                calendar: calendar
            )
            let queue = LearningEngine.buildQueue(
                candidates: candidates,
                cardsPerSession: config.cardsPerSession,
                newCardsPerDay: config.newCardsPerDay,
                consumedNewCardIDs: consumed,
                shuffle: config.shuffle,
                seed: seed,
                now: now
            )
            admittedIDs = queue.admittedIDs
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
        for old in activeSessions() where !openElsewhere.contains(old.id)
            && (old.singleCardID != nil || (singleCard == nil && old.stackID == stack.id)) {
            markEnded(old, now: now)
            undoableAnswers[old.id] = nil
        }
        modelContext.insert(session)
        do {
            try persist()
        } catch {
            modelContext.rollback()
            return .failure(L10n.format("The review session could not be started. %@", error.localizedDescription))
        }
        return .started(session.id)
    }

    // MARK: Current content

    func currentCard(for session: ReviewSession) -> VocabularyCard? {
        guard let presentation = session.currentPresentation() else { return nil }
        return library.card(id: presentation.cardID)
    }

    func currentPresentation(for session: ReviewSession) -> ReviewPresentation? {
        session.currentPresentation()
    }

    func reveal(_ session: ReviewSession) -> Bool {
        guard session.currentPresentationID != nil else { return false }
        if !session.showingBack {
            accumulateFace(in: session, now: clock.now)
            session.showingBack = true
            session.currentFaceStartedAt = clock.now
        }
        session.revealed = true
        session.lastActiveAt = clock.now
        do {
            try persist()
            return true
        } catch {
            modelContext.rollback()
            return false
        }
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
        do {
            try persist()
            return true
        } catch {
            modelContext.rollback()
            return false
        }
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
        guard library.stack(id: session.stackID) != nil else {
            _ = endSession(session, preserveSummary: true)
            return .completed
        }
        let found: VocabularyCard?
        do {
            found = try library.findCard(id: presentation.cardID)
        } catch {
            return .failure(L10n.format("The rating could not be saved. Nothing was lost. %@", error.localizedDescription))
        }
        guard let card = found else {
            return skipCurrent(session, reason: "A deleted card was skipped.")
        }
        guard isAvailable(presentation, in: session, queue: session.queue()) else {
            return skipCurrent(session, reason: nil)
        }

        let before = card.snapshot
        let dailyRecord = maintenance.dailyRecord(stackID: session.stackID, now: now)
        if session.singleCardID == nil,
           before.lifecycle == .new,
           !dailyRecord.cardIDs.contains(card.id),
           dailyRecord.cardIDs.count >= config.newCardsPerDay {
            return skipCurrent(session, reason: "Today's new-card limit is reached. The remaining new cards stay in your library.")
        }

        let beforeRulesVersion = card.learningState?.rulesVersion ?? config.rules.version
        let usedDailyPlace = before.lifecycle == .new && !dailyRecord.cardIDs.contains(card.id)
        let transition = LearningEngine.grade(before, grade: grade, rules: config.rules, at: now, calendar: calendar)
        if card.learningState == nil {
            let state = CardLearningState(card: card)
            modelContext.insert(state)
            card.learningState = state
        }
        guard let state = card.learningState else {
            return .failure("This card's learning state is unavailable.")
        }
        state.apply(transition.after, rulesVersion: config.rules.version)
        state.totalGrades += 1
        if before.lifecycle == .new {
            dailyRecord.record(card.id)
        }

        accumulateFace(in: session, now: now)
        let undoable = UndoableAnswer(
            presentationID: presentation.id,
            cardID: card.id,
            before: before,
            beforeRulesVersion: beforeRulesVersion,
            after: state.snapshot,
            steps: config.rules.steps,
            dailyScopeKey: usedDailyPlace ? dailyRecord.scopeKey : nil,
            queueData: session.queueData,
            committedPresentationIDsData: session.committedPresentationIDsData,
            goodCount: session.goodCount,
            againCount: session.againCount,
            revealed: session.revealed,
            showingBack: session.showingBack,
            frontSeconds: session.currentFrontSeconds,
            backSeconds: session.currentBackSeconds
        )
        let event = ReviewEvent(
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
        )
        modelContext.insert(event)
        card.updatedAt = now

        var queue = session.queue()
        if let index = queue.presentations.firstIndex(where: { $0.id == presentation.id }) {
            queue.presentations[index].gradedAt = now
        }
        if grade == .again {
            let retries = queue.retryCounts[card.id, default: 0]
            if retries < LearningEngine.maximumRetryPresentations {
                queue.retryCounts[card.id] = retries + 1
                queue.presentations.append(
                    ReviewPresentation(
                        id: UUID(),
                        cardID: card.id,
                        isRetry: true,
                        retryNumber: retries + 1,
                        availableAt: LearningEngine.retryDueAt(now: now, rules: config.rules),
                        gradedAt: nil,
                        translationFirst: config.nextShowsTranslationFirst()
                    )
                )
            }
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
            modelContext.rollback()
            return .failure(L10n.format("The rating could not be saved. Nothing was lost. %@", error.localizedDescription))
        }

        undoableAnswers[session.id] = undoable
        hasUnpublishedAnswers = true
        if session.status == .completed {
            publishAnswers()
            onSessionCompleted?()
            return .completed
        }
        if let next = queue.nextRetryAt, session.currentPresentationID == nil {
            return .waiting(nextRetryAt: next)
        }
        return .advanced
    }

    func repair(_ session: ReviewSession) {
        guard session.status == .active else { return }
        if library.stack(id: session.stackID) == nil {
            _ = endSession(session, preserveSummary: true)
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
            guard let card = try library.findCard(id: presentation.cardID), belongs(card, to: session) else { return false }
            return !wasAnsweredElsewhere(card, session: session, queue: queue)
                && !wasPutOff(card, session: session, queue: queue)
        } catch {
            // A word that cannot be read right now stays in the review.
            return true
        }
    }

    /// Moved up its ladder or marked as learned by hand while it waited in this review.
    private func wasPutOff(_ card: VocabularyCard, session: ReviewSession, queue: ReviewQueueEnvelope) -> Bool {
        let snapshot = card.snapshot
        return session.singleCardID == nil && snapshot.lifecycle != .new && !LearningEngine.isDue(snapshot, at: clock.now)
            && !queue.presentations.contains { $0.cardID == card.id && $0.gradedAt != nil }
    }

    /// Answered since the start of this review in another one: the word has a new date from there.
    private func wasAnsweredElsewhere(_ card: VocabularyCard, session: ReviewSession, queue: ReviewQueueEnvelope) -> Bool {
        guard let answeredAt = card.snapshot.lastGradedAt, answeredAt > session.startedAt else { return false }
        return !queue.presentations.contains { presentation in
            presentation.cardID == card.id
                && presentation.gradedAt.map { abs($0.timeIntervalSince(answeredAt)) < 0.001 } == true
        }
    }

    /// True while the word on the screen can still be answered here.
    func isCurrentAvailable(in session: ReviewSession) -> Bool {
        guard let presentation = session.currentPresentation() else { return true }
        return isAvailable(presentation, in: session, queue: session.queue())
    }

    /// Words that left the review also leave its counters and its list of what comes next.
    private func removeUnavailable(from queue: inout ReviewQueueEnvelope, in session: ReviewSession) -> Bool {
        let all = queue
        queue.presentations.removeAll { $0.gradedAt == nil && !isAvailable($0, in: session, queue: all) }
        guard queue.presentations.count != all.presentations.count else { return false }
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
        if session.status == .completed {
            publishAnswers()
            onSessionCompleted?()
            return .completed
        }
        if let next = queue.nextRetryAt, session.currentPresentationID == nil {
            return .waiting(nextRetryAt: next)
        }
        return .skipped(reason)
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
            onSessionCompleted?()
        }
        return session.currentPresentationID != nil || session.status == .completed
    }

    @discardableResult
    func endSession(_ session: ReviewSession, preserveSummary: Bool = true) -> Bool {
        markEnded(session, now: clock.now)
        do {
            try persist()
        } catch {
            modelContext.rollback()
            return false
        }
        hasUnpublishedAnswers = false
        maintenance.publishSnapshot()
        onSessionCompleted?()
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
        _ = saveSilently()
    }

    func recoverAfterRelaunch(_ session: ReviewSession) {
        // Preserve time known at the last save, but never count process downtime.
        pauseActive(session, now: min(clock.now, session.lastActiveAt))
    }

    func resume(_ session: ReviewSession) {
        guard session.status == .active, session.activeReviewStartedAt == nil else { return }
        session.activeReviewStartedAt = clock.now
        if session.currentPresentationID != nil {
            session.currentFaceStartedAt = clock.now
        }
        _ = saveSilently()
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
            modelContext.rollback()
            return false
        }
    }

    private func persist() throws {
        if let saveOverride {
            try saveOverride()
        } else {
            try modelContext.save()
        }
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

    func distinctCount(_ session: ReviewSession) -> Int {
        session.queue().admittedCardIDs.count
    }

    func elapsedSeconds(_ session: ReviewSession, at now: Date) -> Double {
        var total = session.activeSeconds
        if let started = session.activeReviewStartedAt {
            total += max(0, now.timeIntervalSince(started))
        }
        return total
    }
}
