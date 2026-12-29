import XCTest
@testable import flipabulary

/// The screen "Reminders": every change of the times reaches the reminders that iOS holds.
@MainActor
final class ReminderSettingsTests: XCTestCase {
    private var harness: TestHarness!
    private var stack: VocabularyStack!

    override func setUp() async throws {
        harness = try TestHarness(now: testDate("2026-11-07T10:00:00Z"), calendar: testCalendar())
        stack = harness.makeStack()
        harness.makeCard(word: "word", stack: stack)
        try harness.save()
        await harness.reminders.setEnabled(true)
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
        stack = nil
    }

    private var prefs: ReminderPreferences { harness.reminders.prefs }

    /// As the screen does it.
    private func change(_ edit: (inout ReminderPreferences) -> Void) async {
        edit(&harness.reminders.prefs)
        await harness.reminders.reconcile()
    }

    private var times: [String] { prefs.allTimes.map { String(format: "%02d:%02d", $0.hour, $0.minute) } }

    /// The hours of one day in the week ahead.
    private func scheduled(on day: String = "2026-11-10") -> [String] {
        harness.notifications.pending.values.map(\.fireDate).sorted()
            .map { ISO8601DateFormatter().string(from: $0) }
            .filter { $0.hasPrefix(day) }
            .map { String($0.dropFirst(11).prefix(5)) }
    }

    func testAnAddedTimeComesHalfAnHourLaterAndTheFirstOneStays() async {
        let old = Set(harness.notifications.pending.keys)
        XCTAssertEqual(scheduled(), ["20:00"])
        await change { $0.addTime() }
        XCTAssertEqual(times, ["20:00", "20:30"])
        XCTAssertEqual(scheduled(), ["20:00", "20:30"])
        XCTAssertTrue(old.isSubset(of: harness.notifications.pending.keys), "the first time keeps its reminders")
    }

    func testATimeAddedLateInTheEveningGoesOnAfterMidnight() async {
        await change { $0.setTime($0.allTimes[0].id, hour: 23, minute: 45) }
        await change { $0.addTime() }
        XCTAssertEqual(times, ["00:15", "23:45"])
        await change { $0.addTime() }
        XCTAssertEqual(times, ["00:15", "00:45", "23:45"], "a taken half hour is passed over")
        XCTAssertEqual(scheduled(), ["00:15", "00:45", "23:45"])
    }

    func testAChangedTimeMovesItsRemindersAndTheTimesStaySorted() async throws {
        await change { $0.addTime() }
        let evening = prefs.allTimes[1].id
        let morning = try XCTUnwrap(Calendar.current.date(bySettingHour: 7, minute: 5, second: 0, of: harness.clock.now))
        await change { $0.setTime(evening, to: morning) }
        XCTAssertEqual(times, ["07:05", "20:00"])
        XCTAssertEqual(prefs.allTimes[0].id, evening, "the row keeps its time under the finger")
        XCTAssertEqual(scheduled(), ["07:05", "20:00"])
        XCTAssertEqual(prefs.hour, 7, "earlier versions read the first time")

        await change { $0.setTime(evening, hour: 20, minute: 0) }
        XCTAssertEqual(scheduled(), ["20:00"], "two equal times ring once")
    }

    func testARemovedTimeIsSilentAndTheLastOneStays() async {
        await change { $0.addTime() }
        await change { $0.removeTime($0.allTimes[0].id) }
        XCTAssertEqual(times, ["20:30"])
        XCTAssertEqual(scheduled(), ["20:30"])
        await change { $0.removeTime($0.allTimes[0].id) }
        XCTAssertEqual(times, ["20:30"])
        XCTAssertEqual(scheduled(), ["20:30"])
    }

    func testSwitchedOffRemindersComeBackAsTheyWere() async {
        await change { $0.addTime() }
        await change { $0.weekdays = [3] }
        XCTAssertEqual(scheduled(on: "2026-11-10"), ["20:00", "20:30"], "a Tuesday")
        XCTAssertEqual(harness.notifications.pending.count, 2)

        await harness.reminders.setEnabled(false)
        XCTAssertTrue(harness.notifications.pending.isEmpty)
        XCTAssertNil(harness.reminders.nextScheduledAt)

        await harness.reminders.setEnabled(true)
        XCTAssertEqual(scheduled(on: "2026-11-10"), ["20:00", "20:30"])
        XCTAssertEqual(harness.reminders.nextScheduledAt, testDate("2026-11-10T20:00:00Z"))
    }

    func testManyTimesFillThePlacesOfTheSystemWithTheNearestReminders() async throws {
        for _ in 0..<11 { await change { $0.addTime() } }
        let dates = harness.notifications.pending.values.map(\.fireDate).sorted()
        XCTAssertEqual(dates.count, ReminderScheduler.mostRequests, "iOS drops what is over its limit")
        XCTAssertEqual(dates.first, testDate("2026-11-07T20:00:00Z"))
        // Twelve times a day: five full days fit.
        XCTAssertLessThan(try XCTUnwrap(dates.last), testDate("2026-11-12T20:00:00Z"))
    }

    /// Switched off while iOS was still asking: the late "yes" does not switch them on again.
    func testALateAnswerOfIOSDoesNotSwitchThemOnAgain() async {
        await harness.reminders.setEnabled(false)
        harness.notifications.holdsAuthorization = true
        let calls = harness.notifications.requestAuthorizationCallCount
        let asking = Task { await harness.reminders.setEnabled(true) }
        while harness.notifications.requestAuthorizationCallCount == calls { await Task.yield() }
        await harness.reminders.setEnabled(false)
        harness.notifications.answerAuthorization()
        await asking.value
        XCTAssertFalse(prefs.enabled)
        XCTAssertTrue(harness.notifications.pending.isEmpty)
    }

    // MARK: iOS refuses

    /// Takes no reminder at the refused minute.
    private final class Refusing: NotificationCenterAdapter {
        struct Refused: Error {}
        var refusedTime: String?
        var pending: [String: Date] = [:]

        func requestAuthorization() async -> Bool { true }
        func authorizationState() async -> ReminderAuthorization { .authorized }
        func add(_ request: ReminderRequest) async throws {
            if let refusedTime, ISO8601DateFormatter().string(from: request.fireDate).contains("T\(refusedTime)") { throw Refused() }
            pending[request.identifier] = request.fireDate
        }
        func pendingFeatureRequests() async -> [String] { Array(pending.keys) }
        func deliveredFeatureRequests() async -> [String] { [] }
        func removePending(identifiers: [String]) async { identifiers.forEach { pending[$0] = nil } }
        func removeDelivered(identifiers: [String]) async {}
        var next: Date? { pending.values.min() }
    }

    private func refusing() async -> (Refusing, ReminderService) {
        let system = Refusing()
        let service = ReminderService(
            preferences: harness.preferences, maintenance: harness.maintenance, notifications: system,
            clock: harness.clock, calendar: harness.calendar
        )
        await service.reconcile()
        return (system, service)
    }

    func testARefusedNewTimeIsToldAndTheNextTryBringsIt() async {
        let (system, service) = await refusing()
        system.refusedTime = "10:30"
        service.prefs.addTime()
        service.prefs.setTime(prefs.allTimes[1].id, hour: 10, minute: 30)
        await service.reconcile()
        XCTAssertNotNil(service.lastError)
        XCTAssertEqual(service.nextScheduledAt, testDate("2026-11-07T20:00:00Z"), "the refused time is not promised")
        XCTAssertEqual(service.nextScheduledAt, system.next)

        system.refusedTime = nil
        await service.reconcile()
        XCTAssertNil(service.lastError)
        XCTAssertEqual(service.nextScheduledAt, testDate("2026-11-07T10:30:00Z"))
        XCTAssertEqual(service.nextScheduledAt, system.next)
    }

    func testARefusedChangeOfTheOnlyTimeIsToldAndTheNextTryBringsIt() async {
        let (system, service) = await refusing()
        system.refusedTime = "21:00"
        service.prefs.setTime(prefs.allTimes[0].id, hour: 21, minute: 0)
        await service.reconcile()
        XCTAssertNotNil(service.lastError)
        XCTAssertNotEqual(service.nextScheduledAt, testDate("2026-11-07T21:00:00Z"), "the refused time is not promised")

        system.refusedTime = nil
        await service.reconcile()
        XCTAssertNil(service.lastError)
        XCTAssertEqual(service.nextScheduledAt, testDate("2026-11-07T21:00:00Z"))
        XCTAssertEqual(service.nextScheduledAt, system.next)
    }

    func testRemindersOfADeletedStackGoOnForAllWords() async throws {
        let other = harness.makeStack(name: "Travel", isDefault: false)
        harness.makeCard(word: "ticket", stack: other)
        try harness.save()
        await change { $0.stackID = other.id }
        XCTAssertEqual(Set(harness.notifications.pending.values.map(\.scopeID)), [other.id])
        let old = Set(harness.notifications.pending.keys)

        XCTAssertNoThrow(try harness.library.deleteStack(other, mode: .deleteCards).get())
        await harness.reminders.reconcile()
        XCTAssertNil(prefs.stackID)
        XCTAssertEqual(scheduled(), ["20:00"])
        XCTAssertEqual(Set(harness.notifications.pending.values.map(\.scopeID)), [nil])
        XCTAssertTrue(old.isDisjoint(with: harness.notifications.pending.keys), "none of them opens the deleted stack")
    }
}
