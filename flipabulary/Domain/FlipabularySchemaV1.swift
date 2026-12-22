import Foundation
import SwiftData

/// The schema shipped in 1.5 (40) and 1.6 (50), frozen: stored fields only, exactly as they were.
/// Never change it. Existing libraries are recognised by it and moved on by `FlipabularyMigrationPlan`.
enum FlipabularySchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            VocabularyStack.self,
            VocabularyCard.self,
            VocabularyTag.self,
            CardLearningState.self,
            ReviewEvent.self,
            ReviewSession.self,
            DailyAdmissionRecord.self,
            AppUsageRecord.self
        ]
    }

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

        @Relationship(deleteRule: .cascade, inverse: \VocabularyCard.stack)
        var cards: [VocabularyCard] = []

        init() {
            id = UUID()
            name = ""
            isDefault = false
            createdAt = Date()
            updatedAt = Date()
            cardsPerSession = 0
            newCardsPerDay = 0
            shuffleOrder = false
            translationFirst = false
        }
    }

    @Model
    final class VocabularyTag {
        @Attribute(.unique) var id: UUID
        var name: String
        var createdAt: Date

        @Relationship(inverse: \VocabularyCard.tags)
        var cards: [VocabularyCard] = []

        init() {
            id = UUID()
            name = ""
            createdAt = Date()
        }
    }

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

        var stack: VocabularyStack?

        @Relationship(deleteRule: .nullify)
        var tags: [VocabularyTag] = []

        @Relationship(deleteRule: .cascade, inverse: \CardLearningState.card)
        var learningState: CardLearningState?

        @Relationship(deleteRule: .cascade, inverse: \ReviewEvent.card)
        var reviewEvents: [ReviewEvent] = []

        init() {
            id = UUID()
            word = ""
            translation = ""
            createdAt = Date()
            updatedAt = Date()
        }
    }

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

        init() {
            id = UUID()
            repeatCount = 0
            lifecycleRaw = ""
            stepIndex = 0
            mistakeReturn = false
            totalGrades = 0
            rulesVersion = 0
        }
    }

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

        init() {
            id = UUID()
            presentationID = UUID()
            sessionID = UUID()
            cardID = UUID()
            gradeRaw = ""
            timestamp = Date()
            beforeRepeatCount = 0
            afterRepeatCount = 0
            beforeLifecycleRaw = ""
            afterLifecycleRaw = ""
            rulesVersion = 0
        }
    }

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

        init() {
            id = UUID()
            stackID = UUID()
            startedAt = Date()
            lastActiveAt = Date()
            activeSeconds = 0
            statusRaw = ""
            goodCount = 0
            againCount = 0
            revealed = false
            showingBack = false
        }
    }

    @Model
    final class AppUsageRecord {
        @Attribute(.unique) var id: UUID
        @Attribute(.unique) var dayKey: String
        var seconds: Double

        init() {
            id = UUID()
            dayKey = ""
            seconds = 0
        }
    }

    @Model
    final class DailyAdmissionRecord {
        @Attribute(.unique) var id: UUID
        @Attribute(.unique) var scopeKey: String
        var stackID: UUID
        var dayKey: String
        var calendarIdentifier: String
        var timeZoneIdentifier: String
        var cardIDsData: Data?

        init() {
            id = UUID()
            scopeKey = ""
            stackID = UUID()
            dayKey = ""
            calendarIdentifier = ""
            timeZoneIdentifier = ""
        }
    }
}
