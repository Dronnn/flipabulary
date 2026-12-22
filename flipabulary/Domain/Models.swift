import Foundation
import SwiftData

// MARK: - Stack

@Model
final class VocabularyStack {
    @Attribute(.unique) var id: UUID
    var name: String
    var isDefault: Bool
    var createdAt: Date
    var sortOrder: Int = 0
    var updatedAt: Date
    var cardsPerSession: Int
    var newCardsPerDay: Int
    var shuffleOrder: Bool
    var translationFirst: Bool
    var presentationModeRaw: String?
    var stepsData: Data?
    /// BCP 47 codes, chosen by the learner. Nil means "not set".
    var wordLanguageCode: String?
    var translationLanguageCode: String?

    @Relationship(deleteRule: .cascade, inverse: \VocabularyCard.stack)
    var cards: [VocabularyCard] = []

    /// The stored name of the stack every library starts with.
    static let defaultName = "My words"

    /// The name to show. The starting stack keeps its English name in storage and appears in the in-app
    /// language until the learner renames it; every other name is the learner's own text.
    var displayName: String {
        isDefault && name == Self.defaultName ? L10n.text(Self.defaultName) : name
    }

    /// Normalized names a new stack must not take: the stored one and the one the learner sees.
    var nameKeys: Set<String> {
        [SearchNormalizer.normalize(name), SearchNormalizer.normalize(displayName)]
    }

    init(
        id: UUID = UUID(),
        name: String,
        isDefault: Bool = false,
        createdAt: Date = Date(),
        sortOrder: Int = 0,
        cardsPerSession: Int = 20,
        newCardsPerDay: Int = 10,
        shuffleOrder: Bool = true,
        translationFirst: Bool = false,
        presentationMode: CardPresentationOrder? = nil,
        steps: [TimeInterval] = LearningRules.defaultSteps
    ) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.createdAt = createdAt
        self.sortOrder = sortOrder
        self.updatedAt = createdAt
        self.cardsPerSession = cardsPerSession
        self.newCardsPerDay = newCardsPerDay
        self.shuffleOrder = shuffleOrder
        self.translationFirst = translationFirst
        self.presentationModeRaw = (presentationMode ?? (translationFirst ? .backFirst : .frontFirst)).rawValue
        self.stepsData = try? JSONEncoder().encode(steps)
    }

    var steps: [TimeInterval] {
        get {
            guard let data = stepsData,
                  let decoded = try? JSONDecoder().decode([TimeInterval].self, from: data),
                  !decoded.isEmpty else { return LearningRules.defaultSteps }
            return decoded
        }
        set {
            stepsData = try? JSONEncoder().encode(LearningRules.validatedSteps(newValue))
            updatedAt = Date()
        }
    }

    var presentationMode: CardPresentationOrder {
        get {
            presentationModeRaw.flatMap(CardPresentationOrder.init(rawValue:))
                ?? (translationFirst ? .backFirst : .frontFirst)
        }
        set {
            presentationModeRaw = newValue.rawValue
            translationFirst = newValue == .backFirst
        }
    }

    func effectiveRules(global: LearningRules) -> LearningRules {
        var rules = global
        rules.steps = steps
        return rules.normalized
    }

    func makeSessionConfig(globalRules: LearningRules, seed: UInt64) -> SessionConfig {
        SessionConfig(
            stackID: id,
            cardsPerSession: min(max(cardsPerSession, 1), 100),
            newCardsPerDay: min(max(newCardsPerDay, 0), 100),
            shuffle: shuffleOrder,
            translationFirst: translationFirst,
            steps: steps,
            rules: effectiveRules(global: globalRules),
            seed: seed,
            presentationMode: presentationMode
        ).normalized()
    }
}

// MARK: - Tag

@Model
final class VocabularyTag {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date

    @Relationship(inverse: \VocabularyCard.tags)
    var cards: [VocabularyCard] = []

    init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

// MARK: - Card

@Model
final class VocabularyCard {
    @Attribute(.unique) var id: UUID
    var word: String
    var translation: String
    var sourceExample: String?
    var translatedExample: String?
    var phonetic: String?
    var partOfSpeech: String?
    var createdAt: Date
    var updatedAt: Date
    var difficultOverride: Bool?
    /// The learner's own voice saying the word. Kept in a file next to the library.
    @Attribute(.externalStorage) var recording: Data?

    var stack: VocabularyStack?

    @Relationship(deleteRule: .nullify)
    var tags: [VocabularyTag] = []

    @Relationship(deleteRule: .cascade, inverse: \CardLearningState.card)
    var learningState: CardLearningState?

    @Relationship(deleteRule: .cascade, inverse: \ReviewEvent.card)
    var reviewEvents: [ReviewEvent] = []

    @Relationship(deleteRule: .cascade, inverse: \PracticeAnswer.card)
    var practiceAnswers: [PracticeAnswer] = []

    init(
        id: UUID = UUID(),
        word: String,
        translation: String,
        sourceExample: String? = nil,
        translatedExample: String? = nil,
        phonetic: String? = nil,
        partOfSpeech: String? = nil,
        stack: VocabularyStack?,
        tags: [VocabularyTag] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.word = word
        self.translation = translation
        self.sourceExample = sourceExample
        self.translatedExample = translatedExample
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.stack = stack
        self.tags = tags
        self.learningState = CardLearningState(card: self)
        self.reviewEvents = []
    }

    var snapshot: LearningSnapshot {
        learningState?.snapshot ?? .fresh
    }

    var sortedEvents: [ReviewEvent] {
        reviewEvents.sorted { $0.timestamp < $1.timestamp }
    }
}

// MARK: - Learning state

@Model
final class CardLearningState {
    @Attribute(.unique) var id: UUID
    var repeatCount: Int
    var lifecycleRaw: String
    var stepIndex: Int
    var reviewStageIndex: Int = 0
    var nextDueAt: Date?
    var lastGradedAt: Date?
    var learnedAnchor: Date?
    var appliedMilestonesData: Data?
    var mistakeReturn: Bool
    var totalGrades: Int
    var rulesVersion: Int

    var card: VocabularyCard?

    init(
        id: UUID = UUID(),
        repeatCount: Int = 0,
        lifecycle: CardLifecycle = .new,
        stepIndex: Int = 0,
        reviewStageIndex: Int = 0,
        nextDueAt: Date? = nil,
        lastGradedAt: Date? = nil,
        learnedAnchor: Date? = nil,
        appliedMilestones: Set<Int> = [],
        mistakeReturn: Bool = false,
        totalGrades: Int = 0,
        rulesVersion: Int = LearningRules.default.version,
        card: VocabularyCard? = nil
    ) {
        self.id = id
        self.repeatCount = repeatCount
        self.lifecycleRaw = lifecycle.rawValue
        self.stepIndex = stepIndex
        self.reviewStageIndex = reviewStageIndex
        self.nextDueAt = nextDueAt
        self.lastGradedAt = lastGradedAt
        self.learnedAnchor = learnedAnchor
        self.appliedMilestonesData = try? JSONEncoder().encode(Array(appliedMilestones).sorted())
        self.mistakeReturn = mistakeReturn
        self.totalGrades = totalGrades
        self.rulesVersion = rulesVersion
        self.card = card
    }

    var lifecycle: CardLifecycle {
        get { CardLifecycle(rawValue: lifecycleRaw) ?? .new }
        set { lifecycleRaw = newValue.rawValue }
    }

    var appliedMilestones: Set<Int> {
        get {
            guard let data = appliedMilestonesData,
                  let decoded = try? JSONDecoder().decode([Int].self, from: data) else { return [] }
            return Set(decoded)
        }
        set {
            appliedMilestonesData = try? JSONEncoder().encode(Array(newValue).sorted())
        }
    }

    var snapshot: LearningSnapshot {
        LearningSnapshot(
            repeatCount: repeatCount,
            lifecycle: lifecycle,
            stepIndex: stepIndex,
            nextDueAt: nextDueAt,
            lastGradedAt: lastGradedAt,
            learnedAnchor: learnedAnchor,
            appliedMilestones: appliedMilestones,
            mistakeReturn: mistakeReturn,
            reviewStageIndex: reviewStageIndex
        )
    }

    func apply(_ snapshot: LearningSnapshot, rulesVersion: Int) {
        repeatCount = snapshot.repeatCount
        lifecycle = snapshot.lifecycle
        stepIndex = snapshot.stepIndex
        reviewStageIndex = snapshot.reviewStageIndex
        nextDueAt = snapshot.nextDueAt
        lastGradedAt = snapshot.lastGradedAt
        learnedAnchor = snapshot.learnedAnchor
        appliedMilestones = snapshot.appliedMilestones
        mistakeReturn = snapshot.mistakeReturn
        self.rulesVersion = rulesVersion
    }
}

// MARK: - Review event

@Model
final class ReviewEvent {
    @Attribute(.unique) var id: UUID
    var presentationID: UUID
    var sessionID: UUID
    var cardID: UUID
    var gradeRaw: String
    var timestamp: Date
    var beforeRepeatCount: Int
    var afterRepeatCount: Int
    var beforeLifecycleRaw: String
    var afterLifecycleRaw: String
    var rulesVersion: Int
    var frontSeconds: Double?
    var backSeconds: Double?

    var card: VocabularyCard?

    init(
        id: UUID = UUID(),
        presentationID: UUID,
        sessionID: UUID,
        cardID: UUID,
        grade: ReviewGrade,
        timestamp: Date,
        beforeRepeatCount: Int,
        afterRepeatCount: Int,
        beforeLifecycle: CardLifecycle,
        afterLifecycle: CardLifecycle,
        rulesVersion: Int,
        card: VocabularyCard?,
        frontSeconds: Double? = nil,
        backSeconds: Double? = nil
    ) {
        self.id = id
        self.presentationID = presentationID
        self.sessionID = sessionID
        self.cardID = cardID
        self.gradeRaw = grade.rawValue
        self.timestamp = timestamp
        self.beforeRepeatCount = beforeRepeatCount
        self.afterRepeatCount = afterRepeatCount
        self.beforeLifecycleRaw = beforeLifecycle.rawValue
        self.afterLifecycleRaw = afterLifecycle.rawValue
        self.rulesVersion = rulesVersion
        self.frontSeconds = frontSeconds
        self.backSeconds = backSeconds
        self.card = card
    }

    var grade: ReviewGrade {
        ReviewGrade(rawValue: gradeRaw) ?? .good
    }

    var beforeLifecycle: CardLifecycle {
        CardLifecycle(rawValue: beforeLifecycleRaw) ?? .new
    }

    var afterLifecycle: CardLifecycle {
        CardLifecycle(rawValue: afterLifecycleRaw) ?? .new
    }
}

// MARK: - Session

@Model
final class ReviewSession {
    @Attribute(.unique) var id: UUID
    var stackID: UUID
    var startedAt: Date
    var endedAt: Date?
    var lastActiveAt: Date
    var activeSeconds: Double
    var statusRaw: String
    var configData: Data?
    var queueData: Data?
    var committedPresentationIDsData: Data?
    var goodCount: Int
    var againCount: Int
    var currentPresentationID: UUID?
    var revealed: Bool
    var showingBack: Bool
    var activeReviewStartedAt: Date?
    var singleCardID: UUID?
    var currentFaceStartedAt: Date?
    var currentFrontSeconds: Double?
    var currentBackSeconds: Double?

    init(
        id: UUID = UUID(),
        stackID: UUID,
        startedAt: Date,
        config: SessionConfig,
        queue: ReviewQueueEnvelope,
        singleCardID: UUID? = nil
    ) {
        self.id = id
        self.stackID = stackID
        self.startedAt = startedAt
        self.lastActiveAt = startedAt
        self.activeSeconds = 0
        self.statusRaw = ReviewSessionStatus.active.rawValue
        self.configData = try? JSONEncoder().encode(config)
        self.queueData = try? JSONEncoder().encode(queue)
        self.committedPresentationIDsData = try? JSONEncoder().encode([UUID]())
        self.goodCount = 0
        self.againCount = 0
        self.currentPresentationID = queue.presentations.first?.id
        self.revealed = false
        self.showingBack = false
        self.activeReviewStartedAt = startedAt
        self.singleCardID = singleCardID
    }

    var status: ReviewSessionStatus {
        get { ReviewSessionStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    var config: SessionConfig? {
        guard let data = configData else { return nil }
        return try? JSONDecoder().decode(SessionConfig.self, from: data)
    }

    /// A running session counts the steps of its words in its own copy.
    func setSteps(_ steps: [TimeInterval]) {
        guard var config else { return }
        config.steps = steps
        config.rules.steps = steps
        guard let data = try? JSONEncoder().encode(config) else { return }
        configData = data
    }

    func queue() -> ReviewQueueEnvelope {
        guard let data = queueData,
              let decoded = try? JSONDecoder().decode(ReviewQueueEnvelope.self, from: data) else {
            return ReviewQueueEnvelope(presentations: [], admittedCardIDs: [], retryCounts: [:], nextRetryAt: nil)
        }
        return decoded
    }

    func store(queue: ReviewQueueEnvelope) {
        queueData = try? JSONEncoder().encode(queue)
    }

    var committedPresentationIDs: Set<UUID> {
        guard let data = committedPresentationIDsData,
              let decoded = try? JSONDecoder().decode([UUID].self, from: data) else { return [] }
        return Set(decoded)
    }

    func addCommittedPresentationID(_ id: UUID) {
        var ids = committedPresentationIDs
        ids.insert(id)
        committedPresentationIDsData = try? JSONEncoder().encode(Array(ids))
    }

    func currentPresentation() -> ReviewPresentation? {
        guard let id = currentPresentationID, let queue = try? decodedQueue() else { return nil }
        return queue.presentations.first(where: { $0.id == id })
    }

    private func decodedQueue() throws -> ReviewQueueEnvelope {
        guard let data = queueData else { return ReviewQueueEnvelope(presentations: [], admittedCardIDs: [], retryCounts: [:], nextRetryAt: nil) }
        return try JSONDecoder().decode(ReviewQueueEnvelope.self, from: data)
    }

    /// The place in the session. While a word is repeated it stays at the last new presentation.
    var distinctPosition: Int {
        let queue = queue()
        let initials = queue.presentations.filter { !$0.isRetry }
        if let index = initials.firstIndex(where: { $0.id == currentPresentationID }) { return index + 1 }
        guard currentPresentationID != nil else { return queue.admittedCardIDs.count }
        return (initials.lastIndex { $0.gradedAt != nil } ?? 0) + 1
    }

    /// "Position of total" for the session counter. Once every word was shown, it counts just the repeats
    /// that are left for the end ("1 of 2").
    var progressCounter: (position: Int, total: Int) {
        let queue = queue()
        let initials = queue.presentations.filter { !$0.isRetry }
        guard let current = queue.presentations.first(where: { $0.id == currentPresentationID }), current.isRetry,
              initials.allSatisfy({ $0.gradedAt != nil }),
              let lastShown = initials.compactMap(\.gradedAt).max() else {
            return (distinctPosition, max(1, queue.admittedCardIDs.count))
        }
        // Repeats answered before the last new word belong to the first part of the session.
        let round = queue.presentations.filter { $0.isRetry && ($0.gradedAt ?? .distantFuture) > lastShown }
        return ((round.firstIndex { $0.id == current.id } ?? 0) + 1, round.count)
    }

    var isSummary: Bool {
        status != .active || currentPresentationID == nil
    }
}

// MARK: - App usage

@Model
final class AppUsageRecord {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var dayKey: String
    var seconds: Double

    init(id: UUID = UUID(), dayKey: String, seconds: Double = 0) {
        self.id = id
        self.dayKey = dayKey
        self.seconds = seconds
    }
}

// MARK: - Daily admission

@Model
final class DailyAdmissionRecord {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var scopeKey: String
    var stackID: UUID
    var dayKey: String
    var calendarIdentifier: String
    var timeZoneIdentifier: String
    var cardIDsData: Data?

    init(
        id: UUID = UUID(),
        stackID: UUID,
        dayKey: String,
        calendarIdentifier: String,
        timeZoneIdentifier: String
    ) {
        self.id = id
        self.stackID = stackID
        self.dayKey = dayKey
        self.calendarIdentifier = calendarIdentifier
        self.timeZoneIdentifier = timeZoneIdentifier
        self.scopeKey = "\(stackID.uuidString)|\(dayKey)"
        self.cardIDsData = try? JSONEncoder().encode([UUID]())
    }

    var cardIDs: Set<UUID> {
        get {
            guard let data = cardIDsData,
                  let decoded = try? JSONDecoder().decode([UUID].self, from: data) else { return [] }
            return Set(decoded)
        }
        set { cardIDsData = try? JSONEncoder().encode(Array(newValue)) }
    }

    func record(_ cardID: UUID) {
        var ids = cardIDs
        ids.insert(cardID)
        cardIDs = ids
    }
}

// MARK: - Schema

/// The schema of the version with Practice: two new models, the languages of a stack, the recording of a word.
/// Everything new is optional or empty, so a library moves over by itself.
///
/// When a model changes after this version is released: freeze the classes in an own `FlipabularySchemaV2` the way
/// `FlipabularySchemaV1` is, add the next version with a `MigrationStage`, and keep `StoreBaselineTests` green
/// so existing libraries open without data loss.
enum FlipabularySchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            VocabularyStack.self,
            VocabularyCard.self,
            VocabularyTag.self,
            CardLearningState.self,
            ReviewEvent.self,
            ReviewSession.self,
            DailyAdmissionRecord.self,
            AppUsageRecord.self,
            PracticeSession.self,
            PracticeAnswer.self
        ]
    }
}

enum FlipabularyMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [FlipabularySchemaV1.self, FlipabularySchemaV2.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: FlipabularySchemaV1.self, toVersion: FlipabularySchemaV2.self)]
    }
}

/// The schema the app runs on: always the newest versioned schema.
enum FlipabularySchema {
    static var models: [any PersistentModel.Type] { FlipabularySchemaV2.models }

    static var schema: Schema {
        Schema(versionedSchema: FlipabularySchemaV2.self)
    }
}
