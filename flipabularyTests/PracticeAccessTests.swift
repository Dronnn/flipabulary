import XCTest
@testable import flipabulary

/// The rules. Buying itself is covered by PurchaseFlowTests.
@MainActor
final class PracticeAccessTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "PracticeAccessTests"
    private let clock = MutableClock(now: testDate("2026-12-22T10:00:00Z"))
    private var zone = "UTC"
    private let store = PreviewPracticeStore()

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func access() -> PracticeAccess {
        PracticeAccess(store: store, defaults: defaults, clock: clock, calendar: { testCalendar(timeZone: self.zone) })
    }

    private func canStart(_ access: PracticeAccess, _ date: String) async -> Bool {
        clock.now = testDate(date)
        return await access.canStart()
    }

    func testThreeDaysOfUseWithBreaksOfWeeks() async {
        var access = access()
        XCTAssertEqual(access.freeDays, .ready(left: 3))
        XCTAssertEqual(access.freeDaysText, "3 days free")
        // Opening the setup costs nothing.
        var free = await canStart(access, "2026-12-22T10:00:00Z")
        XCTAssertTrue(free)
        XCTAssertEqual(access.freeDays, .ready(left: 3))
        access.practiceBegan()
        access.practiceBegan()
        XCTAssertEqual(access.freeDays, .today(left: 2), "the same day counts once")

        clock.now = testDate("2027-01-10T10:00:00Z")
        XCTAssertEqual(access.freeDays, .ready(left: 2))
        access.practiceBegan()
        XCTAssertEqual(access.freeDaysText, "Free today, 1 more day left")

        access = self.access()
        XCTAssertEqual(access.freeDays, .today(left: 1), "kept after a restart")
        clock.now = testDate("2027-03-01T10:00:00Z")
        XCTAssertEqual(access.freeDaysText, "1 free day left")
        access.practiceBegan()
        XCTAssertEqual(access.freeDaysText, "Free today, the last day")
        free = await canStart(access, "2027-03-01T23:59:00Z")
        XCTAssertTrue(free, "unlimited on a free day")
        free = await canStart(access, "2027-03-02T00:00:00Z")
        XCTAssertFalse(free)
        XCTAssertEqual(access.freeDays, .over)
        XCTAssertNil(access.badge)
        access.practiceBegan()
        XCTAssertEqual(access.days.used, ["2026-12-22", "2027-01-10", "2027-03-01"])
    }

    func testAChangedClockTakesNoUsedDayAway() async {
        let access = access()
        for day in ["2026-12-22", "2026-12-23", "2026-12-24"] {
            clock.now = testDate(day + "T10:00:00Z")
            access.practiceBegan()
        }
        var free = await canStart(access, "2026-12-22T20:00:00Z")
        XCTAssertTrue(free, "back to a day in the list")
        free = await canStart(access, "2026-12-21T20:00:00Z")
        XCTAssertFalse(free)
        // Late in the evening it is the next day in Tokyo.
        free = await canStart(access, "2026-12-24T20:00:00Z")
        XCTAssertTrue(free)
        zone = "Asia/Tokyo"
        free = await canStart(access, "2026-12-24T20:00:00Z")
        XCTAssertFalse(free)
    }

    func testAPurchaseUsesNoDaysAndEndsWithTheSubscription() async {
        store.tariffs = [.month]
        let access = access()
        await access.refresh()
        access.practiceBegan()
        XCTAssertEqual(access.days.used, [])
        XCTAssertNil(access.freeDaysText)
        for day in 1...3 {
            store.tariffs = []
            await access.refresh()
            clock.now = testDate("2027-01-0\(day)T10:00:00Z")
            access.practiceBegan()
        }
        store.tariffs = [.month]
        var allowed = await canStart(access, "2027-02-01T10:00:00Z")
        XCTAssertTrue(allowed)
        store.tariffs = []
        allowed = await canStart(access, "2027-03-01T10:00:00Z")
        XCTAssertFalse(allowed, "it ended while the app was open")
    }

    func testTheFirstSavedAnswerUsesTheDay() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack()
        let cards = ["one", "two"].map { harness.makeCard(word: $0, translation: $0 + "!", stack: stack) }
        try harness.save()
        let practice = PracticeService(modelContext: harness.context, clock: harness.clock, seedProvider: { 1 })
        var count = 0
        practice.onBegin = { count += 1 }
        let run = try XCTUnwrap(practice.start(wordIDs: cards.map(\.id), modes: [.typing], count: 2))
        XCTAssertEqual(count, 0)
        struct Failure: Error {}
        practice.saveOverride = { throw Failure() }
        let question = try XCTUnwrap(run.current)
        _ = run.record(.right, for: question.wordIDs[0], in: question.id)
        XCTAssertEqual(count, 0, "nothing was saved")
        practice.saveOverride = nil
        XCTAssertEqual(run.record(.right, for: question.wordIDs[0], in: question.id), .saved)
        run.next()
        let second = try XCTUnwrap(run.current)
        XCTAssertEqual(run.record(.right, for: second.wordIDs[0], in: second.id), .saved)
        XCTAssertEqual(count, 1)
    }

    /// Who wants to buy it forever may, also while the subscription runs.
    func testASubscriberBuysForever() async throws {
        store.tariffs = [.month]
        store.outcome = .bought
        let access = access()
        var outcome = try await access.purchase(.year, besideSubscription: false)
        XCTAssertEqual(outcome, .bought)
        XCTAssertEqual(access.owned, [.month], "without knowing it nothing is bought twice")
        XCTAssertFalse(access.isForever)
        outcome = try await access.purchase(.forever, besideSubscription: true)
        XCTAssertEqual(outcome, .bought)
        XCTAssertEqual(access.owned, [.month, .forever])
        XCTAssertTrue(access.isForever && access.hasSubscription)
        store.tariffs = [.month, .forever]
        store.outcome = .cancelled
        outcome = try await access.purchase(.forever, besideSubscription: true)
        XCTAssertEqual(outcome, .bought, "once is enough")
    }

    func testForeverWaitsForApprovalBesideASubscription() async throws {
        store.tariffs = [.month]
        store.outcome = .pending
        let access = access()
        let outcome = try await access.purchase(.forever, besideSubscription: true)
        XCTAssertEqual(outcome, .pending)
        await access.refresh()
        XCTAssertTrue(access.isPending, "the subscription is not what is waited for")
        store.tariffs = [.month, .forever]
        await access.refresh()
        XCTAssertFalse(access.isPending)
    }

    func testBuyingWaitingAndRestoring() async throws {
        let access = access()
        store.outcome = .pending
        var outcome = try await access.purchase(.year)
        XCTAssertEqual(outcome, .pending)
        XCTAssertTrue(access.isPending)
        XCTAssertFalse(access.isUnlocked)
        // Approved: heard of by the next reading.
        store.tariffs = [.year]
        await access.refresh()
        XCTAssertFalse(access.isPending)
        XCTAssertTrue(access.isUnlocked)
        // Another window still shows the offers: nothing is bought twice.
        store.outcome = .cancelled
        outcome = try await access.purchase(.forever)
        XCTAssertEqual(outcome, .bought)
        XCTAssertEqual(access.owned, [.year])

        store.tariffs = []
        await access.refresh()
        var isFound = try await access.restore()
        XCTAssertEqual(isFound, false)
        store.restorable = [.forever]
        isFound = try await access.restore()
        XCTAssertEqual(isFound, true)
        XCTAssertFalse(access.isPurchasing)
    }

    /// A payment sheet that stays open until the test closes it.
    private final class SlowStore: PracticePurchasing {
        private(set) var requests: [PracticeTariff] = []
        private var sheet: CheckedContinuation<PracticePurchaseOutcome, Never>?
        var isOpen: Bool { sheet != nil }

        func close(_ outcome: PracticePurchaseOutcome) {
            sheet?.resume(returning: outcome)
            sheet = nil
        }

        func purchase(_ tariff: PracticeTariff) async throws -> PracticePurchaseOutcome {
            requests.append(tariff)
            guard sheet == nil else { return .cancelled }
            return await withCheckedContinuation { sheet = $0 }
        }

        func offers() async throws -> [PracticeOffer] { [] }
        func restore() async throws -> Bool { true }
        func owned() async -> Set<PracticeTariff> { [] }
        func observe(_ onChange: @escaping @MainActor () async -> Void) {}
    }

    func testTwoWindowsDoNotBuyAtTheSameTime() async throws {
        let store = SlowStore()
        let access = PracticeAccess(store: store, defaults: defaults, clock: clock, calendar: { testCalendar() })
        func buyInAWindow(_ tariff: PracticeTariff) async -> Task<PracticePurchaseOutcome?, Error> {
            let purchase = Task { try await access.purchase(tariff) }
            for _ in 0..<1_000 where !store.isOpen { await Task.yield() }
            XCTAssertTrue(store.isOpen, "the sheet of \(tariff)")
            return purchase
        }
        let first = await buyInAWindow(.year)
        XCTAssertTrue(access.isPurchasing)
        let second = try await access.purchase(.forever)
        XCTAssertNil(second)
        let restored = try await access.restore()
        XCTAssertNil(restored)
        XCTAssertEqual(store.requests, [.year], "one purchase reaches the store")
        XCTAssertTrue(access.isPurchasing, "the refused one does not open the way")

        store.close(.cancelled)
        var outcome = try await first.value
        XCTAssertEqual(outcome, .cancelled)
        XCTAssertFalse(access.isPurchasing || access.isUnlocked)
        let third = await buyInAWindow(.forever)
        store.close(.bought)
        outcome = try await third.value
        XCTAssertEqual(outcome, .bought)
        XCTAssertEqual(store.requests, [.year, .forever])
        XCTAssertEqual(access.owned, [.forever])
    }

    /// The App Store can answer "nothing" for a moment after a purchase.
    func testPaidStaysOpenWhileTheStoreIsLate() async throws {
        let access = access()
        let outcome = try await access.purchase(.year)
        XCTAssertEqual(outcome, .bought)
        store.tariffs = []
        await access.refresh()
        XCTAssertTrue(access.isUnlocked)
        clock.advance(by: 61)
        await access.refresh()
        XCTAssertFalse(access.isUnlocked, "then its word counts")
    }

    func testSaving() {
        XCTAssertEqual(PracticeOffer.saving(price: 13.99, months: 12, monthPrice: 1.99), 0.41)
        XCTAssertEqual(PracticeOffer.saving(price: 4.99, months: 3, monthPrice: 1.99), 0.16)
        XCTAssertEqual(PracticeOffer.saving(price: 7.99, months: 6, monthPrice: 1.99), 0.33)
        XCTAssertNil(PracticeOffer.saving(price: 24, months: 12, monthPrice: 1.99))
        XCTAssertNil(PracticeOffer.saving(price: 1.99, months: 1, monthPrice: 1.99))
    }
}
