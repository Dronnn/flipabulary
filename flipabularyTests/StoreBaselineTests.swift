import XCTest
import SwiftData
@testable import flipabulary

/// Opens a frozen copy of a library written by the shipped 1.5 (40) schema. Every future schema change
/// must keep this test green through a SwiftData migration, so existing users never lose data.
///
/// The fixture lives in `flipabularyTests/Fixtures/Store-1.5-40`. To regenerate it (only when intentionally
/// re-baselining the shipped schema), run `testWriteBaselineFixture` with the environment variable
/// `FLIPABULARY_WRITE_STORE_FIXTURE` set to an output directory (for xcodebuild prefix it with `TEST_RUNNER_`).
@MainActor
final class StoreBaselineTests: XCTestCase {
    private static let fixtureDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/Store-1.5-40", isDirectory: true)
    private static let storeName = "default.store"

    private enum ID {
        static let stack = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        static let defaultStack = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        static let learnedCard = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        static let newCard = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        static let tag = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        static let session = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
        static let event = UUID(uuidString: "77777777-7777-7777-7777-777777777777")!
        static let presentation = UUID(uuidString: "88888888-8888-8888-8888-888888888888")!
    }

    private static let created = testDate("2026-11-10T08:00:00Z")
    private static let graded = testDate("2026-11-12T09:30:00Z")
    private static let due = testDate("2026-11-19T09:30:00Z")

    private func populate(_ context: ModelContext) throws {
        let defaultStack = VocabularyStack(id: ID.defaultStack, name: "My words", isDefault: true, createdAt: Self.created)
        let stack = VocabularyStack(
            id: ID.stack,
            name: "հայերեն 2026",
            createdAt: Self.created,
            sortOrder: -1,
            cardsPerSession: 15,
            newCardsPerDay: 7,
            shuffleOrder: false,
            translationFirst: true,
            presentationMode: .mixed,
            steps: [60, 600, 86_400]
        )
        let tag = VocabularyTag(id: ID.tag, name: "глаголы", createdAt: Self.created)
        let learned = VocabularyCard(
            id: ID.learnedCard,
            word: "սովորել",
            translation: "учить",
            sourceExample: "Ես սովորում եմ։",
            translatedExample: "Я учу.",
            phonetic: "sovorel",
            partOfSpeech: "v",
            stack: stack,
            tags: [tag],
            createdAt: Self.created
        )
        learned.difficultOverride = false
        let fresh = VocabularyCard(id: ID.newCard, word: "տուն", translation: "дом", stack: defaultStack, createdAt: Self.created)
        [defaultStack, stack].forEach(context.insert)
        context.insert(tag)
        context.insert(learned)
        context.insert(fresh)

        let state = try XCTUnwrap(learned.learningState)
        state.apply(
            LearningSnapshot(
                repeatCount: 3,
                lifecycle: .learned,
                stepIndex: 3,
                nextDueAt: Self.due,
                lastGradedAt: Self.graded,
                learnedAnchor: Self.graded,
                appliedMilestones: [0, 1],
                mistakeReturn: false,
                reviewStageIndex: 2
            ),
            rulesVersion: 1
        )
        state.totalGrades = 6

        context.insert(ReviewEvent(
            id: ID.event,
            presentationID: ID.presentation,
            sessionID: ID.session,
            cardID: ID.learnedCard,
            grade: .good,
            timestamp: Self.graded,
            beforeRepeatCount: 2,
            afterRepeatCount: 3,
            beforeLifecycle: .learned,
            afterLifecycle: .learned,
            rulesVersion: 1,
            card: learned,
            frontSeconds: 2.5,
            backSeconds: 1.25
        ))

        let config = stack.makeSessionConfig(globalRules: .default, seed: 42)
        let queue = ReviewQueueEnvelope(
            presentations: [ReviewPresentation(id: ID.presentation, cardID: ID.learnedCard, isRetry: false, retryNumber: 0, availableAt: Self.graded, gradedAt: nil, translationFirst: true)],
            admittedCardIDs: [ID.learnedCard],
            retryCounts: [ID.learnedCard: 1],
            nextRetryAt: nil
        )
        let session = ReviewSession(id: ID.session, stackID: ID.stack, startedAt: Self.graded, config: config, queue: queue)
        session.activeSeconds = 42
        session.goodCount = 1
        session.revealed = true
        session.showingBack = true
        context.insert(session)

        let record = DailyAdmissionRecord(stackID: ID.stack, dayKey: "2026-11-12", calendarIdentifier: "gregorian", timeZoneIdentifier: "Asia/Yerevan")
        record.record(ID.learnedCard)
        context.insert(record)
        context.insert(AppUsageRecord(dayKey: "2026-11-12", seconds: 321.5))
        try context.save()
    }

    func testWriteBaselineFixture() throws {
        guard let output = ProcessInfo.processInfo.environment["FLIPABULARY_WRITE_STORE_FIXTURE"] else {
            throw XCTSkip("Set FLIPABULARY_WRITE_STORE_FIXTURE to regenerate the shipped-schema fixture.")
        }
        let directory = URL(fileURLWithPath: output, isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(schema: FlipabularySchema.schema, url: directory.appendingPathComponent(Self.storeName))
        var container: ModelContainer? = try ModelContainer(for: FlipabularySchema.schema, configurations: [configuration])
        try populate(try XCTUnwrap(container?.mainContext))
        container = nil
    }

    func testCurrentSchemaIsTheLatestVersionedSchema() {
        let latest = FlipabularyMigrationPlan.schemas.last
        XCTAssertNotNil(latest)
        let latestNames = Set(latest?.models.map { String(describing: $0) } ?? [])
        let appNames = Set(FlipabularySchema.models.map { String(describing: $0) })
        XCTAssertEqual(latestNames, appNames, "the app must always run on the newest versioned schema")
    }

    func testShippedStoreOpensWithEveryValueIntact() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.fixtureDirectory, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.contains { $0.lastPathComponent == Self.storeName }, "Fixture store is missing")
        let workDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("baseline-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDirectory) }
        for file in files where file.lastPathComponent.hasPrefix(Self.storeName) {
            try FileManager.default.copyItem(at: file, to: workDirectory.appendingPathComponent(file.lastPathComponent))
        }

        // Open exactly the way the app does, including the migration plan. The second time there is nothing to migrate.
        let store = workDirectory.appendingPathComponent(Self.storeName)
        XCTAssertEqual(FlipabularyMigrationPlan.schemas.last?.versionIdentifier, Schema.Version(2, 0, 0))
        try autoreleasepool {
            let container = try PersistenceContainer.openStore(at: store)
            defer { withExtendedLifetime(container) {} }
            let context = container.mainContext
            try checkEveryValue(in: context)
            // The new fields are there, empty, and can be written.
            let card = try XCTUnwrap(context.fetch(FetchDescriptor<VocabularyCard>()).first { $0.id == ID.learnedCard })
            XCTAssertNil(card.recording)
            XCTAssertTrue(card.practiceAnswers.isEmpty)
            XCTAssertNil(card.stack?.wordLanguageCode)
            card.recording = Data(repeating: 7, count: 200_000)
            card.stack?.wordLanguageCode = "hy"
            let practice = PracticeSession(startedAt: Self.graded, modes: [.quiz, .typing], plannedWords: 10)
            context.insert(practice)
            context.insert(PracticeAnswer(
                id: UUID(), sessionID: practice.id, mode: .typing, result: .almost,
                isRepeat: false, seconds: 3, timestamp: Self.graded, card: card
            ))
            try context.save()
        }
        try autoreleasepool {
            // The container has to be kept: a context alone does not hold it.
            let container = try PersistenceContainer.openStore(at: store)
            defer { withExtendedLifetime(container) {} }
            let context = container.mainContext
            try checkEveryValue(in: context)
            let card = try XCTUnwrap(context.fetch(FetchDescriptor<VocabularyCard>()).first { $0.id == ID.learnedCard })
            XCTAssertEqual(card.recording?.count, 200_000)
            XCTAssertEqual(card.stack?.wordLanguageCode, "hy")
            XCTAssertEqual(card.practiceAnswers.map(\.mode), [.typing])
            XCTAssertEqual(try context.fetch(FetchDescriptor<PracticeSession>()).first?.modes, [.quiz, .typing])
        }
    }

    /// The stored fields of 1.5 (40) and 1.6 (50). Neither this list nor the frozen classes may ever change.
    func testTheFrozenSchemaIsTheShippedOne() {
        let shipped = [
            "AppUsageRecord": "dayKey,id,seconds",
            "CardLearningState": "appliedMilestonesData?,card?,id,lastGradedAt?,learnedAnchor?,lifecycleRaw,mistakeReturn,nextDueAt?,repeatCount,reviewStageIndex,rulesVersion,stepIndex,totalGrades",
            "DailyAdmissionRecord": "calendarIdentifier,cardIDsData?,dayKey,id,scopeKey,stackID,timeZoneIdentifier",
            "ReviewEvent": "afterLifecycleRaw,afterRepeatCount,backSeconds?,beforeLifecycleRaw,beforeRepeatCount,card?,cardID,frontSeconds?,gradeRaw,id,presentationID,rulesVersion,sessionID,timestamp",
            "ReviewSession": "activeReviewStartedAt?,activeSeconds,againCount,committedPresentationIDsData?,configData?,currentBackSeconds?,currentFaceStartedAt?,currentFrontSeconds?,currentPresentationID?,endedAt?,goodCount,id,lastActiveAt,queueData?,revealed,showingBack,singleCardID?,stackID,startedAt,statusRaw",
            "VocabularyCard": "createdAt,difficultOverride?,id,learningState?,partOfSpeech?,phonetic?,reviewEvents,sourceExample?,stack?,tags,translatedExample?,translation,updatedAt,word",
            "VocabularyStack": "cards,cardsPerSession,createdAt,id,isDefault,name,newCardsPerDay,presentationModeRaw?,shuffleOrder,sortOrder,stepsData?,translationFirst,updatedAt",
            "VocabularyTag": "cards,createdAt,id,name"
        ]
        let schema = Schema(versionedSchema: FlipabularySchemaV1.self)
        let frozen = Dictionary(uniqueKeysWithValues: schema.entities.map { entity in
            let attributes = entity.attributes.map { $0.name + ($0.isOptional ? "?" : "") }
            let relationships = entity.relationships.map { $0.name + ($0.isOptional ? "?" : "") }
            return (entity.name, (attributes + relationships).sorted().joined(separator: ","))
        })
        XCTAssertEqual(frozen, shipped)
    }

    func testAnEmptyShippedLibraryOpens() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("empty-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = directory.appendingPathComponent(Self.storeName)
        try autoreleasepool {
            let schema = Schema(versionedSchema: FlipabularySchemaV1.self)
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: store)])
            try old.mainContext.save()
        }
        // The container has to be kept: a context alone does not hold it.
        let container = try PersistenceContainer.openStore(at: store)
        defer { withExtendedLifetime(container) {} }
        let context = container.mainContext
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<VocabularyStack>()), 0)
        context.insert(VocabularyStack(name: "first"))
        try context.save()
    }

    private func checkEveryValue(in context: ModelContext) throws {
        let stacks = try context.fetch(FetchDescriptor<VocabularyStack>(sortBy: [SortDescriptor(\.sortOrder)]))
        XCTAssertEqual(stacks.map(\.id), [ID.stack, ID.defaultStack])
        let stack = stacks[0]
        XCTAssertEqual(stack.name, "հայերեն 2026")
        XCTAssertFalse(stack.isDefault)
        XCTAssertTrue(stacks[1].isDefault)
        XCTAssertEqual(stack.cardsPerSession, 15)
        XCTAssertEqual(stack.newCardsPerDay, 7)
        XCTAssertFalse(stack.shuffleOrder)
        XCTAssertEqual(stack.presentationMode, .mixed)
        XCTAssertEqual(stack.steps, [60, 600, 86_400])
        XCTAssertEqual(stack.cards.map(\.id), [ID.learnedCard])

        let cards = try context.fetch(FetchDescriptor<VocabularyCard>())
        XCTAssertEqual(Set(cards.map(\.id)), [ID.learnedCard, ID.newCard])
        let card = try XCTUnwrap(cards.first { $0.id == ID.learnedCard })
        XCTAssertEqual(card.word, "սովորել")
        XCTAssertEqual(card.translation, "учить")
        XCTAssertEqual(card.sourceExample, "Ես սովորում եմ։")
        XCTAssertEqual(card.translatedExample, "Я учу.")
        XCTAssertEqual(card.phonetic, "sovorel")
        XCTAssertEqual(card.partOfSpeech, "v")
        XCTAssertEqual(card.difficultOverride, false)
        XCTAssertEqual(card.createdAt, Self.created)
        XCTAssertEqual(card.tags.map(\.id), [ID.tag])
        XCTAssertEqual(card.tags.first?.name, "глаголы")

        let state = try XCTUnwrap(card.learningState)
        XCTAssertEqual(state.snapshot, LearningSnapshot(
            repeatCount: 3,
            lifecycle: .learned,
            stepIndex: 3,
            nextDueAt: Self.due,
            lastGradedAt: Self.graded,
            learnedAnchor: Self.graded,
            appliedMilestones: [0, 1],
            mistakeReturn: false,
            reviewStageIndex: 2
        ))
        XCTAssertEqual(state.totalGrades, 6)
        XCTAssertEqual(cards.first { $0.id == ID.newCard }?.snapshot.lifecycle, .new)

        let event = try XCTUnwrap(card.reviewEvents.first)
        XCTAssertEqual(event.id, ID.event)
        XCTAssertEqual(event.grade, .good)
        XCTAssertEqual(event.timestamp, Self.graded)
        XCTAssertEqual(event.beforeRepeatCount, 2)
        XCTAssertEqual(event.afterRepeatCount, 3)
        XCTAssertEqual(event.frontSeconds, 2.5)
        XCTAssertEqual(event.backSeconds, 1.25)

        let session = try XCTUnwrap(context.fetch(FetchDescriptor<ReviewSession>()).first)
        XCTAssertEqual(session.id, ID.session)
        XCTAssertEqual(session.status, .active)
        XCTAssertEqual(session.activeSeconds, 42)
        XCTAssertTrue(session.revealed && session.showingBack)
        XCTAssertEqual(session.config?.cardsPerSession, 15)
        XCTAssertEqual(session.config?.steps, [60, 600, 86_400])
        XCTAssertEqual(session.config?.presentationMode, .mixed)
        XCTAssertEqual(session.queue().admittedCardIDs, [ID.learnedCard])
        XCTAssertEqual(session.queue().retryCounts, [ID.learnedCard: 1])
        XCTAssertEqual(session.currentPresentation()?.id, ID.presentation)

        let record = try XCTUnwrap(context.fetch(FetchDescriptor<DailyAdmissionRecord>()).first)
        XCTAssertEqual(record.scopeKey, "\(ID.stack.uuidString)|2026-11-12")
        XCTAssertEqual(record.cardIDs, [ID.learnedCard])
        XCTAssertEqual(try context.fetch(FetchDescriptor<AppUsageRecord>()).first?.seconds, 321.5)
    }
}
