import ActivityKit
import SwiftData
import XCTest
@testable import flipabulary

/// Live words with the real cards of iOS. ActivityKit follows the clock of the device, so these tests do as well.
@MainActor
final class LiveWordsFlowTests: XCTestCase {
    private var group: BorrowedAppGroup!
    private var harness: TestHarness!
    private var maintenance: MaintenanceService!

    override func setUp() async throws {
        group = try await BorrowedAppGroup()
        await endEverything()
        XCTAssertTrue(ActivityAuthorizationInfo().areActivitiesEnabled)
        harness = try TestHarness()
        maintenance = MaintenanceService(
            modelContext: harness.context, preferences: harness.preferences, calendar: testCalendar(), widgetReloader: NoopWidgetReloader()
        )
        harness.preferences.preferences.lockScreen.live.order = .inOrder
    }

    override func tearDown() async throws {
        await endEverything()
        harness.finish()
        group.giveBack()
    }

    private func endEverything() async {
        await LiveWords.inTurn {
            for card in LiveWords.Card.activities { await card.end(nil, dismissalPolicy: .immediate) }
        }
        let isEmpty = await eventually { LiveWords.Card.activities.allSatisfy { $0.activityState == .dismissed || $0.activityState == .ended } }
        XCTAssertTrue(isEmpty)
    }

    // MARK: Helpers

    private func snapshot(_ words: [String], _ change: (inout LiveWordsSettings) -> Void = { _ in }) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot.empty
        snapshot.stacks = [WidgetStackSnapshot(
            id: UUID(), name: "Stack", savedCount: words.count, dueCount: 0, learnedCount: 0, learningCount: 0, newCount: 0,
            cards: words.map {
                WidgetCardSnapshot(id: UUID(), word: $0, translation: "t-\($0)", lifecycle: "learning", repeatCount: 0, threshold: 5, dueAt: nil, createdAt: .distantPast)
            }
        )]
        snapshot.lockScreen.live.order = .inOrder
        change(&snapshot.lockScreen.live)
        return snapshot
    }

    private var shown: [String]? { LiveWords.running?.content.state.words.map(\.word) }
    /// Cards on the Lock Screen, without the planned ones.
    private var up: [LiveWords.Card] { LiveWords.cards.filter { $0.activityState == .active || $0.activityState == .stale } }

    private func assertShown(_ words: [String]?, _ message: String = "", line: UInt = #line) async {
        _ = await eventually { shown == words }
        XCTAssertEqual(shown, words, message, line: line)
    }

    // MARK: Buttons

    func testASecondStartReplacesTheCardAndGoesOnFromThere() async throws {
        try group.publish(snapshot(["a", "b", "c"]))
        _ = try await StartLiveWordsIntent().perform()
        await assertShown(["a"])
        let first = LiveWords.running?.id
        try await LiveWords.start()
        await assertShown(["b"])
        XCTAssertNotEqual(LiveWords.running?.id, first)
        let isAlone = await eventually { up.count == 1 }
        XCTAssertTrue(isAlone, "one card at a time")
    }

    func testNextCoversTheTranslationAndANewCardGoesOn() async throws {
        try group.publish(snapshot(["a", "b", "c", "d"]))
        try await LiveWords.start()
        await assertShown(["a"])
        _ = try await ShowLiveTranslationIntent().perform()
        let isOpen = await eventually { LiveWords.running?.content.state.showsSecond == true }
        XCTAssertTrue(isOpen)
        await assertShown(["a"], "the eye changes no word")

        _ = try await NextLiveWordsIntent().perform()
        await assertShown(["b"])
        XCTAssertEqual(LiveWords.running?.content.state.showsSecond, false, "the next word is covered again")
        XCTAssertEqual(LockScreenUsage.load(group.defaults).days, 1, "Next counts as a day of use")

        await LiveWords.end()
        await assertShown(nil)
        try await LiveWords.start()
        await assertShown(["c"])
    }

    func testStartsButtonsAndRefreshesNeverRunIntoEachOther() async {
        var log: [String] = []
        func work(_ name: String) -> Task<Void, Never> {
            Task {
                await LiveWords.inTurn {
                    log.append(name + " begins")
                    for _ in 0..<5 { await Task.yield() }
                    log.append(name + " ends")
                }
            }
        }
        for task in [work("start"), work("next"), work("refresh")] { await task.value }
        XCTAssertEqual(log, ["start begins", "start ends", "next begins", "next ends", "refresh begins", "refresh ends"])
    }

    /// The next change builds on what the card tells, so it must tell the new state as soon as the change is done.
    func testAChangeIsDoneWhenTheCardShowsIt() async throws {
        try group.publish(snapshot(["a"]))
        try await LiveWords.start()
        let card = try XCTUnwrap(LiveWords.running)
        for number in 1...8 {
            var state = card.content.state
            state.endsAt = card.attributes.startsAt.addingTimeInterval(3_600 + Double(number) / 7)
            state.isRevealed.toggle()
            state.isDark = number % 2 == 0 ? nil : true
            state.sourceName = number % 3 == 0 ? nil : "👨‍👩‍👧‍👦 \"Ж漢\" \(number)"
            state.words = (0..<4).map { .init(id: UUID(), word: "e\u{301}\n\($0)", translation: "t", phonetic: nil) }
            await LiveWords.change(card, to: state)
            XCTAssertEqual(card.content.state, state, "change \(number)")
        }
    }

    func testAWordOfACardThatWasSwipedAwayComesAgain() async throws {
        try group.publish(snapshot(["a", "b", "c"]))
        try await LiveWords.start()
        await assertShown(["a"])
        let card = try XCTUnwrap(LiveWords.running), position = LiveWordsPosition.load()
        var state = card.content.state
        state.isRevealed.toggle()
        await card.end(nil, dismissalPolicy: .immediate)
        let begin = ContinuousClock.now
        let isShown = await LiveWords.change(card, to: state)
        XCTAssertFalse(isShown)
        XCTAssertLessThan(ContinuousClock.now - begin, .milliseconds(400), "nobody waits for a card that is gone")
        await LiveWords.next()
        XCTAssertEqual(LiveWordsPosition.load(), position, "Next without a card moves nobody on")
        try await LiveWords.start()
        await assertShown(["b"])
    }

    func testAStartRightAfterTheEndShowsOneCard() async throws {
        try group.publish(snapshot(["a", "b", "c"]))
        for word in ["a", "b", "c"] {
            try await LiveWords.start()
            await assertShown([word])
            await LiveWords.end()
        }
        try await LiveWords.start()
        await assertShown(["a"])
        XCTAssertEqual(up.count, 1)
    }

    func testNextStartsTheRoundAgain() async throws {
        try group.publish(snapshot(["a", "b", "c"]) { $0.count = 2 })
        try await LiveWords.start()
        await assertShown(["a", "b"])
        await LiveWords.next()
        await assertShown(["c"])
        await LiveWords.next()
        await assertShown(["a", "b"])
    }

    func testWithoutWordsNothingStartsAndTheCardStays() async throws {
        func assertNoStart(line: UInt = #line) async {
            do {
                try await LiveWords.start()
                XCTFail("started", line: line)
            } catch {
                XCTAssertEqual(error, .noWords, line: line)
            }
        }
        await assertNoStart()
        XCTAssertTrue(up.isEmpty)

        let words = snapshot(["a", "b"])
        try group.publish(words)
        try await LiveWords.start()
        await assertShown(["a"])
        var deleted = words
        deleted.lockScreen.live.source = .stack(UUID())
        try group.publish(deleted)
        let position = LiveWordsPosition.load()
        await assertNoStart()
        await LiveWords.next()
        XCTAssertEqual(LiveWordsPosition.load(), position, "a deleted source shows no other words")
        group.removeFile()
        await assertNoStart()
        await LiveWords.next()
        XCTAssertEqual(LiveWordsPosition.load(), position)
        await assertShown(["a"], "unreadable words are no reason to take the card away")
        try group.publish(words)
        await LiveWords.next()
        await assertShown(["b"])
    }

    func testAButtonOnACardOverItsTimeTakesItAway() async throws {
        let data = snapshot(["a", "b"]), start = Date().addingTimeInterval(-9 * 3_600)
        try group.publish(data)
        let state = try XCTUnwrap(LiveWordsState(
            snapshot: data, settings: data.lockScreen.live, after: nil, place: .init(), startsAt: start, now: start
        ))
        for button in [LiveWords.next, LiveWords.toggleTranslation] {
            _ = try LiveWords.Card.request(
                attributes: LiveWordsAttributes(startsAt: start), content: ActivityContent(state: state, staleDate: nil)
            )
            XCTAssertEqual(up.count, 1)
            XCTAssertNil(LiveWords.running)
            await button()
            let isGone = await eventually { up.isEmpty }
            XCTAssertTrue(isGone)
        }
        XCTAssertEqual(LiveWordsPosition.load(), .init(), "the learner did not go on")
    }

    // MARK: The app

    /// The words are published in the order they were added.
    @discardableResult
    private func library(_ words: [String]) async throws -> LiveWordsService {
        let stack = harness.makeStack()
        for (index, word) in words.enumerated() {
            harness.makeCard(word: word, stack: stack, createdAt: harness.clock.now.addingTimeInterval(Double(index)))
        }
        try harness.save()
        await publish()
        return LiveWordsService(maintenance: maintenance)
    }

    private func publish() async {
        maintenance.publishSnapshot()
        await maintenance.waitForPublication()
    }

    private func delete(_ words: [String]) async throws {
        for card in maintenance.cards() where words.contains(card.word) { harness.context.delete(card) }
        try harness.save()
        await publish()
    }

    private var live: LiveWordsSettings {
        get { harness.preferences.preferences.lockScreen.live }
        set { harness.preferences.preferences.lockScreen.live = newValue }
    }

    func testStartWithUnpublishedWordsIsRefused() async throws {
        // An older file is there, but the words of now cannot be written.
        harness.makeCard(word: "kept", stack: harness.makeStack())
        try harness.save()
        try group.publish(snapshot(["deleted meanwhile"]))
        let blocked = FileManager.default.temporaryDirectory.appending(path: "blocked-\(UUID())")
        try Data().write(to: blocked)
        defer { try? FileManager.default.removeItem(at: blocked) }
        let failing = MaintenanceService(
            modelContext: harness.context, preferences: harness.preferences,
            snapshotStore: WidgetSnapshotStore(fileURL: blocked.appending(path: "words.json")), widgetReloader: NoopWidgetReloader()
        )
        failing.publishSnapshot()
        let service = LiveWordsService(maintenance: failing)
        await service.start()
        XCTAssertEqual(service.problem, .refused)
        XCTAssertNil(service.runningUntil)
        XCTAssertTrue(up.isEmpty)

        try FileManager.default.removeItem(at: blocked)
        await service.start()
        XCTAssertNil(service.problem, "the next start writes them")
        XCTAssertNotNil(service.runningUntil)
    }

    func testTheAppTellsWhatIsUp() async throws {
        let service = try await library([])
        await service.start()
        XCTAssertEqual(service.problem, .noWords)
        XCTAssertNil(service.runningUntil)

        harness.makeCard(word: "a", stack: try XCTUnwrap(maintenance.stacks().first))
        try harness.save()
        await publish()
        await service.start()
        XCTAssertNil(service.problem)
        XCTAssertFalse(service.isWorking)
        XCTAssertEqual(try XCTUnwrap(service.runningUntil).timeIntervalSinceNow, 8 * 3_600, accuracy: 60)
        await service.end()
        XCTAssertNil(service.runningUntil)
        XCTAssertTrue(up.isEmpty)
    }

    func testTheCardFollowsSettingsAndDeletedWords() async throws {
        let service = try await library(["a", "b", "c"])
        await service.start()
        await LiveWords.next()
        await assertShown(["b"])
        let card = try XCTUnwrap(LiveWords.running)
        live.hours = 2
        live.color = .mint
        await publish()
        await service.refresh()
        let isMint = await eventually { LiveWords.running?.content.state.color == .mint }
        XCTAssertTrue(isMint)
        XCTAssertEqual(shown, ["b"], "changed settings keep the word")
        XCTAssertEqual(LiveWords.running?.id, card.id)
        XCTAssertEqual(LiveWords.running?.content.state.endsAt, card.attributes.startsAt.addingTimeInterval(7_200))

        try await delete(["b"])
        await service.refresh()
        await assertShown(["c"], "the next word takes the place of a deleted one")

        try await delete(["a", "c"])
        await service.refresh()
        XCTAssertNil(service.runningUntil)
        XCTAssertTrue(up.isEmpty, "no words, no card")
    }

    // MARK: Chosen days

    private var planned: [LiveWords.Card] {
        LiveWords.Card.activities.filter(LiveWords.isPlanned).sorted { $0.attributes.startsAt < $1.attributes.startsAt }
    }

    /// Every day, some hours from now.
    private func schedule(inHours hours: Double) {
        let parts = maintenance.calendar.dateComponents([.hour, .minute], from: Date().addingTimeInterval(hours * 3_600))
        live.schedule = LiveWordsSchedule(isOn: true, weekdays: Set(1...7), hour: parts.hour!, minute: parts.minute!)
    }

    func testPlannedDaysBeginWithOtherWordsAndNeverMeetTheCard() async throws {
        let service = try await library(["a", "b", "c", "d", "e", "f", "g"])
        schedule(inHours: 3)
        await publish()
        await service.refresh()
        XCTAssertFalse(service.planWasRefused)
        XCTAssertGreaterThan(planned.count, 1)
        XCTAssertEqual(service.planned, planned.map(\.attributes.startsAt))
        XCTAssertLessThan(try XCTUnwrap(service.planned.first).timeIntervalSinceNow, 3 * 3_600 + 1)
        XCTAssertEqual(planned.map { $0.content.state.words[0].word }, Array(["a", "b", "c", "d", "e"].prefix(planned.count)))
        XCTAssertNil(service.runningUntil)

        await service.start()
        let end = try XCTUnwrap(service.runningUntil)
        await assertShown(["a"], "what is only planned moves nobody on")
        XCTAssertFalse(service.planned.isEmpty)
        XCTAssertTrue(service.planned.allSatisfy { $0 >= end }, "no second card while one is up")
        XCTAssertEqual(planned.first?.content.state.words.map(\.word), ["b"])

        await service.end()
        XCTAssertLessThan(try XCTUnwrap(service.planned.first), end, "the day is free again")
    }

    func testPlannedDaysFollowTheLibraryAndTheSchedule() async throws {
        let service = try await library(["a", "b", "c"])
        schedule(inHours: 3)
        await publish()
        await service.refresh()
        XCTAssertFalse(planned.isEmpty)
        try await delete(["a", "c"])
        await service.refresh()
        XCTAssertFalse(planned.isEmpty)
        XCTAssertEqual(Set(planned.flatMap { $0.content.state.words.map(\.word) }), ["b"], "words that are gone do not come")

        // Also when the words could not be published: the file still has the old settings.
        live.schedule.isOn = false
        await service.refresh()
        XCTAssertTrue(planned.isEmpty, "switched off, nothing is left")
        await publish()
        await service.refresh()
        XCTAssertTrue(planned.isEmpty)
        XCTAssertEqual(service.planned, [])
        XCTAssertFalse(service.planWasRefused)
    }

    func testQuickTapsLoseNoWord() async throws {
        try group.publish(snapshot(["a", "b", "c", "d", "e", "f"]))
        try await LiveWords.start()
        await withTaskGroup(of: Void.self) { taps in
            for _ in 0..<4 { taps.addTask { await LiveWords.next() } }
        }
        await assertShown(["e"])
        async let one: Void = LiveWords.toggleTranslation()
        async let two: Void = LiveWords.toggleTranslation()
        _ = await (one, two)
        // The eye covers nothing for good: a third tap opens the word.
        await LiveWords.toggleTranslation()
        let isOpen = await eventually { LiveWords.running?.content.state.isRevealed == true }
        XCTAssertTrue(isOpen, "two taps cancel each other")
    }

    /// Several changes: whether iOS is late differs from one to the next.
    func testAChangedDurationIsKnownAtOnceAndMovesThePlannedDays() async throws {
        let service = try await library(["a", "b", "c"])
        live.hours = 2
        schedule(inHours: 3)
        await publish()
        await service.start()
        for turn in 0..<6 {
            let hours = turn % 2 == 0 ? 8 : 2
            live.hours = hours
            await publish()
            await service.refresh()
            let card = try XCTUnwrap(LiveWords.running), end = card.attributes.startsAt.addingTimeInterval(Double(hours) * 3_600)
            XCTAssertEqual(service.runningUntil, end, "change \(turn)")
            let first = try XCTUnwrap(service.planned.first)
            XCTAssertGreaterThanOrEqual(first, end, "change \(turn): no second card while one is up")
            if hours == 2 { XCTAssertLessThan(first.timeIntervalSinceNow, 3 * 3_600 + 1, "change \(turn): the day is free again") }
        }
    }

    func testAStartMakesRoomWhenPlannedDaysTookItAll() async throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Days are planned from iOS 26 on") }
        let data = snapshot(["a", "b"])
        try group.publish(data)
        let count = try fill(data, startsInDays: true)
        XCTAssertEqual(planned.count, count)
        try await LiveWords.start()
        await assertShown(["a"])
    }

    func testARefusedPlanIsReported() async throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Days are planned from iOS 26 on") }
        let service = try await library(["a", "b"])
        schedule(inHours: 12)
        await publish()
        _ = try fill(XCTUnwrap(WidgetSnapshotStore.shared.load()), startsInDays: false)
        await service.refresh()
        XCTAssertTrue(service.planWasRefused)
        XCTAssertEqual(service.planned, [])
        await service.end()
        XCTAssertFalse(service.planWasRefused)
        XCTAssertFalse(service.planned.isEmpty)
    }

    /// Takes all the cards iOS gives to one app.
    @available(iOS 26, *)
    private func fill(_ data: WidgetSnapshot, startsInDays: Bool) throws -> Int {
        for number in 0..<100 {
            let start = startsInDays ? Date().addingTimeInterval(Double(number + 1) * 86_400) : Date()
            let state = try XCTUnwrap(LiveWordsState(
                snapshot: data, settings: data.lockScreen.live, after: nil, place: .init(), startsAt: start, now: start
            ))
            do {
                if startsInDays {
                    _ = try LiveWords.Card.request(
                        attributes: LiveWordsAttributes(startsAt: start), content: LiveWords.content(state), pushType: nil, style: .standard,
                        alertConfiguration: AlertConfiguration(title: "Live words", body: "Test", sound: .default), start: start
                    )
                } else {
                    _ = try LiveWords.Card.request(attributes: LiveWordsAttributes(startsAt: start), content: LiveWords.content(state))
                }
            } catch {
                XCTAssertGreaterThan(number, 0)
                return number
            }
        }
        throw XCTSkip("iOS sets no limit here")
    }
}
