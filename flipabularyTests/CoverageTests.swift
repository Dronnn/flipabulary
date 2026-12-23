import Foundation
import SwiftData
import XCTest
@testable import flipabulary

@MainActor
final class CoverageTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func start(_ stack: VocabularyStack) throws -> ReviewSession {
        guard case .started(let id) = harness.review.requestReview(scopeID: stack.id) else {
            throw XCTSkip("session did not start")
        }
        return try XCTUnwrap(harness.review.session(id: id))
    }

    // MARK: Helpers

    private func displayCard(
        id: UUID = UUID(),
        word: String,
        translation: String = "перевод",
        stackID: UUID = UUID(),
        stackName: String = "My words",
        lifecycle: CardLifecycle = .new,
        repeatCount: Int = 0,
        createdAt: Date = Date(timeIntervalSince1970: 0),
        recentGrades: [CardHistoryItem] = [],
        difficultOverride: Bool? = nil
    ) -> CardDisplayModel {
        CardDisplayModel(
            id: id,
            word: word,
            translation: translation,
            sourceExample: nil,
            translatedExample: nil,
            phonetic: nil,
            partOfSpeech: nil,
            stackID: stackID,
            stackName: stackName,
            tagNames: [],
            lifecycle: lifecycle,
            repeatCount: repeatCount,
            threshold: LearningRules.default.correctThreshold,
            nextDueAt: nil,
            createdAt: createdAt,
            recentGrades: recentGrades,
            difficultOverride: difficultOverride
        )
    }

    // MARK: PracticeLibrary

    func testPracticeLibrarySelectsTheCardsOfEveryScope() {
        let stackA = UUID()
        let stackB = UUID()
        let setID = UUID()
        let unknown = UUID()
        let one = displayCard(id: UUID(), word: "one", stackID: stackA, lifecycle: .new)
        let two = displayCard(id: UUID(), word: "two", stackID: stackA, lifecycle: .learning, difficultOverride: true)
        let three = displayCard(
            id: UUID(),
            word: "three",
            stackID: stackB,
            lifecycle: .learned,
            recentGrades: [
                CardHistoryItem(grade: .again, timestamp: Date(timeIntervalSince1970: 1)),
                CardHistoryItem(grade: .again, timestamp: Date(timeIntervalSince1970: 2))
            ]
        )
        let four = displayCard(
            id: UUID(),
            word: "four",
            stackID: stackB,
            lifecycle: .learning,
            recentGrades: [
                CardHistoryItem(grade: .again, timestamp: Date(timeIntervalSince1970: 1)),
                CardHistoryItem(grade: .again, timestamp: Date(timeIntervalSince1970: 2))
            ],
            difficultOverride: false
        )
        let set = WidgetWordSet(id: setID, name: "Set", cardIDs: [one.id, unknown, three.id])
        let library = PracticeLibrary(
            cards: [one, two, three, four],
            sets: [set],
            mistakes: [one.id, four.id]
        )

        XCTAssertEqual(library.cards(in: .all).map(\.word), ["one", "two", "three", "four"])
        XCTAssertEqual(library.cards(in: .stack(stackA)).map(\.word), ["one", "two"])
        XCTAssertEqual(library.cards(in: .stack(unknown)), [])
        XCTAssertEqual(library.cards(in: .wordSet(setID)).map(\.word), ["one", "three"])
        XCTAssertEqual(library.cards(in: .wordSet(unknown)), [])
        XCTAssertEqual(library.cards(in: .difficult).map(\.word), ["two", "three"])
        XCTAssertEqual(library.cards(in: .mistakes).map(\.word), ["one", "four"])
        XCTAssertEqual(library.cards(in: .words([one.id, unknown, three.id])).map(\.word), ["one", "three"])
    }

    func testPracticeLibraryTakesOnlyKnownCardsOfASet() {
        let stack = UUID()
        let first = displayCard(word: "first", stackID: stack)
        let second = displayCard(word: "second", stackID: stack)
        let third = displayCard(word: "third", stackID: stack)
        let unknown = UUID()
        let set = WidgetWordSet(name: "Set", cardIDs: [third.id, unknown, first.id])
        let library = PracticeLibrary(cards: [first, second, third], sets: [set], mistakes: [])

        // The order does not matter: a practice shuffles.
        XCTAssertEqual(Set(library.cards(in: .wordSet(set.id)).map(\.word)), ["third", "first"])
        XCTAssertEqual(Set(library.cards(in: .words([third.id, unknown, first.id])).map(\.word)), ["third", "first"])
    }

    // MARK: LibraryService writes and reads

    func testLibraryWriteErrorDescriptionsArePresentAndDifferent() {
        let errors: [LibraryWriteError] = [
            .invalid(CardValidation.valid),
            .duplicate(UUID()),
            .missingStack,
            .invalidName("Use another name."),
            .storage("Disk is full.")
        ]
        let descriptions = errors.map { $0.errorDescription ?? "" }

        XCTAssertEqual(descriptions, [
            "Check the highlighted fields.",
            "This word and translation already exist in the selected stack.",
            "Choose a stack before saving.",
            "Use another name.",
            "Disk is full."
        ])
        XCTAssertFalse(descriptions.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        XCTAssertEqual(Set(descriptions).count, errors.count)
    }

    func testSaveCardRejectsAnEmptyWord() throws {
        let stack = harness.makeStack()
        try harness.save()
        var draft = CardDraft()
        draft.word = "   "
        draft.translation = "перевод"
        draft.stackID = stack.id

        switch harness.library.saveCard(draft: draft, existing: nil) {
        case .failure(.invalid(let validation)):
            XCTAssertEqual(validation.wordError, "Enter a word.")
            XCTAssertNil(validation.translationError)
            XCTAssertNil(validation.stackError)
        default:
            XCTFail("Expected validation failure")
        }
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<VocabularyCard>()), 0)
    }

    func testSaveCardRejectsAnUnknownStack() throws {
        let stack = harness.makeStack()
        try harness.save()
        let existing = harness.makeCard(word: "existing", stack: stack)
        try harness.save()
        var draft = CardDraft()
        draft.word = "word"
        draft.translation = "перевод"
        draft.stackID = UUID()

        switch harness.library.saveCard(draft: draft, existing: nil) {
        case .failure(.invalid(let validation)):
            XCTAssertEqual(validation.stackError, "Choose a stack.")
            XCTAssertNil(validation.wordError)
            XCTAssertNil(validation.translationError)
        default:
            XCTFail("Expected validation failure")
        }
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<VocabularyCard>()), 1)
        XCTAssertNotNil(harness.library.card(id: existing.id))
    }

    func testSaveCardRejectsADuplicateUnlessAddAnyway() throws {
        let stack = harness.makeStack()
        let existing = harness.makeCard(word: "café", translation: "кофейня", stack: stack)
        try harness.save()
        var draft = CardDraft()
        draft.word = "CAFÉ"
        draft.translation = "кофейня"
        draft.stackID = stack.id

        switch harness.library.saveCard(draft: draft, existing: nil) {
        case .failure(.duplicate(let id)):
            XCTAssertEqual(id, existing.id)
        default:
            XCTFail("Expected duplicate warning")
        }
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<VocabularyCard>()), 1)

        switch harness.library.saveCard(draft: draft, existing: nil, addAnyway: true) {
        case .success(let saved):
            XCTAssertNotEqual(saved.id, existing.id)
            XCTAssertEqual(saved.word, "CAFÉ")
            XCTAssertEqual(saved.translation, "кофейня")
            XCTAssertEqual(saved.stack?.id, stack.id)
        case .failure(let error):
            XCTFail("Add anyway failed: \(error)")
        }
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<VocabularyCard>()), 2)
    }

    func testComputeStackDisplaysCountsSavedDueAndLearned() async throws {
        let mine = harness.makeStack()
        harness.makeCard(word: "new", stack: mine)
        let other = harness.makeStack(name: "Other", isDefault: false, newCardsPerDay: 0)
        harness.makeCard(word: "waiting new", stack: other)
        harness.makeCard(
            word: "due learning",
            stack: other,
            lifecycle: .learning,
            repeatCount: 1,
            nextDueAt: harness.clock.now.addingTimeInterval(-60)
        )
        harness.makeCard(
            word: "learned later",
            stack: other,
            lifecycle: .learned,
            repeatCount: 5,
            nextDueAt: harness.clock.now.addingTimeInterval(86_400)
        )
        try harness.save()

        let displays = await harness.library.computeStackDisplays(
            rules: .default,
            now: harness.clock.now,
            calendar: harness.calendar
        )
        XCTAssertEqual(displays?.count, 2)
        let byID = Dictionary(uniqueKeysWithValues: (displays ?? []).map { ($0.id, $0) })
        XCTAssertEqual(
            byID[mine.id],
            StackDisplayModel(id: mine.id, name: mine.displayName, savedCount: 1, dueCount: 1, learnedCount: 0)
        )
        XCTAssertEqual(
            byID[other.id],
            StackDisplayModel(id: other.id, name: "Other", savedCount: 3, dueCount: 1, learnedCount: 1)
        )
    }

    func testComputeStackDisplaysIsEmptyWithoutStacks() async throws {
        let displays = await harness.library.computeStackDisplays(
            rules: .default,
            now: harness.clock.now,
            calendar: harness.calendar
        )
        XCTAssertNotNil(displays)
        XCTAssertEqual(displays?.count, 0)
    }

    func testRecentGradesByCardAreNewestFirstAndCappedPerWord() throws {
        let stack = harness.makeStack()
        let first = harness.makeCard(word: "first", stack: stack)
        let second = harness.makeCard(word: "second", stack: stack)
        try harness.save()
        let now = harness.clock.now
        let firstDates = [-400.0, -300, -200, -100].map { now.addingTimeInterval($0) }
        let secondDates = [-350.0, -50].map { now.addingTimeInterval($0) }
        harness.addEvent(to: first, grade: .good, at: firstDates[0])
        harness.addEvent(to: first, grade: .again, at: firstDates[1])
        harness.addEvent(to: first, grade: .good, at: firstDates[2])
        harness.addEvent(to: first, grade: .again, at: firstDates[3])
        harness.addEvent(to: second, grade: .again, at: secondDates[0])
        harness.addEvent(to: second, grade: .good, at: secondDates[1])
        try harness.save()

        let grades = harness.library.recentGradesByCard(limit: 2)
        XCTAssertEqual(grades, [
            first.id: [
                CardHistoryItem(grade: .again, timestamp: firstDates[3]),
                CardHistoryItem(grade: .good, timestamp: firstDates[2])
            ],
            second.id: [
                CardHistoryItem(grade: .good, timestamp: secondDates[1]),
                CardHistoryItem(grade: .again, timestamp: secondDates[0])
            ]
        ])
        XCTAssertTrue(harness.library.recentGradesByCard(limit: 0).isEmpty)
    }

    func testRecentGradesByCardDefaultsToFiveNewestPerWord() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "word", stack: stack)
        try harness.save()
        let now = harness.clock.now
        for offset in 0..<7 {
            harness.addEvent(
                to: card,
                grade: offset.isMultiple(of: 2) ? .good : .again,
                at: now.addingTimeInterval(TimeInterval(offset))
            )
        }
        try harness.save()

        let grades = harness.library.recentGradesByCard()[card.id] ?? []
        XCTAssertEqual(grades.map(\.timestamp), [6, 5, 4, 3, 2].map { now.addingTimeInterval(TimeInterval($0)) })
        XCTAssertEqual(grades.map(\.grade), [.good, .again, .good, .again, .good])
    }

    // MARK: LibraryQuery

    func testCardListIndexRemovingUpdatesAllAndItsStackCounts() {
        let stackA = UUID()
        let stackB = UUID()
        let first = displayCard(
            word: "first",
            stackID: stackA,
            lifecycle: .new,
            createdAt: Date(timeIntervalSince1970: 1)
        )
        let second = displayCard(
            word: "second",
            stackID: stackA,
            lifecycle: .learning,
            createdAt: Date(timeIntervalSince1970: 2),
            difficultOverride: true
        )
        let third = displayCard(
            word: "third",
            stackID: stackB,
            lifecycle: .learned,
            repeatCount: 5,
            createdAt: Date(timeIntervalSince1970: 3)
        )
        let index = CardListIndex(cards: [first, second, third])
        assertAggregate(index.aggregate(stackID: nil), saved: 3, new: 1, learning: 1, learned: 1, difficult: 1)
        assertAggregate(index.aggregate(stackID: stackA), saved: 2, new: 1, learning: 1, learned: 0, difficult: 1)
        assertAggregate(index.aggregate(stackID: stackB), saved: 1, new: 0, learning: 0, learned: 1, difficult: 0)

        let withoutSecond = index.removing(cardID: second.id)
        assertAggregate(withoutSecond.aggregate(stackID: nil), saved: 2, new: 1, learning: 0, learned: 1, difficult: 0)
        assertAggregate(withoutSecond.aggregate(stackID: stackA), saved: 1, new: 1, learning: 0, learned: 0, difficult: 0)
        assertAggregate(withoutSecond.aggregate(stackID: stackB), saved: 1, new: 0, learning: 0, learned: 1, difficult: 0)

        let withoutThird = index.removing(cardID: third.id)
        assertAggregate(withoutThird.aggregate(stackID: stackB), saved: 0, new: 0, learning: 0, learned: 0, difficult: 0)

        let unchanged = index.removing(cardID: UUID())
        assertAggregate(unchanged.aggregate(stackID: nil), saved: 3, new: 1, learning: 1, learned: 1, difficult: 1)
        assertAggregate(unchanged.aggregate(stackID: stackA), saved: 2, new: 1, learning: 1, learned: 0, difficult: 1)
        XCTAssertEqual(
            unchanged.filter(stackID: nil, filter: .all, search: "").map(\.id),
            [first.id, second.id, third.id]
        )
    }

    func testLibraryQueryRecentGradesSortsNewestFirstAndAppliesLimit() {
        let now = testDate("2026-11-07T10:00:00Z")
        func event(_ grade: ReviewGrade, offset: TimeInterval) -> ReviewEvent {
            ReviewEvent(
                presentationID: UUID(),
                sessionID: UUID(),
                cardID: UUID(),
                grade: grade,
                timestamp: now.addingTimeInterval(offset),
                beforeRepeatCount: 0,
                afterRepeatCount: 1,
                beforeLifecycle: .new,
                afterLifecycle: .learning,
                rulesVersion: 1,
                card: nil
            )
        }

        let events = [
            event(.good, offset: -300),
            event(.again, offset: -100),
            event(.good, offset: -200),
            event(.again, offset: -400)
        ]
        let limited = LibraryQuery.recentGrades(from: events, limit: 3)
        XCTAssertEqual(limited, [
            CardHistoryItem(grade: .again, timestamp: now.addingTimeInterval(-100)),
            CardHistoryItem(grade: .good, timestamp: now.addingTimeInterval(-200)),
            CardHistoryItem(grade: .good, timestamp: now.addingTimeInterval(-300))
        ])

        let seven = (1...7).map { offset in
            event(offset.isMultiple(of: 2) ? .good : .again, offset: TimeInterval(-offset * 100))
        }
        let byDefault = LibraryQuery.recentGrades(from: seven)
        XCTAssertEqual(byDefault.map(\.timestamp), [-100, -200, -300, -400, -500].map { now.addingTimeInterval(TimeInterval($0)) })
        XCTAssertEqual(byDefault.map(\.grade), [.again, .good, .again, .good, .again])
        XCTAssertTrue(LibraryQuery.recentGrades(from: events, limit: 0).isEmpty)
    }

    private func assertAggregate(
        _ aggregate: LibraryAggregate,
        saved: Int,
        new: Int,
        learning: Int,
        learned: Int,
        difficult: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(aggregate.saved, saved, file: file, line: line)
        XCTAssertEqual(aggregate.new, new, file: file, line: line)
        XCTAssertEqual(aggregate.learning, learning, file: file, line: line)
        XCTAssertEqual(aggregate.learned, learned, file: file, line: line)
        XCTAssertEqual(aggregate.difficult, difficult, file: file, line: line)
    }

    // MARK: ReviewService

    func testMissedCardIDsListsWordsAnsweredAgainOnceInAnswerOrder() throws {
        let stack = harness.makeStack()
        let first = harness.makeCard(word: "first", stack: stack)
        let second = harness.makeCard(word: "second", stack: stack)
        let third = harness.makeCard(word: "third", stack: stack)
        try harness.save()
        let session = try start(stack)
        let now = harness.clock.now
        XCTAssertEqual(harness.review.missedCardIDs(session), [])

        harness.addEvent(to: first, grade: .again, at: now.addingTimeInterval(1), sessionID: session.id)
        harness.addEvent(to: second, grade: .again, at: now.addingTimeInterval(2), sessionID: session.id)
        harness.addEvent(to: first, grade: .again, at: now.addingTimeInterval(3), sessionID: session.id)
        harness.addEvent(to: third, grade: .good, at: now.addingTimeInterval(4), sessionID: session.id)
        harness.addEvent(to: first, grade: .again, at: now.addingTimeInterval(5), sessionID: UUID())
        harness.addEvent(to: second, grade: .again, at: now.addingTimeInterval(6), sessionID: session.id)
        try harness.save()

        XCTAssertEqual(harness.review.missedCardIDs(session), [first.id, second.id])
    }

    func testRevealAndSetShowingBackDoNothingWithoutACardOnScreen() throws {
        let stack = harness.makeStack()
        harness.makeCard(word: "first", stack: stack)
        try harness.save()
        let session = try start(stack)
        let now = harness.clock.now

        XCTAssertEqual(
            harness.review.grade(session, grade: .again, allowUnrevealed: true),
            .waiting(nextRetryAt: now.addingTimeInterval(60))
        )
        XCTAssertEqual(session.status, .active)
        XCTAssertNil(session.currentPresentationID)
        let lastActive = session.lastActiveAt

        XCTAssertFalse(harness.review.reveal(session))
        XCTAssertFalse(session.revealed)
        XCTAssertFalse(session.showingBack)
        XCTAssertEqual(session.lastActiveAt, lastActive)

        XCTAssertFalse(harness.review.setShowingBack(session, showing: true))
        XCTAssertFalse(session.revealed)
        XCTAssertFalse(session.showingBack)
        XCTAssertEqual(session.lastActiveAt, lastActive)

        let other = harness.makeStack(name: "Other", isDefault: false)
        harness.makeCard(word: "second", stack: other)
        try harness.save()
        let completed = try start(other)
        XCTAssertEqual(harness.review.grade(completed, grade: .good, allowUnrevealed: true), .completed)
        XCTAssertEqual(completed.status, .completed)
        XCTAssertNil(completed.currentPresentationID)
        XCTAssertFalse(harness.review.reveal(completed))
        XCTAssertFalse(harness.review.setShowingBack(completed, showing: true))
    }

    // MARK: Preferences

    func testReminderSetTimeChangesTheLegacySingleTimeAndIgnoresUnknownID() {
        var preferences = ReminderPreferences.default
        XCTAssertNil(preferences.times)
        let unchanged = preferences
        preferences.setTime(UUID(), hour: 7, minute: 30)
        XCTAssertEqual(preferences, unchanged)
        XCTAssertNil(preferences.times)
        XCTAssertEqual(preferences.hour, 20)
        XCTAssertEqual(preferences.minute, 0)

        preferences.setTime(ReminderPreferences.legacyTimeID, hour: 7, minute: 30)
        XCTAssertEqual(preferences.hour, 7)
        XCTAssertEqual(preferences.minute, 30)
        XCTAssertEqual(
            preferences.allTimes,
            [ReminderTime(id: ReminderPreferences.legacyTimeID, hour: 7, minute: 30)]
        )
    }

    func testReminderSetTimeUpdatesOneOfSeveralTimesAndReportsTheFirst() {
        let early = ReminderTime(id: UUID(), hour: 8, minute: 0)
        let late = ReminderTime(id: UUID(), hour: 20, minute: 30)
        var preferences = ReminderPreferences(
            enabled: false,
            hour: 8,
            minute: 0,
            weekdays: Set(1...7),
            stackID: nil,
            soundEnabled: true,
            times: [early, late]
        )

        preferences.setTime(late.id, hour: 22, minute: 15)
        XCTAssertEqual(preferences.allTimes, [early, ReminderTime(id: late.id, hour: 22, minute: 15)])
        XCTAssertEqual(preferences.hour, 8)
        XCTAssertEqual(preferences.minute, 0)

        let unchanged = preferences
        preferences.setTime(UUID(), hour: 1, minute: 2)
        XCTAssertEqual(preferences, unchanged)

        preferences.setTime(late.id, hour: 6, minute: 45)
        XCTAssertEqual(preferences.allTimes, [ReminderTime(id: late.id, hour: 6, minute: 45), early])
        XCTAssertEqual(preferences.hour, 6)
        XCTAssertEqual(preferences.minute, 45)
    }

    func testPreferencesResetRestoresDefaultsOnDisk() throws {
        let suite = "flipabulary.tests.preferences.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        var changed = store.preferences
        changed.appearance = .dark
        changed.language = .russian
        changed.filter = .learning
        changed.rules.steps = [30, 120]
        changed.reminders.enabled = true
        changed.widgetWordSets = [WidgetWordSet(name: "Travel", cardIDs: [UUID()])]
        store.preferences = changed
        XCTAssertEqual(PreferencesStore(defaults: defaults).preferences, changed)

        store.reset()
        XCTAssertEqual(store.preferences, .default)
        XCTAssertNil(store.storageError)
        XCTAssertEqual(PreferencesStore(defaults: defaults).preferences, .default)
        if let data = defaults.data(forKey: PreferencesStore.storageKey) {
            XCTAssertEqual(try JSONDecoder().decode(AppPreferences.self, from: data), .default)
        }
    }

    // MARK: DraftStore

    func testReleasedDraftIsOfferedAgainButRemovedDraftIsNot() throws {
        let suite = "flipabulary.tests.drafts.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DraftStore(defaults: defaults)
        let cardID = UUID()
        var draft = CardDraft()
        draft.word = "sunrise"
        draft.tagNames = ["nature"]
        let word = UnsavedWord(
            id: UUID(),
            cardID: cardID,
            opened: CardDraft(),
            draft: draft,
            date: Date(timeIntervalSince1970: 1)
        )
        store.save(word)
        XCTAssertNil(store.latest)
        XCTAssertNil(store.take(cardID: cardID))

        store.release(word.id)
        XCTAssertEqual(store.latest, word)
        XCTAssertEqual(DraftStore(defaults: defaults).latest, word)
        XCTAssertEqual(store.take(cardID: cardID), word)
        XCTAssertNil(store.latest)

        store.release(word.id)
        XCTAssertEqual(store.latest, word)
        store.remove(word.id)
        XCTAssertNil(store.latest)
        XCTAssertNil(DraftStore(defaults: defaults).latest)
        XCTAssertNil(DraftStore(defaults: defaults).take(cardID: cardID))
    }

    // MARK: ZIPArchiveReader

    func testZIPArchiveReadsStoredAndDeflatedEntries() throws {
        var stored = ZIPSample(content: Data("hello".utf8))
        stored.name = "stored.txt"
        let storedArchive = zipArchive([stored])
        let storedReader = try ZIPArchiveReader(data: storedArchive)
        XCTAssertTrue(storedReader.contains("stored.txt"))
        XCTAssertFalse(storedReader.contains("missing.txt"))
        XCTAssertEqual(try storedReader.data(for: "stored.txt"), Data("hello".utf8))

        let deflateHello = Data([0xcb, 0x48, 0xcd, 0xc9, 0xc9, 0x07, 0x00] as [UInt8])
        var deflated = ZIPSample(content: Data("hello".utf8))
        deflated.name = "deflated.txt"
        deflated.method = 8
        deflated.stored = deflateHello
        let deflatedReader = try ZIPArchiveReader(data: zipArchive([deflated]))
        XCTAssertEqual(try deflatedReader.data(for: "deflated.txt"), Data("hello".utf8))

        var emptyDeflated = ZIPSample(content: Data())
        emptyDeflated.method = 8
        emptyDeflated.stored = Data()
        let emptyReader = try ZIPArchiveReader(data: zipArchive([emptyDeflated]))
        XCTAssertEqual(try emptyReader.data(for: "file.txt"), Data())
    }

    func testZIPArchiveDamagedAndCutDataThrowInsteadOfCrashing() throws {
        let sample = ZIPSample(content: Data("hello".utf8))
        let valid = zipArchive([sample])
        let invalidArchive = ZIPArchiveError.invalidArchive

        assertZIPError(invalidArchive, try ZIPArchiveReader(data: Data()))
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: Data(repeating: 0xAB, count: 21)))
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: Data(repeating: 0xAB, count: 100)))
        for cut in [0, 1, 4, 21, valid.count / 2, valid.count - 1] {
            assertZIPError(invalidArchive, try ZIPArchiveReader(data: Data(valid.prefix(cut))))
        }

        var badCount = ZIPSample(content: Data("hello".utf8))
        badCount.name = "count"
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: zipArchive([badCount], entryCount: 0xFFFF)))

        var badOffset = ZIPSample(content: Data("hello".utf8))
        badOffset.name = "offset"
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: zipArchive([badOffset], centralOffset: 0xFFFF_FFFF)))

        var badCentralSignature = ZIPSample(content: Data("hello".utf8))
        badCentralSignature.centralSignature = 0
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: zipArchive([badCentralSignature])))

        var pastEnd = ZIPSample(content: Data("hello".utf8))
        pastEnd.name = "past end"
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: zipArchive([pastEnd], centralOffset: 10_000)))

        var longName = ZIPSample(content: Data("hello".utf8))
        longName.centralNameLength = 1_000
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: zipArchive([longName])))

        var shortCentral = le(0x0201_4b50, 4)
        shortCentral.append(zipArchive([], entryCount: 1, centralOffset: 0))
        assertZIPError(invalidArchive, try ZIPArchiveReader(data: shortCentral))
    }

    func testZIPArchiveEntryErrorsForDamagedEntries() throws {
        let content = Data("hello".utf8)
        var stored = ZIPSample(content: content)
        stored.name = "file.txt"
        let reader = try ZIPArchiveReader(data: zipArchive([stored]))
        assertZIPError(.invalidArchive, try reader.data(for: "missing.txt"))

        var encrypted = ZIPSample(content: content)
        encrypted.flags = 1
        assertZIPError(.encrypted, try ZIPArchiveReader(data: zipArchive([encrypted])).data(for: "file.txt"))

        var tooBig = ZIPSample(content: content)
        tooBig.uncompressedSize = 200 * 1024 * 1024 + 1
        assertZIPError(.sizeLimit, try ZIPArchiveReader(data: zipArchive([tooBig])).data(for: "file.txt"))

        var badLocalSignature = ZIPSample(content: content)
        badLocalSignature.localSignature = 0
        assertZIPError(.invalidArchive, try ZIPArchiveReader(data: zipArchive([badLocalSignature])).data(for: "file.txt"))

        var badLocalOffset = ZIPSample(content: content)
        badLocalOffset.localOffset = 100_000
        assertZIPError(.invalidArchive, try ZIPArchiveReader(data: zipArchive([badLocalOffset])).data(for: "file.txt"))

        var cutEntry = ZIPSample(content: content)
        cutEntry.compressedSize = 100_000
        assertZIPError(.invalidArchive, try ZIPArchiveReader(data: zipArchive([cutEntry])).data(for: "file.txt"))

        var mismatchedStoredSize = ZIPSample(content: Data("abcd".utf8))
        mismatchedStoredSize.stored = Data("abc".utf8)
        assertZIPError(.invalidArchive, try ZIPArchiveReader(data: zipArchive([mismatchedStoredSize])).data(for: "file.txt"))

        var unsupported = ZIPSample(content: content)
        unsupported.method = 12
        assertZIPError(.unsupportedCompression, try ZIPArchiveReader(data: zipArchive([unsupported])).data(for: "file.txt"))

        var brokenDeflate = ZIPSample(content: content)
        brokenDeflate.method = 8
        brokenDeflate.stored = Data([0xFF, 0xFF, 0xFF, 0xFF] as [UInt8])
        assertZIPError(.invalidArchive, try ZIPArchiveReader(data: zipArchive([brokenDeflate])).data(for: "file.txt"))

        var cutDeflate = ZIPSample(content: content)
        cutDeflate.method = 8
        cutDeflate.stored = Data()
        assertZIPError(.invalidArchive, try ZIPArchiveReader(data: zipArchive([cutDeflate])).data(for: "file.txt"))
    }

    // MARK: Statistics

    func testSetDifficultChangesTheOverrideOnAndOffAndFailsForUnknownWord() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "hard", translation: "трудный", stack: stack)
        try harness.save()
        let snapshot = card.snapshot
        let recent = [
            CardHistoryItem(grade: .again, timestamp: harness.clock.now.addingTimeInterval(-2)),
            CardHistoryItem(grade: .again, timestamp: harness.clock.now.addingTimeInterval(-1))
        ]
        XCTAssertTrue(LibraryProjection.displayModel(card: card, stack: stack, rules: .default, recentGrades: recent).isDifficult)

        harness.clock.advance(by: 10)
        let onNow = harness.clock.now
        _ = try harness.library.setDifficult(cardID: card.id, isDifficult: true).get()
        XCTAssertEqual(card.difficultOverride, true)
        XCTAssertEqual(card.updatedAt, onNow)
        XCTAssertEqual(card.snapshot, snapshot)
        XCTAssertTrue(LibraryProjection.displayModel(card: card, stack: stack, rules: .default, recentGrades: []).isDifficult)

        harness.clock.advance(by: 10)
        let offNow = harness.clock.now
        _ = try harness.library.setDifficult(cardID: card.id, isDifficult: false).get()
        XCTAssertEqual(card.difficultOverride, false)
        XCTAssertEqual(card.updatedAt, offNow)
        XCTAssertEqual(card.snapshot, snapshot)
        XCTAssertFalse(LibraryProjection.displayModel(card: card, stack: stack, rules: .default, recentGrades: recent).isDifficult)

        switch harness.library.setDifficult(cardID: UUID(), isDifficult: true) {
        case .failure(.missingStack):
            break
        default:
            XCTFail("Expected missing stack failure")
        }
        XCTAssertEqual(card.difficultOverride, false)
        XCTAssertEqual(card.updatedAt, offNow)
    }

    func testSetFullyLearnedTwiceMarksTheWordAndKeepsItsProgressToRestore() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(
            word: "half",
            translation: "половина",
            stack: stack,
            lifecycle: .learning,
            repeatCount: 3,
            nextDueAt: harness.clock.now.addingTimeInterval(500)
        )
        card.learningState?.stepIndex = 2
        card.learningState?.mistakeReturn = true
        card.learningState?.totalGrades = 4
        try harness.save()
        let before = card.snapshot
        harness.clock.advance(by: 30)
        let firstNow = harness.clock.now

        _ = try harness.library.setFullyLearned(cardID: card.id, mastered: true).get()
        XCTAssertEqual(card.snapshot.repeatCount, 9)
        XCTAssertEqual(card.snapshot.lifecycle, .learned)
        XCTAssertEqual(card.snapshot.stepIndex, 8)
        XCTAssertEqual(card.snapshot.reviewStageIndex, 5)
        XCTAssertNil(card.snapshot.nextDueAt)
        XCTAssertEqual(card.snapshot.learnedAnchor, firstNow)
        XCTAssertEqual(card.snapshot.appliedMilestones, Set(0...4))
        XCTAssertFalse(card.snapshot.mistakeReturn)
        XCTAssertTrue(card.snapshot.isFullyMastered)
        XCTAssertEqual(card.learningState?.totalGrades, 4)
        XCTAssertEqual(card.updatedAt, firstNow)
        let mastered = card.snapshot
        XCTAssertTrue(harness.library.canRestoreProgress(cardID: card.id))

        harness.clock.advance(by: 60)
        _ = try harness.library.setFullyLearned(cardID: card.id, mastered: true).get()
        XCTAssertEqual(card.snapshot, mastered)
        XCTAssertEqual(card.updatedAt, firstNow)
        XCTAssertTrue(harness.library.canRestoreProgress(cardID: card.id))

        _ = try harness.library.setFullyLearned(cardID: card.id, mastered: false).get()
        XCTAssertEqual(card.snapshot, before)
        XCTAssertFalse(harness.library.canRestoreProgress(cardID: card.id))
    }

    func testSetFullyLearnedTwiceStartsOverWhenProgressChangedAfterTheMark() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(
            word: "half",
            translation: "половина",
            stack: stack,
            lifecycle: .learning,
            repeatCount: 2,
            nextDueAt: harness.clock.now.addingTimeInterval(300)
        )
        try harness.save()
        _ = try harness.library.setFullyLearned(cardID: card.id, mastered: true).get()
        harness.clock.advance(by: 120)
        card.learningState?.repeatCount = 4
        XCTAssertFalse(harness.library.canRestoreProgress(cardID: card.id))
        let now = harness.clock.now

        _ = try harness.library.setFullyLearned(cardID: card.id, mastered: false).get()
        let expected = LearningSnapshot(
            repeatCount: 0,
            lifecycle: .learning,
            stepIndex: 0,
            nextDueAt: now.addingTimeInterval(60),
            lastGradedAt: nil,
            learnedAnchor: nil,
            appliedMilestones: [],
            mistakeReturn: false
        )
        XCTAssertEqual(card.snapshot, expected)
        XCTAssertEqual(card.updatedAt, now)
        XCTAssertFalse(harness.library.canRestoreProgress(cardID: card.id))

        harness.clock.advance(by: 60)
        _ = try harness.library.setFullyLearned(cardID: card.id, mastered: false).get()
        XCTAssertEqual(card.snapshot, expected)
        XCTAssertEqual(card.updatedAt, now)
    }

    func testSetFullyLearnedFailsForUnknownWord() throws {
        let stack = harness.makeStack()
        try harness.save()
        switch harness.library.setFullyLearned(cardID: UUID(), mastered: true) {
        case .failure(.missingStack):
            break
        default:
            XCTFail("Expected missing stack failure")
        }
        XCTAssertEqual(try harness.context.fetchCount(FetchDescriptor<VocabularyCard>()), 0)
        XCTAssertEqual(stack.cards.count, 0)
    }

    // MARK: ZIP helpers

    private struct ZIPSample {
        var name = "file.txt"
        var content: Data
        var method: UInt16 = 0
        var flags: UInt16 = 0
        var stored: Data?
        var compressedSize: Int?
        var uncompressedSize: Int?
        var localSignature: UInt32 = 0x0403_4b50
        var centralSignature: UInt32 = 0x0201_4b50
        var localOffset: Int?
        var centralNameLength: Int?

        init(content: Data) {
            self.content = content
        }
    }

    private func le(_ value: UInt32, _ width: Int) -> Data {
        var data = Data()
        for index in 0..<width {
            data.append(UInt8((value >> UInt32(8 * index)) & 0xff))
        }
        return data
    }

    private func zipArchive(
        _ samples: [ZIPSample] = [],
        entryCount: UInt16? = nil,
        centralOffset: UInt32? = nil
    ) -> Data {
        var localPart = Data()
        var records: [Data] = []
        for sample in samples {
            let nameData = Data(sample.name.utf8)
            let stored = sample.stored ?? sample.content
            let compressed = sample.compressedSize ?? stored.count
            let uncompressed = sample.uncompressedSize ?? sample.content.count
            let offset = sample.localOffset ?? localPart.count

            var local = Data()
            local.append(le(sample.localSignature, 4))
            local.append(le(20, 2))
            local.append(le(UInt32(sample.flags), 2))
            local.append(le(UInt32(sample.method), 2))
            local.append(le(0, 2))
            local.append(le(0, 2))
            local.append(le(0, 4))
            local.append(le(UInt32(compressed), 4))
            local.append(le(UInt32(uncompressed), 4))
            local.append(le(UInt32(nameData.count), 2))
            local.append(le(0, 2))
            local.append(nameData)
            local.append(stored)
            localPart.append(local)

            var record = Data()
            record.append(le(sample.centralSignature, 4))
            record.append(le(20, 2))
            record.append(le(20, 2))
            record.append(le(UInt32(sample.flags), 2))
            record.append(le(UInt32(sample.method), 2))
            record.append(le(0, 2))
            record.append(le(0, 2))
            record.append(le(0, 4))
            record.append(le(UInt32(compressed), 4))
            record.append(le(UInt32(uncompressed), 4))
            record.append(le(UInt32(sample.centralNameLength ?? nameData.count), 2))
            record.append(le(0, 2))
            record.append(le(0, 2))
            record.append(le(0, 2))
            record.append(le(0, 2))
            record.append(le(0, 4))
            record.append(le(UInt32(offset), 4))
            record.append(nameData)
            records.append(record)
        }
        let centralPart = records.reduce(into: Data()) { $0.append($1) }
        var archive = localPart
        archive.append(centralPart)
        let count = entryCount ?? UInt16(samples.count)
        let offset = centralOffset ?? UInt32(localPart.count)
        archive.append(le(0x0605_4b50, 4))
        archive.append(le(0, 2))
        archive.append(le(0, 2))
        archive.append(le(UInt32(count), 2))
        archive.append(le(UInt32(count), 2))
        archive.append(le(UInt32(centralPart.count), 4))
        archive.append(le(offset, 4))
        archive.append(le(0, 2))
        return archive
    }

    private func assertZIPError(
        _ expected: ZIPArchiveError,
        _ expression: @autoclosure () throws -> Any,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(try expression(), file: file, line: line) { error in
            guard let actual = error as? ZIPArchiveError else {
                return XCTFail("Expected ZIPArchiveError, got \(error)", file: file, line: line)
            }
            let matches: Bool
            switch (expected, actual) {
            case (.invalidArchive, .invalidArchive),
                 (.unsupportedCompression, .unsupportedCompression),
                 (.encrypted, .encrypted),
                 (.sizeLimit, .sizeLimit):
                matches = true
            default:
                matches = false
            }
            XCTAssertTrue(matches, "Expected \(expected), got \(actual)", file: file, line: line)
        }
    }
}
