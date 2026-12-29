import Foundation
import Observation

/// Who may practise: three free days of use, then a purchase. A running practice is never stopped.
@MainActor
@Observable
final class PracticeAccess {
    let store: PracticePurchasing
    private(set) var owned: Set<PracticeTariff> = []
    private(set) var days: PracticeFreeDays
    /// Shared by all windows: two of them must not buy at the same time.
    private(set) var isPurchasing = false
    /// Waits for the approval of a parent.
    private var pending: PracticeTariff?
    var isPending: Bool { pending != nil }
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var bought: (tariff: PracticeTariff, date: Date)?

    private let defaults: UserDefaults
    private let clock: DateProviding
    private let calendar: () -> Calendar
    private static let daysKey = "flipabulary.practice.freeDays.v1"

    init(
        store: PracticePurchasing,
        defaults: UserDefaults = .standard,
        clock: DateProviding = SystemClock(),
        calendar: @escaping () -> Calendar,
        reset: Bool = false
    ) {
        self.store = store
        self.defaults = defaults
        self.clock = clock
        self.calendar = calendar
        if reset { defaults.removeObject(forKey: Self.daysKey) }
        days = PracticeFreeDays(used: defaults.stringArray(forKey: Self.daysKey) ?? [])
        if DebugLaunch.has("-DebugPracticeDaysOver") {
            days = PracticeFreeDays(used: ["2000-01-01", "2000-01-02", "2000-01-03"])
        }
        store.observe { [weak self] in await self?.refresh() }
        Task { await refresh() }
    }

    var isUnlocked: Bool { !owned.isEmpty }
    /// The free days are over and nothing is bought.
    var isLocked: Bool { !isUnlocked && freeDays == .over }
    var isForever: Bool { owned.contains(.forever) }
    var hasSubscription: Bool { owned.contains { $0.months != nil } }
    var freeDays: PracticeFreeDays.Status { days.status(on: today) }
    private var today: String { CalendarTools.dayKey(for: clock.now, calendar: calendar()) }

    /// One reading after the other: an older answer must not replace a newer one.
    func refresh() async {
        let last = reading
        let next = Task {
            await last?.value
            var now = await store.owned()
            // The App Store can need a moment to list what was just paid for.
            if let bought, 0..<60 ~= clock.now.timeIntervalSince(bought.date) { now.insert(bought.tariff) }
            if now != owned { owned = now }
            if let pending, owned.contains(pending) { self.pending = nil }
        }
        reading = next
        await next.value
    }

    /// Read again every time: a subscription can begin or end while the app stays open.
    func canStart() async -> Bool {
        await refresh()
        return isUnlocked || freeDays != .over
    }

    /// Nil while another window is buying.
    /// - Parameter besideSubscription: the learner has a subscription and knows it; without this nothing is bought twice.
    func purchase(_ tariff: PracticeTariff, besideSubscription: Bool = false) async throws -> PracticePurchaseOutcome? {
        guard !isPurchasing else { return nil }
        isPurchasing = true
        defer { isPurchasing = false }
        await refresh()
        guard besideSubscription ? !isForever : !isUnlocked else { return .bought }
        let outcome = try await store.purchase(tariff)
        // Paid is open at once, whatever the next reading says.
        if outcome == .bought {
            bought = (tariff, clock.now)
            owned.insert(tariff)
        }
        pending = outcome == .pending ? tariff : nil
        return outcome
    }

    /// False when nothing was found, nil when the learner closed the sign-in.
    func restore() async throws -> Bool? {
        guard !isPurchasing else { return nil }
        isPurchasing = true
        defer { isPurchasing = false }
        guard try await store.restore() else { return nil }
        await refresh()
        return isUnlocked
    }

    /// The first answer of a practice uses its day.
    func practiceBegan() {
        guard !isUnlocked, case .ready = freeDays else { return }
        days.use(today)
        defaults.set(days.used, forKey: Self.daysKey)
    }

    // MARK: Texts

    /// One line for the setup and the settings. Nil after a purchase.
    var freeDaysText: String? {
        guard !isUnlocked else { return nil }
        return switch freeDays {
        case .today(left: 0): "Free today, the last day"
        case .today(left: 1): "Free today, 1 more day left"
        case .today: "Free today, 2 more days left"
        case .ready(left: 1): "1 free day left"
        case .ready(left: 2): "2 free days left"
        case .ready: "3 days free"
        case .over: "The free days are over"
        }
    }

    /// For the row on the Words screen; nothing when the days are over.
    var badge: String? {
        guard !isUnlocked else { return nil }
        return switch freeDays {
        case .today: "Free today"
        case .ready: freeDaysText
        case .over: nil
        }
    }
}
