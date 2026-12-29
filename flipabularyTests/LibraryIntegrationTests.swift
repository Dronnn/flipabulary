import XCTest
import SwiftData
@testable import flipabulary

@MainActor
final class LibraryIntegrationTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    // MARK: IT-01

    func testCreateEditMoveDeleteAndRelationshipsSurviveRefetch() throws {
        let stack = harness.makeStack(name: "My words")
        let other = harness.makeStack(name: "Spanish B1", isDefault: false)
        try harness.save()

        var draft = CardDraft()
        draft.word = "  café  "
        draft.translation = "  кофейня  "
        draft.sourceExample = "A café."
        draft.translatedExample = "Кафе."
        draft.stackID = stack.id
        draft.tagNames = ["Travel", "travel", "B1"]

        let result = harness.library.saveCard(draft: draft, existing: nil)
        guard case .success(let card) = result else {
            return XCTFail("Save failed: \(result)")
        }
        XCTAssertEqual(card.word, "café")
        XCTAssertEqual(card.translation, "кофейня")
        XCTAssertEqual(Set(card.tags.map(\.name)), ["Travel", "B1"])
        XCTAssertEqual(card.learningState?.lifecycle, .new)
        XCTAssertEqual(card.stack?.id, stack.id)

        card.learningState?.repeatCount = 2
        card.learningState?.lifecycle = .learning
        try harness.save()

        var edit = CardDraft(card: card)
        edit.word = "café noir"
        edit.stackID = other.id
        switch harness.library.saveCard(draft: edit, existing: card) {
        case .success(let edited):
            XCTAssertEqual(edited.word, "café noir")
            XCTAssertEqual(edited.learningState?.repeatCount, 2)
            XCTAssertEqual(edited.stack?.id, other.id)
        case .failure(let error):
            XCTFail("Edit failed: \(error)")
        }

        let fetched = try harness.context.fetch(FetchDescriptor<VocabularyCard>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched[0].translation, "кофейня")
        XCTAssertEqual(fetched[0].tags.count, 2)

        switch harness.library.deleteCard(card) {
        case .success:
            XCTAssertTrue(try harness.context.fetch(FetchDescriptor<VocabularyCard>()).isEmpty)
        case .failure(let error):
            XCTFail("Delete failed: \(error)")
        }
    }

    func testDuplicateWarningCanBeOverriddenAndExposesExistingCard() throws {
        let stack = harness.makeStack()
        try harness.save()
        var draft = CardDraft()
        draft.word = "Ephemeral"
        draft.translation = "мимолетный"
        draft.stackID = stack.id
        XCTAssertEqual(try XCTUnwrap(harness.library.saveCard(draft: draft, existing: nil).get()).word, "Ephemeral")

        var duplicate = CardDraft()
        duplicate.word = "ephemeral"
        duplicate.translation = "мимолётный"
        duplicate.stackID = stack.id
        switch harness.library.saveCard(draft: duplicate, existing: nil) {
        case .failure(.duplicate(let id)):
            XCTAssertNotNil(harness.library.card(id: id))
        default:
            XCTFail("Expected duplicate warning")
        }

        duplicate.translation = "мимолетный"
        switch harness.library.saveCard(draft: duplicate, existing: nil, addAnyway: true) {
        case .success:
            break
        case .failure(let error):
            XCTFail("Add anyway failed: \(error)")
        }
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<VocabularyCard>()).count, 2)
    }

    func testAppUsageAccumulatesPerDay() {
        harness.maintenance.addAppUsage(seconds: 120, at: harness.clock.now)
        harness.maintenance.addAppUsage(seconds: 30, at: harness.clock.now)
        let key = CalendarTools.dayKey(for: harness.clock.now, calendar: harness.calendar)
        XCTAssertEqual(harness.maintenance.appUsageByDay()[key] ?? 0, 150, accuracy: 0.01)
    }

    func testAppUsageIntervalSplitsAcrossMidnight() {
        let start = testDate("2026-11-06T23:50:00Z")
        let end = testDate("2026-11-07T00:10:00Z")
        harness.maintenance.addAppUsage(from: start, to: end)

        let usage = harness.maintenance.appUsageByDay()
        XCTAssertEqual(usage["2026-11-06"] ?? 0, 600, accuracy: 0.01)
        XCTAssertEqual(usage["2026-11-07"] ?? 0, 600, accuracy: 0.01)
    }

    func testAppUsageIntervalAccumulatesAcrossCalls() {
        let start = testDate("2026-11-07T09:00:00Z")
        let middle = testDate("2026-11-07T09:10:00Z")
        let end = testDate("2026-11-07T09:15:00Z")
        harness.maintenance.addAppUsage(from: start, to: middle)
        harness.maintenance.addAppUsage(from: middle, to: end)

        XCTAssertEqual(harness.maintenance.appUsageByDay()["2026-11-07"] ?? 0, 900, accuracy: 0.01)
    }

    func testAppUsageIntervalIgnoresEmptyAndNegativeRanges() {
        let now = testDate("2026-11-07T10:00:00Z")
        harness.maintenance.addAppUsage(from: now, to: now)
        harness.maintenance.addAppUsage(from: now, to: now.addingTimeInterval(-60))

        XCTAssertTrue(harness.maintenance.appUsageByDay().isEmpty)
    }

    func testAppUsageSecondsAtDateKeepsThatDaysAttribution() {
        let date = testDate("2026-11-07T23:59:00Z")
        harness.maintenance.addAppUsage(seconds: 120, at: date)

        let usage = harness.maintenance.appUsageByDay()
        XCTAssertEqual(usage["2026-11-07"] ?? 0, 120, accuracy: 0.01)
        XCTAssertNil(usage["2026-11-06"])
    }

    func testAppUsageSecondsEndingAfterMidnightSplitsAcrossDays() {
        harness.maintenance.addAppUsage(seconds: 120, at: testDate("2026-11-07T00:01:00Z"))

        let usage = harness.maintenance.appUsageByDay()
        XCTAssertEqual(usage["2026-11-06"] ?? 0, 60, accuracy: 0.01)
        XCTAssertEqual(usage["2026-11-07"] ?? 0, 60, accuracy: 0.01)
    }

    func testAppUsageIntervalUsesTheMaintenanceCalendarTimeZone() {
        let calendar = testCalendar(timeZone: "America/New_York")
        harness.maintenance.calendar = calendar
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 23, minute: 30))!
        let end = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 0, minute: 30))!

        harness.maintenance.addAppUsage(from: start, to: end)

        let usage = harness.maintenance.appUsageByDay()
        XCTAssertEqual(usage["2026-11-07"] ?? 0, 1_800, accuracy: 0.01)
        XCTAssertEqual(usage["2026-11-08"] ?? 0, 1_800, accuracy: 0.01)
    }

    func testAppUsageIntervalOnDSTSpringForwardDayUsesTwentyThreeHours() {
        let calendar = testCalendar(timeZone: "America/New_York")
        harness.maintenance.calendar = calendar
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 0, minute: 0))!
        let end = calendar.date(byAdding: .day, value: 1, to: start)!

        harness.maintenance.addAppUsage(from: start, to: end)

        XCTAssertEqual(harness.maintenance.appUsageByDay()["2026-03-08"] ?? 0, 23 * 3_600, accuracy: 0.01)
    }

    func testDuplicateInLibraryFindsTheSameWordInAnotherStack() throws {
        let first = harness.makeStack(name: "First")
        let second = harness.makeStack(name: "Second", isDefault: false)
        let existing = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: first)
        try harness.save()

        var draft = CardDraft()
        draft.word = "EPHEMERAL"
        draft.translation = "мимолетный"
        draft.stackID = second.id

        let duplicate = try XCTUnwrap(harness.library.duplicateInLibrary(of: draft))
        XCTAssertEqual(duplicate.id, existing.id)
        XCTAssertEqual(duplicate.stack?.name, "First")
    }

    /// A reversed pair (дом/house next to house/дом) gets a quiet hint in the editor, never a block.
    func testReversedPairIsFoundAcrossStacksAndStillSaves() async throws {
        let first = harness.makeStack(name: "First")
        let second = harness.makeStack(name: "Second", isDefault: false)
        let existing = harness.makeCard(word: "house", translation: "дом", stack: first)
        try harness.save()

        var draft = CardDraft()
        draft.word = "  Дом "
        draft.translation = "HOUSE"
        draft.stackID = second.id

        let found = await harness.library.reversedPair(of: draft)
        let reversed = try XCTUnwrap(found)
        XCTAssertEqual(reversed.id, existing.id)
        XCTAssertNil(harness.library.duplicateWarning(for: draft, existing: nil), "a reversed pair is not a duplicate")
        guard case .success = harness.library.saveCard(draft: draft, existing: nil) else {
            return XCTFail("Saving a reversed pair must be allowed")
        }
        draft.stackID = first.id
        guard case .success = harness.library.saveCard(draft: draft, existing: nil) else {
            return XCTFail("Saving a reversed pair in the same stack must be allowed too")
        }
    }

    func testSameWordWithAnotherTranslationIsFoundAcrossStacks() async throws {
        let first = harness.makeStack(name: "First")
        let second = harness.makeStack(name: "Second", isDefault: false)
        let existing = harness.makeCard(word: "bank", translation: "берег", stack: first)
        try harness.save()

        var draft = CardDraft()
        draft.stackID = second.id
        draft.word = "  BANK "
        let found1 = await harness.library.sameWordWithAnotherTranslation(of: draft)
        XCTAssertEqual(found1?.id, existing.id, "found before the translation is typed")
        draft.translation = "банк"
        let found2 = await harness.library.sameWordWithAnotherTranslation(of: draft)
        XCTAssertEqual(found2?.id, existing.id)
        guard case .success = harness.library.saveCard(draft: draft, existing: nil) else {
            return XCTFail("The hint never blocks saving")
        }
    }

    func testSameWordHintIgnoresTheSameTranslationTheCardItselfAndOtherWords() async throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "bank", translation: "берег", stack: stack)
        try harness.save()

        var draft = CardDraft()
        draft.stackID = stack.id
        draft.word = "banks"
        let found3 = await harness.library.sameWordWithAnotherTranslation(of: draft)
        XCTAssertNil(found3, "a different word is not the same word")
        draft.word = "Bänk"
        draft.translation = "Берег"
        let found4 = await harness.library.sameWordWithAnotherTranslation(of: draft)
        XCTAssertNil(found4, "the same pair is a duplicate, not a hint")
        draft.word = " "
        let found5 = await harness.library.sameWordWithAnotherTranslation(of: draft)
        XCTAssertNil(found5)

        var edit = CardDraft(card: card)
        edit.translation = "банк"
        let found6 = await harness.library.sameWordWithAnotherTranslation(of: edit, excluding: card.id)
        XCTAssertNil(found6, "a card never hints at itself")
    }

    func testReversedPairHintIgnoresTheSameDirectionTheCardItselfAndEmptyFields() async throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "house", translation: "дом", stack: stack)
        let symmetric = harness.makeCard(word: "ok", translation: "ok", stack: stack)
        try harness.save()

        var draft = CardDraft()
        draft.stackID = stack.id
        draft.word = "house"
        draft.translation = "дом"
        let found7 = await harness.library.reversedPair(of: draft)
        XCTAssertNil(found7, "same direction is a duplicate, not a reversed pair")

        let found8 = await harness.library.reversedPair(of: CardDraft(card: symmetric), excluding: symmetric.id)
        XCTAssertNil(found8)
        var edit = CardDraft(card: card)
        edit.word = "дом"
        edit.translation = "house"
        let found9 = await harness.library.reversedPair(of: edit, excluding: card.id)
        XCTAssertNil(found9, "a card is never its own reversed pair")

        draft.word = "дом"
        draft.translation = ""
        let found10 = await harness.library.reversedPair(of: draft)
        XCTAssertNil(found10)
    }

    func testEditingMetadataDoesNotWarnAboutDuplicatePairElsewhere() throws {
        let first = harness.makeStack(name: "First")
        let second = harness.makeStack(name: "Second", isDefault: false)
        let card = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: first)
        harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: second)
        try harness.save()

        var draft = CardDraft(card: card)
        draft.tagNames = ["B1"]
        draft.sourceExample = "An ephemeral feeling."
        XCTAssertFalse(harness.library.pairChanged(draft: draft, from: card))
        XCTAssertNil(harness.library.duplicateWarning(for: draft, existing: card))

        switch harness.library.saveCard(draft: draft, existing: card) {
        case .success(let saved):
            XCTAssertEqual(saved.tags.map(\.name), ["B1"])
            XCTAssertEqual(saved.sourceExample, "An ephemeral feeling.")
        case .failure(let error):
            XCTFail("Metadata edit failed: \(error)")
        }
    }

    func testPairComparisonIgnoresCaseAndWhitespace() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: stack)
        try harness.save()

        var draft = CardDraft(card: card)
        draft.word = "  EPHEMERAL "
        draft.translation = "Мимолетный  "
        XCTAssertFalse(harness.library.pairChanged(draft: draft, from: card))
    }

    func testEditingPairStillWarnsAboutDuplicateElsewhere() throws {
        let first = harness.makeStack(name: "First")
        let second = harness.makeStack(name: "Second", isDefault: false)
        let card = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: first)
        let duplicate = harness.makeCard(word: "fleeting", translation: "мимолетный", stack: second)
        try harness.save()

        var draft = CardDraft(card: card)
        draft.word = "Fleeting"
        XCTAssertTrue(harness.library.pairChanged(draft: draft, from: card))
        XCTAssertEqual(harness.library.duplicateWarning(for: draft, existing: card)?.id, duplicate.id)
    }

    func testSaveCardSkipsStackDuplicateCheckWhenPairIsUnchanged() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: stack)
        harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: stack)
        try harness.save()

        var draft = CardDraft(card: card)
        draft.tagNames = ["B1"]
        switch harness.library.saveCard(draft: draft, existing: card) {
        case .success(let saved):
            XCTAssertEqual(saved.tags.map(\.name), ["B1"])
        case .failure(let error):
            XCTFail("Metadata edit failed: \(error)")
        }
    }

    func testMovingAWordToAStackThatHasItWarns() throws {
        let first = harness.makeStack(name: "First")
        let second = harness.makeStack(name: "Second", isDefault: false)
        let card = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: first)
        let there = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: second)
        try harness.save()
        var draft = CardDraft(card: card)
        draft.stackID = second.id
        XCTAssertEqual(harness.library.duplicateWarning(for: draft, existing: card)?.id, there.id)
        guard case .failure(.duplicate(let id)) = harness.library.saveCard(draft: draft, existing: card) else { return XCTFail("moved without a word") }
        XCTAssertEqual(id, there.id)
        XCTAssertNoThrow(try harness.library.saveCard(draft: draft, existing: card, addAnyway: true).get())
    }

    /// "cat" was changed into "dog", which is there already: the voice that says "cat" stays with its word.
    func testTheVoiceOfAnotherWordIsNotTakenOver() {
        var cat = CardDraft()
        cat.word = "cat"
        cat.recording = Data("cat".utf8)
        cat.sourceExample = "A cat."
        var typed = cat
        typed.word = "dog"
        typed.phonetic = "dɒɡ"
        let dog = CardDraft().filled(from: typed.changes(since: cat))
        XCTAssertNil(dog.recording)
        XCTAssertEqual(dog.sourceExample, "")
        XCTAssertEqual(dog.phonetic, "dɒɡ")
        typed.recording = Data("dog".utf8)
        XCTAssertEqual(typed.changes(since: cat).recording, typed.recording)
        // Only the tag that was added goes over, not those of "cat".
        cat.tagNames = ["pets", "home"]
        typed.tagNames = ["pets", "home", "outside"]
        XCTAssertEqual(CardDraft().filled(from: typed.changes(since: cat)).tagNames, ["outside"])
    }

    func testSaveCardStillChecksStackDuplicateWhenPairChanges() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "ephemeral", translation: "мимолетный", stack: stack)
        let duplicate = harness.makeCard(word: "fleeting", translation: "мимолетный", stack: stack)
        try harness.save()

        var draft = CardDraft(card: card)
        draft.word = "fleeting"
        switch harness.library.saveCard(draft: draft, existing: card) {
        case .failure(.duplicate(let id)):
            XCTAssertEqual(id, duplicate.id)
        default:
            XCTFail("Expected duplicate warning")
        }
    }

    func testInvalidDraftDoesNotPersistAnything() throws {
        let stack = harness.makeStack()
        try harness.save()
        var draft = CardDraft()
        draft.word = "   "
        draft.translation = "   "
        draft.stackID = stack.id
        switch harness.library.saveCard(draft: draft, existing: nil) {
        case .failure(.invalid(let validation)):
            XCTAssertNotNil(validation.wordError)
            XCTAssertNotNil(validation.translationError)
        default:
            XCTFail("Expected validation failure")
        }
        XCTAssertTrue(try harness.context.fetch(FetchDescriptor<VocabularyCard>()).isEmpty)
    }

    func testStacksCanBeReorderedAndNewStacksAppearFirst() throws {
        let first = harness.makeStack(name: "First", isDefault: true)
        let second = harness.makeStack(name: "Second", isDefault: false)
        let third = harness.makeStack(name: "Third", isDefault: false)
        try harness.save()

        switch harness.library.reorderStacks([third.id, first.id, second.id]) {
        case .success:
            break
        case .failure(let error):
            XCTFail("Reorder failed: \(error)")
        }
        XCTAssertEqual(harness.library.stacks().map(\.name), ["Third", "First", "Second"])

        switch harness.library.createStack(named: "New") {
        case .success:
            break
        case .failure(let error):
            XCTFail("Create failed: \(error)")
        }
        XCTAssertEqual(harness.library.stacks().map(\.name), ["New", "Third", "First", "Second"])
    }

    func testStackDeletionChoices() throws {
        let myWords = harness.makeStack(name: "My words", isDefault: true)
        let move = harness.makeStack(name: "Move", isDefault: false)
        let delete = harness.makeStack(name: "Delete", isDefault: false)
        let movedCard = harness.makeCard(word: "move-me", stack: move)
        let deletedCard = harness.makeCard(word: "delete-me", stack: delete)
        try harness.save()

        switch harness.library.deleteStack(move, mode: .moveCardsToDefault) {
        case .success:
            XCTAssertEqual(movedCard.stack?.id, myWords.id)
        case .failure(let error):
            XCTFail("Move delete failed: \(error)")
        }

        switch harness.library.deleteStack(delete, mode: .deleteCards) {
        case .success:
            XCTAssertNil(harness.library.card(id: deletedCard.id))
        case .failure(let error):
            XCTFail("Card delete failed: \(error)")
        }

        switch harness.library.deleteStack(myWords, mode: .deleteCards) {
        case .failure:
            break
        case .success:
            XCTFail("Default stack must not be deletable")
        }
    }

    func testTagsAreCaseInsensitivelyDeduplicated() throws {
        let stack = harness.makeStack()
        try harness.save()
        var draft = CardDraft()
        draft.word = "work"
        draft.translation = "работа"
        draft.stackID = stack.id
        draft.tagNames = ["Work", "WORK", "work"]
        _ = harness.library.saveCard(draft: draft, existing: nil)
        XCTAssertEqual(try harness.context.fetch(FetchDescriptor<VocabularyTag>()).count, 1)
    }

    func testFileBackedStoreReopensWithUnicodeAndRelationships() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("flipabulary-store-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("library.store")
        let configuration = ModelConfiguration(schema: FlipabularySchema.schema, url: url)
        var container: ModelContainer? = try ModelContainer(for: FlipabularySchema.schema, configurations: [configuration])
        let stackID = UUID()
        let cardID = UUID()
        do {
            let context = try XCTUnwrap(container?.mainContext)
            let stack = VocabularyStack(id: stackID, name: "Японский", isDefault: true)
            let tag = VocabularyTag(name: "旅行")
            context.insert(stack)
            context.insert(tag)
            let card = VocabularyCard(
                id: cardID,
                word: "旅行",
                translation: "путешествие",
                sourceExample: "旅行が好きです。",
                translatedExample: "Я люблю путешествовать.",
                stack: stack,
                tags: [tag]
            )
            context.insert(card)
            try context.save()
            container = nil
        }

        let reopened = try ModelContainer(for: FlipabularySchema.schema, configurations: [configuration])
        let cards = try reopened.mainContext.fetch(FetchDescriptor<VocabularyCard>())
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards[0].id, cardID)
        XCTAssertEqual(cards[0].word, "旅行")
        XCTAssertEqual(cards[0].stack?.id, stackID)
        XCTAssertEqual(cards[0].tags.first?.name, "旅行")
        XCTAssertEqual(cards[0].learningState?.lifecycle, .new)
    }
    func testFileBackedStorePreservesCompleteSchedulingSnapshots() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("schedule-store-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let configuration = ModelConfiguration(schema: FlipabularySchema.schema, url: directory.appendingPathComponent("library.store"))
        let now = harness.clock.now
        let snapshots = [
            LearningSnapshot(repeatCount: 3, lifecycle: .learning, stepIndex: 2, nextDueAt: now.addingTimeInterval(600), lastGradedAt: now, learnedAnchor: nil, appliedMilestones: [], mistakeReturn: false),
            LearningSnapshot(repeatCount: 8, lifecycle: .learned, stepIndex: 8, nextDueAt: now.addingTimeInterval(-1), lastGradedAt: now.addingTimeInterval(-7 * 86_400), learnedAnchor: now.addingTimeInterval(-7 * 86_400), appliedMilestones: [0, 1, 2], mistakeReturn: false, reviewStageIndex: 2),
            LearningSnapshot(repeatCount: 9, lifecycle: .learned, stepIndex: 8, nextDueAt: nil, lastGradedAt: now, learnedAnchor: now, appliedMilestones: [0, 1, 2, 3, 4], mistakeReturn: false, reviewStageIndex: 5)
        ]
        let ids = snapshots.map { _ in UUID() }
        do {
            let container = try ModelContainer(for: FlipabularySchema.schema, configurations: [configuration])
            let context = container.mainContext
            let stack = VocabularyStack(name: "Persisted")
            context.insert(stack)
            for (index, snapshot) in snapshots.enumerated() {
                let card = VocabularyCard(id: ids[index], word: "word \(index)", translation: "translation", stack: stack)
                context.insert(card)
                card.learningState?.apply(snapshot, rulesVersion: 7)
                card.learningState?.totalGrades = 20 + index
            }
            try context.save()
        }
        let reopened = try ModelContainer(for: FlipabularySchema.schema, configurations: [configuration])
        let cards = try reopened.mainContext.fetch(FetchDescriptor<VocabularyCard>())
        XCTAssertEqual(cards.count, 3)
        for (index, expected) in snapshots.enumerated() {
            let card = try XCTUnwrap(cards.first { $0.id == ids[index] })
            XCTAssertEqual(card.snapshot, expected)
            XCTAssertEqual(card.learningState?.rulesVersion, 7)
            XCTAssertEqual(card.learningState?.totalGrades, 20 + index)
            XCTAssertEqual(card.snapshot.isFullyMastered, index == 2)
        }
    }

}
