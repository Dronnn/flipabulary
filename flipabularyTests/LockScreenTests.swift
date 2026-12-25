import XCTest
@testable import flipabulary

final class LockScreenTests: XCTestCase {
    private let now = testDate("2026-11-07T10:07:00Z")
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 4 * 3_600)!
        return calendar
    }()

    private func card(_ word: String, _ lifecycle: String = "learning", due: TimeInterval? = nil) -> WidgetCardSnapshot {
        WidgetCardSnapshot(
            id: UUID(), word: word, translation: "t-\(word)", lifecycle: lifecycle, repeatCount: 0, threshold: 5,
            dueAt: due.map(now.addingTimeInterval), createdAt: now
        )
    }

    private func snapshot(_ cards: [WidgetCardSnapshot], set: [WidgetCardSnapshot] = [], setID: UUID = UUID()) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot.empty
        snapshot.stacks = [WidgetStackSnapshot(
            id: UUID(), name: "Stack", savedCount: cards.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0, cards: cards
        )]
        snapshot.wordSets = [WidgetWordSetSnapshot(
            id: setID, name: "Set", cards: set, savedCount: set.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0
        )]
        return snapshot
    }

    private func words(_ contents: [LockWordContent]) -> [[String]] {
        contents.map { if case .words(let cards) = $0 { cards.map(\.word) } else { [] } }
    }

    // MARK: Which words

    func testChoiceOfWordsFallsBackInsteadOfShowingNothing() throws {
        let learned = card("learned", "learned", due: 9_000), new = card("new", "new"), due = card("due", due: -5)
        func pool(_ words: LockScreenWords, _ cards: [WidgetCardSnapshot]) throws -> [String] {
            var deck = try XCTUnwrap(LockScreenDeck(snapshot: snapshot(cards), source: .all, words: words, at: now))
            return deck.cards(at: .init(), count: 99).map(\.word)
        }
        XCTAssertEqual(try pool(.all, [learned, new, due]), ["learned", "new", "due"])
        XCTAssertEqual(try pool(.unlearned, [learned, new, due]), ["new", "due"])
        XCTAssertEqual(try pool(.unlearned, [learned]), ["learned"])
        XCTAssertEqual(try pool(.due, [learned, new, due]), ["due"])
        XCTAssertEqual(try pool(.due, [learned, new]), ["learned"], "nothing is due: what comes next")
        XCTAssertEqual(try pool(.due, [new]), ["new"])
    }

    func testDeletedSourceNeverShowsOtherWords() {
        let snapshot = snapshot([card("private")])
        for source in [LockScreenSource.stack(UUID()), .wordSet(UUID())] {
            let settings = LockWordSettings(source: source)
            XCTAssertEqual(LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: [now]), [.sourceDeleted])
            XCTAssertNil(snapshot.dueCount(of: source))
        }
        XCTAssertEqual(LockWordRotation.contents(snapshot: .empty, settings: .init(), dates: [now]), [.noWords])
    }

    // MARK: Changing with the clock

    func testEveryIntervalChangesOnTheClock() {
        for interval in LockScreenInterval.allCases {
            let dates = LockWordRotation.dates(from: now, interval: interval, calendar: calendar)
            XCTAssertEqual(dates.first, now)
            XCTAssertEqual(dates, dates.sorted())
            guard interval != .never else { XCTAssertEqual(dates.count, 1); continue }
            for (index, date) in dates.enumerated().dropFirst() {
                let turn = LockWordRotation.turn(at: date, interval: interval, calendar: calendar)
                XCTAssertEqual(turn, LockWordRotation.turn(at: now, interval: interval, calendar: calendar) + index)
                XCTAssertEqual(LockWordRotation.turn(at: date.addingTimeInterval(-1), interval: interval, calendar: calendar), turn - 1)
            }
        }
        let quarter = LockWordRotation.dates(from: now, interval: .quarter, calendar: calendar)
        XCTAssertEqual(quarter.count, 97)
        XCTAssertEqual(quarter[1], testDate("2026-11-07T10:15:00Z"))
        XCTAssertEqual(LockWordRotation.dates(from: now, interval: .day, calendar: calendar)[1], testDate("2026-11-07T20:00:00Z"))
        XCTAssertEqual(LockWordRotation.dates(from: now, interval: .threeHours, calendar: calendar)[1], testDate("2026-11-07T11:00:00Z"))
    }

    func testLoadingAgainKeepsTheWordAndARoundShowsEveryWordOnce() {
        let snapshot = snapshot((0..<7).map { card("w\($0)") })
        let settings = LockWordSettings(interval: .quarter)
        let dates = LockWordRotation.dates(from: now, interval: .quarter, calendar: calendar)
        let shown = words(LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: dates, calendar: calendar)).flatMap(\.self)
        let later = words(LockWordRotation.contents(
            snapshot: snapshot, settings: settings, dates: [now.addingTimeInterval(60), dates[3].addingTimeInterval(5)], calendar: calendar
        )).flatMap(\.self)
        XCTAssertEqual(later, [shown[0], shown[3]])
        let pages = LockWordRotation.turn(at: now, interval: .quarter, calendar: calendar) % 7
        let round = shown.dropFirst(7 - pages).prefix(7)
        XCTAssertEqual(Set(round).count, 7)
        XCTAssertNotEqual(Array(round), Array(shown.dropFirst(14 - pages).prefix(7)), "the next round is shuffled anew")
    }

    func testTwoWordsInTheOrderOfTheSet() {
        let cards = ["a", "b", "c"].map { card($0) }, setID = UUID()
        let snapshot = snapshot(cards, set: [cards[2], cards[0], cards[1]], setID: setID)
        let settings = LockWordSettings(source: .wordSet(setID), order: .inOrder, interval: .hour, count: 2)
        let dates = LockWordRotation.dates(from: now, interval: .hour, calendar: calendar)
        let shown = words(LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: dates, calendar: calendar))
        XCTAssertEqual(Set(shown), [["c", "a"], ["b"]])
        XCTAssertNotEqual(shown[0], shown[1])
    }

    func testPinnedWordStays() {
        let cards = ["a", "b", "c"].map { card($0) }
        var settings = LockWordSettings(interval: .never)
        settings.cardID = cards[1].id
        XCTAssertEqual(words(LockWordRotation.contents(snapshot: snapshot(cards), settings: settings, dates: [now])), [["b"]])
        settings.cardID = UUID()
        XCTAssertEqual(words(LockWordRotation.contents(snapshot: snapshot(cards), settings: settings, dates: [now])).first?.count, 1)
    }

    // MARK: Button "Next"

    func testNextGoesThroughAllWordsAlsoWhenTheLibraryChanges() throws {
        let cards = (0..<5).map { card("w\($0)") }
        var deck = try XCTUnwrap(LockScreenDeck(snapshot: snapshot(cards), source: .all, order: .shuffled, at: now))
        var place = LockScreenDeck.Place(), seen: [UUID] = []
        for _ in 0..<5 {
            let shown = deck.cards(at: place, count: 1)
            seen += shown.map(\.id)
            place = deck.place(after: shown.last?.id, at: place, count: 1)
        }
        XCTAssertEqual(Set(seen).count, 5)
        XCTAssertEqual(place.round, 1)
        XCTAssertNotEqual(deck.cards(at: place, count: 1).first?.id, seen.last, "no word twice in a row")

        // The first word was learned meanwhile: nothing is skipped.
        var smaller = try XCTUnwrap(LockScreenDeck(
            snapshot: snapshot(cards.filter { $0.id != seen[0] }), source: .all, order: .shuffled, at: now
        ))
        let next = smaller.place(after: seen[1], at: .init(round: 0, start: 1), count: 1)
        XCTAssertEqual(smaller.cards(at: next, count: 1).first?.id, seen[2])
    }

    // MARK: Colors

    func testEveryColorCanBeReadInBothAppearances() {
        func light(_ hex: String) -> Double {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            UIColor(hex: hex).getRed(&red, green: &green, blue: &blue, alpha: nil)
            let linear = [red, green, blue].map { $0 <= 0.03928 ? Double($0) / 12.92 : pow((Double($0) + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        func contrast(_ a: String, _ b: String) -> Double {
            let pair = [light(a), light(b)].sorted()
            return (pair[1] + 0.05) / (pair[0] + 0.05)
        }
        for color in LiveWordsColor.allCases {
            for (name, tones) in [("light", LiveWordsPalette.light(color)), ("dark", LiveWordsPalette.dark(color))] {
                XCTAssertEqual(tones.count, 6)
                XCTAssertGreaterThanOrEqual(contrast(tones[1], tones[0]), 7, "word, \(color) \(name)")
                XCTAssertGreaterThanOrEqual(contrast(tones[2], tones[0]), 4.3, "small text, \(color) \(name)")
                XCTAssertGreaterThanOrEqual(contrast(tones[5], tones[3]), 4.5, "Next, \(color) \(name)")
                XCTAssertGreaterThanOrEqual(contrast(tones[3], tones[4]), 3.5, "Show translation, \(color) \(name)")
            }
            XCTAssertGreaterThan(light(LiveWordsPalette.light(color)[0]), light(LiveWordsPalette.dark(color)[0]))
        }
    }

    // MARK: Schedule

    func testScheduleNamesTheNextDaysOnly() {
        var schedule = LiveWordsSchedule(isOn: true, weekdays: [2, 6], hour: 9, minute: 30)
        // Saturday, 14:07 local time.
        XCTAssertEqual(schedule.starts(after: now, count: 3, calendar: calendar), [
            testDate("2026-11-09T05:30:00Z"), testDate("2026-11-13T05:30:00Z"), testDate("2026-11-16T05:30:00Z")
        ])
        schedule.weekdays = [7]
        XCTAssertEqual(schedule.starts(after: now, count: 1, calendar: calendar), [testDate("2026-11-14T05:30:00Z")])
        schedule.isOn = false
        XCTAssertEqual(schedule.starts(after: now, count: 3, calendar: calendar), [])
    }

    // MARK: Saved settings

    func testOneUnknownValueResetsOnlyItself() throws {
        let id = UUID()
        let json = """
        {"lockScreen": {"underClock": {"source": "stack:\(id.uuidString)", "interval": "yearly", "count": 9},
        "aboveClock": 5, "live": {"hours": 40, "count": 3, "color": "mint", "translation": "?"}}}
        """
        let settings = try JSONDecoder().decode(AppPreferences.self, from: Data(json.utf8)).lockScreen
        XCTAssertEqual(settings.underClock, LockWordSettings(source: .stack(id), count: 2))
        XCTAssertEqual(settings.aboveClock, LockWordSettings())
        XCTAssertEqual(settings.live, LiveWordsSettings(count: 3, color: .mint, hours: 8))
        XCTAssertEqual(try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8)).lockScreen, LockScreenSettings())
    }

    func testSettingsAndSnapshotSurviveSaving() throws {
        var preferences = AppPreferences()
        preferences.lockScreen.underClock = LockWordSettings(source: .wordSet(UUID()), words: .due, order: .inOrder, interval: .never, cardID: UUID())
        preferences.lockScreen.live.schedule = LiveWordsSchedule(isOn: true, weekdays: [1], hour: 7, minute: 15)
        XCTAssertEqual(try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(preferences)), preferences)

        var snapshot = snapshot([card("a")])
        snapshot.lockScreen = preferences.lockScreen
        let store = WidgetSnapshotStore(fileURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json"))
        try store.save(snapshot)
        XCTAssertEqual(store.load()?.lockScreen, preferences.lockScreen)

        // As version 1.7 wrote it.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.fileURL!)) as? [String: Any])
        old["schemaVersion"] = 2
        old["lockScreen"] = nil
        try JSONSerialization.data(withJSONObject: old).write(to: store.fileURL!)
        XCTAssertEqual(store.load()?.stacks.first?.cards.first?.word, "a")
        XCTAssertEqual(store.load()?.lockScreen, LockScreenSettings())
    }

    func testMergedStackKeepsItsPlaceOnTheLockScreen() {
        let old = UUID(), new = UUID(), other = UUID()
        var settings = LockScreenSettings()
        settings.underClock.source = .stack(old)
        settings.aboveClock.source = .wordSet(old)
        settings.dueSource = .stack(other)
        settings.live.source = .stack(old)
        settings.replaceStacks([old], with: new)
        XCTAssertEqual(settings.underClock.source, .stack(new))
        XCTAssertEqual(settings.aboveClock.source, .wordSet(old))
        XCTAssertEqual(settings.dueSource, .stack(other))
        XCTAssertEqual(settings.live.source, .stack(new))
    }

    // MARK: Live words

    private func live(_ snapshot: WidgetSnapshot, _ settings: LiveWordsSettings, after last: LiveWordsState? = nil) throws -> LiveWordsState {
        try XCTUnwrap(LiveWordsState(
            snapshot: snapshot, settings: settings, after: last?.words.last?.id, place: last?.place ?? .init(), startsAt: now, now: now
        ))
    }

    func testNextGoesThroughTheRoundAndStartsAgain() throws {
        let snapshot = snapshot(["a", "b", "c", "d", "e"].map { card($0) })
        var settings = LiveWordsSettings()
        settings.order = .inOrder
        settings.count = 2
        settings.hours = 3
        var state = try live(snapshot, settings), pages = [state.words.map(\.word)]
        XCTAssertEqual(state.endsAt, now.addingTimeInterval(10_800))
        for _ in 0..<3 {
            state = try live(snapshot, settings, after: state)
            pages.append(state.words.map(\.word))
        }
        XCTAssertEqual(pages, [["a", "b"], ["c", "d"], ["e"], ["a", "b"]])
        XCTAssertNil(LiveWordsState(snapshot: .empty, settings: settings, after: nil, place: .init(), startsAt: now, now: now))
    }

    func testChangedSettingsKeepTheWordsOnTheCard() throws {
        let cards = ["a", "b", "c", "d"].map { card($0) }
        var snapshot = snapshot(cards), settings = LiveWordsSettings()
        settings.order = .inOrder
        var state = try live(snapshot, settings)
        state = try live(snapshot, settings, after: state)
        state.isRevealed = true
        func refreshed() throws -> LiveWordsState {
            try XCTUnwrap(state.refreshed(snapshot: snapshot, settings: settings, startsAt: now, now: now))
        }
        XCTAssertEqual(try refreshed(), state, "nothing has changed")
        settings.color = .mint
        settings.hours = 1
        XCTAssertEqual(try refreshed().words.map(\.word), ["b"])
        XCTAssertTrue(try refreshed().isRevealed)
        XCTAssertEqual(try refreshed().color, .mint)
        XCTAssertEqual(try refreshed().endsAt, now.addingTimeInterval(3_600), "counted from the start")
        settings.count = 4
        XCTAssertEqual(try refreshed().words.map(\.word), ["a", "b", "c", "d"], "no empty places")
        XCTAssertFalse(try refreshed().isRevealed)
        settings.count = 1
        snapshot.stacks[0].cards.remove(at: 1)
        XCTAssertEqual(try refreshed().words.map(\.word), ["c"], "a deleted word gives way to the next one")
        snapshot.stacks[0].cards = []
        XCTAssertNil(state.refreshed(snapshot: snapshot, settings: settings, startsAt: now, now: now))
    }

    func testTheCardFitsIntoFourKilobytes() throws {
        for (letter, count) in ["Ж", "漢", "👨‍👩‍👧‍👦"].flatMap({ [($0, 1), ($0, 4)] }) {
            let long = String(repeating: letter, count: 400)
            let cards = (0..<4).map { _ in
                WidgetCardSnapshot(
                    id: UUID(), word: long, translation: long, lifecycle: "new", repeatCount: 0, threshold: 5, dueAt: nil,
                    createdAt: now, phonetic: long
                )
            }
            var settings = LiveWordsSettings()
            settings.count = count
            settings.showsTranscription = true
            let size = try JSONEncoder().encode(live(snapshot(cards), settings)).count
            XCTAssertLessThan(size, 3_600)
        }
    }

    // MARK: One widget

    func testAWidgetFollowsTheAppUntilItHasItsOwnChoice() {
        var app = LockWordSettings()
        app.interval = .never
        app.cardID = UUID()
        let intent = LockWordIntent()
        XCTAssertEqual(intent.settings(over: app), app)
        intent.source = .app
        XCTAssertEqual(intent.settings(over: app), app)
        let set = LockScreenSource.wordSet(UUID())
        intent.source = LockSourceEntity(id: set.text, name: "Trip")
        intent.translation = .off
        let own = intent.settings(over: app)
        XCTAssertEqual(own.source, set)
        XCTAssertNil(own.cardID, "the fixed word belongs to other words")
        XCTAssertEqual(own.interval, .halfHour)
        XCTAssertFalse(own.showsTranslation)
        app.source = set
        XCTAssertNil(intent.settings(over: app).cardID, "also when the app has the same source")
        intent.interval = .day
        XCTAssertEqual(intent.settings(over: app).interval, .day)
    }

    func testTheClockPutForwardMovesNoWord() {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        for evening in ["2027-03-27T21:10:00Z", "2027-10-30T21:10:00Z"] {
            let dates = LockWordRotation.dates(from: testDate(evening), interval: .threeHours, calendar: berlin)
            XCTAssertEqual(dates.dropFirst().map { berlin.component(.hour, from: $0) }, [0, 3, 6, 9, 12, 15, 18, 21])
            for date in dates.dropFirst() {
                XCTAssertEqual(
                    LockWordRotation.turn(at: date, interval: .threeHours, calendar: berlin),
                    LockWordRotation.turn(at: date.addingTimeInterval(-1), interval: .threeHours, calendar: berlin) + 1
                )
            }
        }
    }

    func testAMergeKeepsTheFixedWord() {
        let old = UUID(), new = UUID(), other = UUID()
        var settings = LockScreenSettings()
        settings.underClock.cardID = old
        settings.aboveClock.cardID = other
        settings.replaceCards([old: new])
        XCTAssertEqual(settings.underClock.cardID, new)
        XCTAssertEqual(settings.aboveClock.cardID, other)
    }

    func testATapOnTheLockScreenIsKnown() {
        let id = UUID(), url = AppLinks.card(id: id).fromLockScreen
        XCTAssertTrue(url.isFromLockScreen)
        XCTAssertEqual(AppDestination.parse(url), .card(id: id))
        XCTAssertFalse(AppLinks.card(id: id).isFromLockScreen)
        XCTAssertEqual(AppDestination.parse(AppLinks.lockScreen.fromLockScreen), .lockScreen)
        XCTAssertEqual(AppDestination.parse(AppLinks.newWord), .newWord)
    }
}
