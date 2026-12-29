import WidgetKit
import XCTest
@testable import flipabulary

/// What a widget shows during the day, where a tap leads, and when iOS asks again.
@MainActor
final class WidgetTimelineTests: XCTestCase {
    private var group: BorrowedAppGroup!
    /// Noon of the device: the widgets count its days.
    private let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 12))!
    private let stackID = UUID(), setID = UUID(), gone = UUID()

    override func setUp() async throws { group = try await BorrowedAppGroup() }
    override func tearDown() async throws { group.giveBack() }

    private func hours(_ count: Double) -> Date { now.addingTimeInterval(count * 3_600) }

    private func card(_ word: String, due: Double? = nil, lifecycle: String = "learning") -> WidgetCardSnapshot {
        WidgetCardSnapshot(
            id: UUID(), word: word, translation: "t-\(word)", lifecycle: lifecycle, repeatCount: 1, threshold: 5,
            dueAt: due.map(hours), createdAt: hours(-100), reviewedAt: hours(-1)
        )
    }

    /// One stack with these words and a word set with the first of them.
    @discardableResult
    private func publish(_ cards: [WidgetCardSnapshot], _ change: (inout WidgetSnapshot) -> Void = { _ in }) throws -> WidgetSnapshot {
        var snapshot = WidgetSnapshot.empty
        snapshot.generatedAt = hours(-1)
        snapshot.stacks = [WidgetStackSnapshot(
            id: stackID, name: "Stack", savedCount: cards.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0, cards: cards
        )]
        let first = Array(cards.prefix(1))
        snapshot.wordSets = [WidgetWordSetSnapshot(
            id: setID, name: "Set", cards: first, savedCount: first.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0
        )]
        change(&snapshot)
        try group.publish(snapshot)
        return snapshot
    }

    private func source(_ source: LockScreenSource) -> LockSourceEntity { LockSourceEntity(id: source.text, name: "") }
    private func opens(_ url: URL) -> AppDestination? { AppDestination.parse(url) }

    // MARK: Words to review, the circle

    private func due(_ choice: LockScreenSource? = nil, at date: Date? = nil) -> [LockDueEntry] {
        let intent = LockDueIntent()
        intent.source = choice.map(source)
        return LockDueProvider().timeline(for: intent, now: date ?? now).entries
    }

    func testTheCircleCountsUpAsWordsBecomeDueAndStartsTheirReview() throws {
        try publish([card("a", due: -1), card("b", due: 2), card("c", due: 5), card("d", due: 30)])
        let day = due(.stack(stackID))
        XCTAssertEqual(day.map(\.content), [.due(1), .due(2), .due(3), .due(3)])
        XCTAssertEqual(day.map(\.date), [now, hours(2), hours(5), hours(12)])
        XCTAssertEqual(opens(day[0].url), .review(stackID: stackID))
        XCTAssertEqual(due().map { opens($0.url) }.first, .review(stackID: nil))
        XCTAssertEqual(LockDueProvider().timeline(for: LockDueIntent(), now: now).policy, .atEnd)
    }

    func testTheCircleFollowsTheAppUntilItHasItsOwnChoice() throws {
        try publish([card("a", due: -1)]) {
            $0.stacks.append(WidgetStackSnapshot(
                id: self.gone, name: "Other", savedCount: 2, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0,
                cards: [self.card("x", due: -1), self.card("y", due: -1)]
            ))
            $0.lockScreen.dueSource = .stack(self.gone)
        }
        XCTAssertEqual(due().first?.content, .due(2))
        XCTAssertEqual(opens(try XCTUnwrap(due().first?.url)), .review(stackID: gone))
        XCTAssertEqual(due(.stack(stackID)).first?.content, .due(1))
        XCTAssertEqual(due(.all).first?.content, .due(3))
    }

    func testTheCircleWithNothingToReviewLeadsToWhatHelps() throws {
        try publish([card("a", due: 30)])
        XCTAssertEqual(due().first?.content, .due(0))
        XCTAssertEqual(due().first.flatMap { opens($0.url) }, .words(stackID: nil), "nothing to review: no empty review")
        XCTAssertEqual(due(.stack(gone)).first?.content, .sourceDeleted)
        XCTAssertEqual(due(.stack(gone)).first.flatMap { opens($0.url) }, .lockScreen)
        try publish([])
        XCTAssertEqual(due().first?.content, .noWords)
        XCTAssertEqual(due().first.flatMap { opens($0.url) }, .newWord)
        group.removeFile()
        XCTAssertEqual(due().map(\.content), [.unavailable])
        let policy = LockDueProvider().timeline(for: LockDueIntent(), now: now).policy
        XCTAssertEqual(policy, .after(hours(0.25)), "the words can be read after the first unlock")
    }

    // MARK: A word on the Lock Screen

    private func word(_ change: (LockWordIntent) -> Void = { _ in }, at date: Date? = nil) -> Timeline<LockWordEntry> {
        let intent = LockWordIntent()
        change(intent)
        return LockWordProvider { $0.underClock }.timeline(for: intent, now: date ?? now)
    }

    func testATapOnTheWordOpensThisWordAllDay() throws {
        let cards = ["a", "b", "c"].map { card($0) }
        try publish(cards) { $0.lockScreen.underClock.interval = .hour }
        let day = word()
        XCTAssertEqual(day.entries.count, 25)
        XCTAssertEqual(day.policy, .atEnd)
        var seen: Set<UUID> = []
        for entry in day.entries {
            guard case .words(let shown) = entry.content, let card = shown.first else { return XCTFail("no word") }
            XCTAssertEqual(opens(entry.content.url.fromLockScreen), .card(id: card.id))
            seen.insert(card.id)
        }
        XCTAssertEqual(seen, Set(cards.map(\.id)))
    }

    func testAWidgetShowsItsOwnWordsAtItsOwnPace() throws {
        let cards = ["a", "b", "c"].map { card($0) }
        try publish(cards)
        let own = word { $0.source = self.source(.wordSet(self.setID)); $0.interval = .threeHours; $0.translation = .off }
        XCTAssertEqual(own.entries.count, 9)
        XCTAssertEqual(Set(own.entries.map(\.content)), [.words([cards[0]])], "only the word of the set")
        XCTAssertTrue(own.entries.allSatisfy { !$0.settings.showsTranslation })
        XCTAssertEqual(word().entries.count, 49, "as in the app: every half hour")
    }

    func testTheFixedWordStaysAndIsAskedForAgain() throws {
        let cards = ["a", "b"].map { card($0) }
        try publish(cards) {
            $0.lockScreen.underClock.interval = .never
            $0.lockScreen.underClock.cardID = cards[1].id
        }
        XCTAssertEqual(word().entries.map(\.content), [.words([cards[1]])])
        XCTAssertEqual(word().policy, .after(hours(6)), "an edited word must not stay as it was forever")
    }

    func testAWidgetWithoutItsWordsLeadsToWhatHelps() throws {
        try publish([card("a")])
        let removed = word { $0.source = self.source(.wordSet(self.gone)) }.entries
        XCTAssertEqual(Set(removed.map(\.content)), [.sourceDeleted])
        XCTAssertEqual(opens(removed[0].content.url.fromLockScreen), .lockScreen)
        try publish([])
        XCTAssertEqual(word().entries.first?.content, .noWords)
        XCTAssertEqual(word().entries.first.flatMap { opens($0.content.url) }, .words(stackID: nil))
        group.removeFile()
        XCTAssertEqual(word().entries.map(\.content), [.unavailable])
        XCTAssertEqual(word().policy, .after(hours(0.25)), "the words can be read after the first unlock")
    }

    // MARK: Next review

    private func countdown(_ choice: WidgetSourceEntity? = nil, _ length: CountdownLength = .schedule) -> Timeline<CountdownEntry> {
        let intent = CountdownConfigurationIntent()
        intent.source = choice
        intent.length = length
        return CountdownProvider().timeline(for: intent, now: now)
    }

    func testTheCountdownRunsOutAndCallsToTheReview() throws {
        let snapshot = try publish([card("a", due: 2), card("b", due: 3)])
        let day = countdown(.stack(snapshot.stacks[0]))
        XCTAssertEqual(day.policy, .atEnd)
        for entry in day.entries {
            if entry.date < hours(2) {
                XCTAssertEqual(entry.content, .running(from: hours(-1), to: hours(2)))
                XCTAssertEqual(opens(entry.url), .words(stackID: stackID))
            } else {
                XCTAssertEqual(entry.content, .due(entry.date < hours(3) ? 1 : 2))
                XCTAssertEqual(opens(entry.url), .review(stackID: stackID))
            }
        }
        XCTAssertTrue(day.entries.contains { $0.date == hours(2) }, "called at the right moment")
        XCTAssertTrue(day.entries.contains { $0.date == hours(3) })
    }

    func testTheCountdownTakesTheWordsOfTheAppOrItsOwn() throws {
        let snapshot = try publish([card("a", due: 6), card("b", due: 2)]) { $0.defaultWordSetID = self.setID }
        XCTAssertEqual(countdown().entries.first?.content, .running(from: hours(-1), to: hours(6)), "the set of the app")
        XCTAssertEqual(countdown(.stack(snapshot.stacks[0])).entries.first?.content, .running(from: hours(-1), to: hours(2)))
        XCTAssertEqual(countdown(.all, .one).entries.first?.content, .due(0), "the chosen hour is over")
        XCTAssertEqual(countdown(.all, .one).entries.first.flatMap { opens($0.url) }, .words(stackID: nil))
    }

    func testTheCountdownWithoutItsWordsLeadsToWhatHelps() throws {
        try publish([card("a", due: 2)])
        let removed = countdown(WidgetSourceEntity(id: gone.uuidString, name: "", kind: .stack)).entries
        XCTAssertEqual(Set(removed.map(\.content)), [.sourceDeleted])
        try publish([])
        XCTAssertEqual(countdown().entries.first?.content, .noWords)
        XCTAssertEqual(countdown().entries.first.flatMap { opens($0.url) }, .newWord)
        group.removeFile()
        XCTAssertEqual(countdown().entries.first?.content, .unavailable, "a missing file is no empty library")
        XCTAssertEqual(countdown().entries.first.flatMap { opens($0.url) }, .words(stackID: nil))
    }

    // MARK: List and summary

    func testTheListShowsAndOpensItsOwnWords() throws {
        let cards = [card("b", due: 1), card("a", due: 2)]
        let snapshot = try publish(cards), intent = ListConfigurationIntent()
        intent.source = .wordSet(snapshot.wordSets[0])
        intent.showTranslations = false
        intent.look = .calm
        var entry = ListProvider().entry(intent, snapshot, at: now)
        XCTAssertEqual(entry.cards.map(\.word), ["b"])
        XCTAssertEqual(opens(entry.wordsURL), .words(stackID: nil, wordSetID: setID))
        XCTAssertFalse(entry.showTranslations)
        XCTAssertEqual(entry.look, .calm)

        intent.source = .stack(snapshot.stacks[0])
        intent.sort = .alphabetical
        entry = ListProvider().entry(intent, snapshot, at: now)
        XCTAssertEqual(entry.cards.map(\.word), ["a", "b"])
        XCTAssertEqual(opens(entry.wordsURL), .words(stackID: stackID))

        // The set was removed and the app has no other one: all words are shown, a tap opens the same.
        intent.source = WidgetSourceEntity(id: gone.uuidString, name: "", kind: .wordSet)
        entry = ListProvider().entry(intent, snapshot, at: now)
        XCTAssertNotNil(entry.notice)
        XCTAssertEqual(entry.cards.count, 2)
        XCTAssertEqual(opens(entry.wordsURL), .words(stackID: nil))
    }

    func testTheSummaryOfAStackOpensThisStack() throws {
        let snapshot = try publish([card("a", due: -1)]) {
            $0.stacks.append(WidgetStackSnapshot(
                id: self.gone, name: "Other", savedCount: 1, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0, cards: [self.card("x", due: -1)]
            ))
            $0.defaultStackID = self.stackID
        }
        let intent = SummaryConfigurationIntent()
        func shown() -> (due: Int, opens: AppDestination?) {
            let entry = SummaryProvider().entry(intent, snapshot, at: now)
            return (entry.summary.due, opens(entry.wordsURL))
        }
        XCTAssertTrue(shown() == (1, .words(stackID: stackID)), "the stack of the app")
        intent.stack = WidgetStackEntity(id: gone.uuidString, name: "Other", isAllStacks: false)
        XCTAssertTrue(shown() == (1, .words(stackID: gone)))
        intent.stack = .all
        XCTAssertTrue(shown() == (2, .words(stackID: nil)))
    }

    func testTheWordCardOpensTheWordItShows() throws {
        let snapshot = try publish([card("a")])
        func entry(_ source: LockScreenSource) -> WidgetCardEntry {
            CardProvider.entry(snapshot, source: source, position: .init(), look: .cards)
        }
        XCTAssertEqual(opens(entry(.all).url), .card(id: snapshot.stacks[0].cards[0].id))
        XCTAssertEqual(opens(entry(.stack(gone)).url), .words(stackID: nil))
        XCTAssertEqual(opens(CardProvider.entry(.empty, source: .all, position: .init(), look: .cards).url), .newWord)
    }

    // MARK: Words that cannot be read

    /// Before the first unlock after a restart the library is not empty, only closed.
    func testWordsThatCannotBeReadAreNoEmptyLibraryAndAreTriedAgain() async throws {
        let soon = TimelineReloadPolicy.after(now.addingTimeInterval(900))
        let list = WidgetData.timeline(snapshot: nil, now: now) { _, _ in fatalError() }
        XCTAssertEqual(list.entries.map(\.isUnavailable), [true])
        XCTAssertEqual(list.policy, soon)
        let countdown = CountdownProvider().timeline(for: CountdownConfigurationIntent(), now: now)
        XCTAssertEqual(countdown.entries.map(\.content), [.unavailable])
        XCTAssertEqual(countdown.policy, soon)
        let card = CardProvider().timeline(for: CardConfigurationIntent())
        XCTAssertEqual(card.entries.map(\.content), [.unavailable])
        XCTAssertNotEqual(card.policy, .never)
        try publish([])
        XCTAssertEqual(CardProvider().timeline(for: CardConfigurationIntent()).entries.map(\.content), [.noWords])
    }

    /// Cairo moves the clock at midnight: 24 April 2026 starts at 01:00, 25 April at 00:00.
    func testTheDayEndsAtMidnightAlsoAfterOneThatWasSkipped() throws {
        let calendar = testCalendar(timeZone: "Africa/Cairo")
        func date(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 4, day: day, hour: hour))! }
        let noon = date(24, 12), midnight = date(25, 0)
        XCTAssertEqual(WidgetData.changes(of: .empty, now: noon, calendar: calendar), [noon, midnight])
        XCTAssertEqual(LockWordRotation.dates(from: noon, interval: .day, calendar: calendar).prefix(3), [noon, midnight, date(26, 0)])
        let snapshot = try publish([card("a", lifecycle: "new")]) {
            $0.stacks[0].newCardsPerDay = 1
            $0.stacks[0].remainingNewCards = 0
            $0.stacks[0].cards[0].reviewedAt = nil
            $0.generatedAt = noon
        }
        guard case .running(_, let end) = WidgetCountdown(snapshot, source: .all, length: .schedule, at: noon, calendar: calendar) else {
            return XCTFail("the new word waits for the next day")
        }
        XCTAssertEqual(end, midnight)
    }
}
