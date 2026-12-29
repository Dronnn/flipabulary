import XCTest
@testable import flipabulary

/// What the phone sends to the watch and what the watch makes of it.
@MainActor
final class WatchTests: XCTestCase {
    private let now = testDate("2026-11-07T10:07:00Z")
    private let calendar = testCalendar()

    private func card(_ word: String, _ lifecycle: String = "learning", due: TimeInterval? = nil) -> WidgetCardSnapshot {
        WidgetCardSnapshot(
            id: UUID(), word: word, translation: "t-\(word)", lifecycle: lifecycle, repeatCount: 0, threshold: 5,
            dueAt: due.map(now.addingTimeInterval), createdAt: now
        )
    }

    private func copy(_ cards: [WidgetCardSnapshot], newLeft: Int? = nil, newPerDay: Int? = nil) -> WatchCopy {
        var snapshot = WidgetSnapshot.empty
        snapshot.generatedAt = now
        snapshot.stacks = [WidgetStackSnapshot(
            id: UUID(), name: "Stack", savedCount: cards.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0,
            cards: cards, newCardsPerDay: newPerDay, remainingNewCards: newLeft
        )]
        return WatchCopy(snapshot: snapshot)
    }

    // MARK: The file

    func testFileCarriesEverythingAndEqualWordsGiveEqualBytes() throws {
        let one = card("one"), two = card("two", due: 60)
        var copy = copy([one, two])
        copy.examples = [one.id: "One of them.", two.id: "Two of them."]
        copy.difficult = [one.id, two.id]
        copy.answers = ["2026-11-07": 12]
        copy.today = [one.id.uuidString: 3, two.id.uuidString: 9]
        let read = try WatchCopy(encoded: copy.encoded())
        XCTAssertEqual(read.snapshot, copy.snapshot)
        XCTAssertEqual(read.examples, copy.examples)
        XCTAssertEqual(read.difficult, copy.difficult)
        XCTAssertEqual(read.answers, copy.answers)
        XCTAssertEqual(read.today, copy.today)
        XCTAssertEqual(try read.encoded(), try copy.encoded())
    }

    func testFileOfANewerAppAndRubbishAreRefused() throws {
        var newer = copy([card("one")])
        newer.version = WatchCopy.currentVersion + 1
        XCTAssertThrowsError(try WatchCopy(encoded: newer.encoded()))
        var newerWords = copy([card("one")])
        newerWords.snapshot.schemaVersion = WidgetSnapshot.currentSchemaVersion + 1
        XCTAssertThrowsError(try WatchCopy(encoded: newerWords.encoded()))
        XCTAssertThrowsError(try WatchCopy(encoded: Data("rubbish".utf8)))
    }

    func testFingerprintIgnoresTheClockButNotTheWords() throws {
        let copy = copy([card("one"), card("two")])
        let fingerprint = try copy.fingerprint()
        var later = copy
        later.snapshot.generatedAt = now.addingTimeInterval(900)
        later.snapshot.stacks[0].dueCount = 2
        XCTAssertEqual(try later.fingerprint(), fingerprint)

        var changes: [WatchCopy] = Array(repeating: copy, count: 4)
        changes[0].snapshot.stacks[0].cards[0].translation = "other"
        changes[1].examples = [copy.snapshot.stacks[0].cards[0].id: "An example."]
        changes[2].difficult = [copy.snapshot.stacks[0].cards[0].id]
        changes[3].answers = ["2026-11-07": 1]
        for (index, change) in changes.enumerated() { XCTAssertNotEqual(try change.fingerprint(), fingerprint, "change \(index)") }
    }

    func testChoicesForTheWidgetsOfThePhoneAreNotSent() throws {
        let copy = copy([card("one")])
        var chosen = copy.snapshot
        (chosen.defaultStackID, chosen.defaultWordSetID) = (chosen.stacks[0].id, UUID())
        (chosen.defaultSort, chosen.defaultShowTranslations) = (.alphabetical, true)
        XCTAssertEqual(try WatchCopy(snapshot: chosen).fingerprint(), try copy.fingerprint())
    }

    func testPhoneAddsExamplesDifficultWordsAndAnswers() async throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack()
        let marked = harness.makeCard(word: "marked", stack: stack), plain = harness.makeCard(word: "plain", stack: stack)
        marked.difficultOverride = true
        marked.sourceExample = "Marked with a flag."
        plain.sourceExample = "  "
        try harness.save()
        harness.maintenance.publishSnapshot()
        let published = await harness.publishedSnapshot()
        let snapshot = try XCTUnwrap(published)
        let copy = try WatchCopy(snapshot, in: harness.context, now: harness.clock.now, calendar: harness.calendar)
        XCTAssertEqual(copy.examples, [marked.id: "Marked with a flag."])
        XCTAssertEqual(copy.difficult, [marked.id])
        XCTAssertEqual(copy.answers, [:])
        XCTAssertNil(copy.language(of: marked.id), "nobody said which language it is")
        stack.wordLanguageCode = "de"
        try harness.save()
        var speech = SpeechSettings()
        speech.words = [plain.id: .silent]
        let spoken = try WatchCopy(encoded: WatchCopy(snapshot, in: harness.context, now: harness.clock.now, calendar: harness.calendar, speech: speech).encoded())
        XCTAssertEqual(spoken.language(of: marked.id), "de")
        XCTAssertNil(spoken.language(of: plain.id))
        XCTAssertNotEqual(try spoken.fingerprint(), try copy.fingerprint())
        speech.engine = .off
        XCTAssertNil(try WatchCopy(snapshot, in: harness.context, now: harness.clock.now, calendar: harness.calendar, speech: speech).language(of: marked.id))
        XCTAssertEqual(Set(copy.snapshot.stacks.flatMap(\.cards).map(\.word)), ["marked", "plain"])
    }

    // MARK: Which words

    func testChoiceOfWords() throws {
        let learned = card("learned", "learned", due: 9_000), due = card("due", due: -5), new = card("new", "new")
        var copy = copy([learned, due, new], newLeft: 1)
        copy.difficult = [learned.id]
        func words(_ words: WatchChoice.Words) -> [String]? { copy.cards(of: .all, words: words, at: now, calendar: calendar)?.map(\.word) }
        XCTAssertEqual(words(.all), ["learned", "due", "new"])
        XCTAssertEqual(words(.difficult), ["learned"])
        XCTAssertEqual(words(.due), ["due", "new"])
        XCTAssertNil(copy.cards(of: .stack(UUID()), words: .all, at: now), "a deleted stack never shows other words")
    }

    func testWaitingWordsFollowTheClockAndTheDailyLimit() {
        let new = (0..<5).map { card("new\($0)", "new") }
        let copy = copy(new + [card("soon", due: 3_600)], newLeft: 1, newPerDay: 3)
        func waiting(_ hours: Double) -> [String]? {
            copy.cards(of: .all, words: .due, at: now.addingTimeInterval(hours * 3_600), calendar: calendar)?.map(\.word)
        }
        XCTAssertEqual(waiting(0), ["new0"])
        XCTAssertEqual(waiting(2), ["new0", "soon"])
        XCTAssertEqual(waiting(24), ["new0", "new1", "new2", "soon"], "a new day lets in new words")
    }

    func testAnswersOfTodayBelongToTheChosenWords() {
        let one = card("one"), two = card("two")
        var copy = copy([one, two])
        copy.snapshot.generatedAt = now
        copy.today = [one.id.uuidString: 3, two.id.uuidString: 1]
        XCTAssertEqual(copy.answers(to: [one], on: now, calendar: calendar), 3)
        XCTAssertEqual(copy.answers(to: [one, two], on: now, calendar: calendar), 4)
        XCTAssertEqual(copy.answers(to: [one, two], on: now.addingTimeInterval(86_400), calendar: calendar), 0)
    }

    func testLinkSaysWhichSideToOpen() {
        let id = UUID(), link = AppLinks.card(id: id)
        XCTAssertFalse(link.isWithAnswer)
        XCTAssertTrue(link.withAnswer.isWithAnswer)
        XCTAssertEqual(AppDestination.parse(link.withAnswer), .card(id: id))
    }

    func testWeekEndsTodayAndCountsMissingDaysAsNothing() {
        var copy = copy([])
        copy.answers = ["2026-11-07": 4, "2026-11-01": 2, "2026-10-31": 9]
        let week = copy.week(until: now, calendar: calendar)
        XCTAssertEqual(week.map(\.answers), [2, 0, 0, 0, 0, 0, 4])
        XCTAssertEqual(week.last?.day, now)
    }

    func testChoiceFromAnotherVersionKeepsWhatItCanRead() throws {
        let read = try JSONDecoder().decode(WatchChoice.self, from: Data(#"{"words":"unheardOf","translationFirst":true}"#.utf8))
        XCTAssertEqual(read, WatchChoice(translationFirst: true))
    }

    // MARK: The deck

    func testDeckCountsOnThroughTheRounds() {
        let cards = (0..<5).map { card("w\($0)") }
        for order in [LockScreenOrder.inOrder, .shuffled] {
            var deck = WatchDeck(cards, order: order)
            for round in 0..<3 {
                let shown = (0..<5).map { deck.card(at: round * 5 + $0)?.word }
                XCTAssertEqual(Set(shown.compactMap(\.self)).count, 5, "every word once in a round")
                XCTAssertEqual(shown, deck.round(at: round * 5 + 2).map(\.word))
                for card in cards {
                    let step = deck.step(of: card.id, inRound: round)
                    XCTAssertEqual(step.flatMap { deck.card(at: $0)?.id }, card.id)
                }
            }
            XCTAssertNil(deck.card(at: -1))
            XCTAssertNil(deck.step(of: UUID(), inRound: 0))
        }
        // Where two rounds meet, the same word never comes twice running.
        for size in 2...6 {
            var deck = WatchDeck(Array(cards.prefix(size)) + (size > 5 ? [card("w5")] : []), order: .shuffled)
            for step in 1...200 { XCTAssertNotEqual(deck.card(at: step - 1)?.id, deck.card(at: step)?.id, "size \(size), step \(step)") }
        }
        var empty = WatchDeck([], order: .shuffled)
        XCTAssertNil(empty.card(at: 0))
        XCTAssertEqual(empty.round(at: 3), [])
    }

    // MARK: The word of the hour

    func testNextWordShowsItsFront() {
        var word = WatchWord()
        let step = word.step(at: now, calendar: calendar)
        let one = UUID(), two = UUID()
        word.turn(one, at: now, calendar: calendar)
        XCTAssertEqual(word.turns(of: one, atStep: step), 1)
        XCTAssertEqual(word.turns(of: two, atStep: step) % 2, 0, "another word in the same place, after the words have changed")
        XCTAssertEqual(word.turns(of: one, atStep: step + 1) % 2, 0, "the only word begins anew half an hour later")
        word.goOn()
        XCTAssertEqual(word.step(at: now, calendar: calendar), step + 1)
        XCTAssertEqual(word.turns(of: two, atStep: step + 1), 2, "it turns on, never back")
        word.turn(two, at: now, calendar: calendar)
        XCTAssertEqual(word.turns(of: two, atStep: step + 1), 3)
        word.turn(two, at: now, calendar: calendar)
        XCTAssertEqual(word.turns(of: two, atStep: step + 1), 4)
        XCTAssertNil(word.turned)
    }

    func testWordChangesEveryHalfHour() {
        let word = WatchWord()
        let step = word.step(at: now, calendar: calendar)
        XCTAssertEqual(word.step(at: testDate("2026-11-07T10:29:59Z"), calendar: calendar), step)
        XCTAssertEqual(word.step(at: testDate("2026-11-07T10:30:00Z"), calendar: calendar), step + 1)
    }

    /// The watch may still have 1.9, or the phone: both read what the other one writes.
    func testWordsGoBetweenThisVersionAndTheOneBefore() throws {
        struct Before: Codable {
            var version: Int, snapshot: WidgetSnapshot, examples: [String: String], difficult: [UUID], answers: [String: Int], today: [String: Int]
        }
        let one = card("one")
        var copy = copy([one])
        (copy.examples, copy.difficult, copy.answers) = ([one.id: "One of them."], [one.id], ["2026-11-07": 12])
        (copy.languages, copy.silent) = ([copy.snapshot.stacks[0].id: "en"], [one.id])
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        decoder.dateDecodingStrategy = .iso8601
        encoder.dateEncodingStrategy = .iso8601
        let before = try decoder.decode(Before.self, from: copy.json())
        XCTAssertEqual(before.version, 1)
        XCTAssertEqual(before.examples, [one.id.uuidString: "One of them."])

        let back = try WatchCopy(encoded: (encoder.encode(before) as NSData).compressed(using: .lzfse) as Data)
        XCTAssertEqual(back.snapshot, copy.snapshot)
        XCTAssertEqual(back.difficult, copy.difficult)
        XCTAssertTrue(back.languages.isEmpty)
        XCTAssertNil(back.language(of: one.id), "no speaker without a language")
    }
}
