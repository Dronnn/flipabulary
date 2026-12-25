import XCTest
@testable import flipabulary

final class HomeWidgetTests: XCTestCase {
    private var calendar: Calendar { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt; return calendar }
    /// Noon.
    private var now: Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 12))! }
    private func hours(_ count: Double) -> Date { now.addingTimeInterval(count * 3_600) }

    private func card(_ word: String, due: Date? = nil, reviewed: Date? = nil, lifecycle: String = "learning") -> WidgetCardSnapshot {
        WidgetCardSnapshot(
            id: UUID(), word: word, translation: word.uppercased(), lifecycle: lifecycle, repeatCount: 1, threshold: 13,
            dueAt: due, createdAt: hours(-100), reviewedAt: reviewed
        )
    }

    private func stack(_ cards: [WidgetCardSnapshot], newPerDay: Int = 10, left: Int = 10) -> WidgetStackSnapshot {
        WidgetStackSnapshot(
            id: UUID(), name: "Stack", savedCount: cards.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0,
            cards: cards, newCardsPerDay: newPerDay, remainingNewCards: left
        )
    }

    private func snapshot(_ stacks: [WidgetStackSnapshot]) -> WidgetSnapshot {
        WidgetSnapshot(
            schemaVersion: 3, generatedAt: hours(-1), stacks: stacks, defaultStackID: nil, defaultSort: .dueFirst, defaultShowTranslations: true
        )
    }

    private func countdown(_ snapshot: WidgetSnapshot, _ length: CountdownLength, source: LockScreenSource = .all, at date: Date? = nil) -> WidgetCountdown {
        WidgetCountdown(snapshot, source: source, length: length, at: date ?? now, calendar: calendar)
    }

    // MARK: Countdown

    func testCountdownByScheduleRunsToTheNextWord() {
        let data = snapshot([stack([card("a", due: hours(5), reviewed: hours(-2)), card("b", due: hours(3), reviewed: hours(-4))])])
        XCTAssertEqual(countdown(data, .schedule), .running(from: hours(-2), to: hours(3)))
        XCTAssertEqual(countdown(data, .schedule, at: hours(3)), .due(1))
        XCTAssertEqual(countdown(data, .schedule, at: hours(6)), .due(2))
    }

    func testCountdownOfChosenLengthStartsWithTheLastAnswer() {
        // A word waits already: the learner chose when to be called, so the time runs on.
        let data = snapshot([stack([card("a", due: hours(-1), reviewed: hours(-1)), card("b", due: hours(9), reviewed: hours(-7))])])
        XCTAssertEqual(countdown(data, .two), .running(from: hours(-1), to: hours(1)))
        XCTAssertEqual(countdown(data, .two, at: hours(1)), .due(1))
        XCTAssertEqual(countdown(data, .one), .due(1), "the hour is over at this moment")
    }

    func testCountdownIsOverWithoutWaitingWords() {
        let data = snapshot([stack([card("a", due: hours(30), reviewed: hours(-3))])])
        XCTAssertEqual(countdown(data, .two), .due(0))
    }

    func testCountdownWaitsForMidnightWhenTheLimitHoldsNewWords() {
        let held = snapshot([stack([card("a", lifecycle: "new")], left: 0)])
        XCTAssertEqual(countdown(held, .schedule), .running(from: hours(-1), to: hours(12)))
        let none = snapshot([stack([card("a", lifecycle: "new")], newPerDay: 0, left: 0)])
        XCTAssertEqual(countdown(none, .schedule), .nothing)
    }

    func testCountdownWithoutWords() {
        XCTAssertEqual(countdown(snapshot([]), .two), .noWords)
        XCTAssertEqual(countdown(snapshot([]), .two, source: .stack(UUID())), .sourceDeleted)
        XCTAssertEqual(countdown(snapshot([stack([card("a", lifecycle: "learned")])]), .two), .nothing)
    }

    func testCountdownFollowsItsOwnStack() {
        let first = stack([card("a", due: hours(1), reviewed: hours(-1))]), second = stack([card("b", due: hours(4), reviewed: hours(-2))])
        let data = snapshot([first, second])
        XCTAssertEqual(countdown(data, .schedule, source: .stack(first.id)), .running(from: hours(-1), to: hours(1)))
        XCTAssertEqual(countdown(data, .schedule, source: .stack(second.id)), .running(from: hours(-2), to: hours(4)))
    }

    func testCountdownTimelineEndsExactlyAndStaysSmall() {
        for (due, length) in [(3.0, CountdownLength.schedule), (24.5, .schedule), (40.2, .schedule), (3, .day), (3, .one)] {
            let data = snapshot([stack([card("a", due: hours(due), reviewed: hours(-0.5))])])
            let dates = WidgetCountdown.dates(data, source: .all, length: length, now: now)
            guard case .running(_, let end) = countdown(data, length) else { return XCTFail("not running") }
            XCTAssertTrue(dates.contains(end))
            XCTAssertEqual(dates, dates.sorted())
            XCTAssertEqual(Set(dates).count, dates.count)
            XCTAssertLessThan(dates.count, 120)
        }
    }

    func testDaysAndHoursChangeWithEveryHour() {
        let data = snapshot([stack([card("a", due: hours(400.5), reviewed: hours(-1))])])
        let dates = WidgetCountdown.dates(data, source: .all, length: .schedule, now: now)
        XCTAssertEqual(dates.count, 49)
        XCTAssertEqual(dates[1], hours(0.5))
        for (one, next) in zip(dates.dropFirst(), dates.dropFirst(2)) { XCTAssertEqual(next.timeIntervalSince(one), 3_600) }
    }

    func testCountdownOfAWordSetOpensItsOwnWords() {
        let id = UUID()
        let entry = CountdownEntry(date: now, content: .due(2), source: .wordSet(id), languageCode: nil)
        XCTAssertEqual(entry.url, AppLinks.words(stackID: nil, wordSetID: id))
    }

    // MARK: Card

    func testCardGoesThroughAllWordsAndTurns() throws {
        let words = ["a", "b", "c", "d"].map { card($0) }
        let data = snapshot([stack(words)])
        var deck = try XCTUnwrap(data.cardDeck(.all)), position = WidgetCardPosition(), seen: [UUID] = []
        for _ in 0..<4 {
            seen.append(try XCTUnwrap(position.card(in: &deck)?.id))
            position.turn(in: &deck)
            XCTAssertTrue(position.showsBack)
            position.goOn(in: &deck)
            XCTAssertFalse(position.showsBack, "the next word shows its front")
        }
        XCTAssertEqual(Set(seen), Set(words.map(\.id)))
        XCTAssertEqual(position.place.round, 1)
        XCTAssertNotNil(position.card(in: &deck))
    }

    func testCardsWithDifferentWordsAreIndependent() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "HomeWidgetTests"))
        defer { defaults.removePersistentDomain(forName: "HomeWidgetTests") }
        let first = LockScreenSource.stack(UUID()), second = LockScreenSource.wordSet(UUID())
        var position = WidgetCardPosition.load(first, defaults)
        position.turns = 3
        position.save(first, defaults)
        XCTAssertEqual(WidgetCardPosition.load(first, defaults), position)
        XCTAssertEqual(WidgetCardPosition.load(second, defaults), WidgetCardPosition())
    }

    func testCardKeepsItsWordWhenTheLibraryGrows() throws {
        let words = (0..<6).map { card("w\($0)") }
        var data = snapshot([stack(words)]), position = WidgetCardPosition()
        var deck = try XCTUnwrap(data.cardDeck(.all))
        position.goOn(in: &deck)
        let shown = position.card(in: &deck)
        data.stacks[0].cards += (0..<5).map { card("new\($0)") }
        deck = try XCTUnwrap(data.cardDeck(.all))
        XCTAssertEqual(position.card(in: &deck), shown)
    }

    func testNextNeverShowsTheSameWord() throws {
        for count in 2...6 {
            let data = snapshot([stack((0..<count).map { card("w\($0)") })])
            var deck = try XCTUnwrap(data.cardDeck(.all)), position = WidgetCardPosition()
            for _ in 0..<60 {
                let shown = position.settle(in: &deck)?.id
                position.goOn(in: &deck)
                XCTAssertNotEqual(position.settle(in: &deck)?.id, shown, "\(count) words")
            }
        }
    }

    func testAnotherWordInPlaceOfADeletedOneShowsItsFront() throws {
        let words = (0..<4).map { card("w\($0)") }
        var data = snapshot([stack(words)]), position = WidgetCardPosition()
        var deck = try XCTUnwrap(data.cardDeck(.all))
        position.turn(in: &deck)
        XCTAssertTrue(position.showsBack)
        data.stacks[0].cards.removeAll { $0.id == position.last }
        guard case .card(let card, let turns) = CardProvider.entry(data, source: .all, position: position, look: .cards).content else { return XCTFail("no card") }
        XCTAssertNotEqual(card.id, position.last)
        XCTAssertEqual(turns % 2, 0)
    }

    func testCardWithoutWords() {
        XCTAssertEqual(CardProvider.entry(snapshot([]), source: .all, position: .init(), look: .calm).content, .noWords)
        XCTAssertEqual(CardProvider.entry(snapshot([]), source: .stack(UUID()), position: .init(), look: .calm).content, .sourceDeleted)
    }

    // MARK: Sizes

    private func sizes(_ word: String, _ translation: String, height: CGFloat = 51) -> WidgetWordSizes {
        var card = card(word)
        card.translation = translation
        return WidgetWordSizes(card, largest: 23, room: CGSize(width: 124, height: height))
    }

    func testLongWordsAreShownWhole() {
        XCTAssertEqual(sizes("cat", "кот").word, 23)
        for word in ["Straßenbahnhaltestelle", "Geschwindigkeitsbegrenzung", "to put up with"] {
            XCTAssertLessThan(sizes(word, "кот").word, 23)
            XCTAssertGreaterThanOrEqual(sizes(word, "кот").word, 8)
        }
        XCTAssertEqual(sizes("Straßenbahnhaltestelle", "кот").wordLines, 1, "one word is not broken")
        XCTAssertEqual(sizes("to put up with", "кот", height: 90).word, 23, "takes two lines")
    }

    func testALongTranslationOfAShortWordIsShownWhole() {
        let one = sizes("car", "Straßenbahnhaltestelle")
        XCTAssertEqual(one.word, 23)
        XCTAssertLessThan(one.translation, 15)
        XCTAssertEqual(one.translationLines, 1)
        XCTAssertEqual(sizes("car", "Kraftfahrzeughaftpflichtversicherung").translationLines, 2, "too long for one line in any size")
        XCTAssertGreaterThan(sizes("to make a mountain out of a molehill", "делать из мухи слона", height: 130).word, 16, "a phrase uses the height")
    }

    func testOldSnapshotWithoutTheLastAnswerIsRead() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(card("a", reviewed: now))) as? [String: Any])
        XCTAssertNotNil(object.removeValue(forKey: "reviewedAt"))
        XCTAssertNil(try decoder.decode(WidgetCardSnapshot.self, from: JSONSerialization.data(withJSONObject: object)).reviewedAt)
    }
}
