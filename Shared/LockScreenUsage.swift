import Foundation

/// On how many days the learner used the words on the Lock Screen: a tap on them, or "Next".
struct LockScreenUsage: Codable, Equatable, Sendable {
    private(set) var since: Date?
    /// As in the calendar of the place, like 2027-01-31: a flight does not make two days of one.
    private(set) var lastDay: String?
    private(set) var days = 0

    private static let key = "flipabulary.lockScreen.usage"

    mutating func record(_ date: Date, calendar: Calendar) {
        let day = CalendarDay.key(for: date, calendar: calendar)
        guard lastDay.map({ $0 < day }) ?? true else { return }
        since = since ?? date
        lastDay = day
        days += 1
    }

    static func load(_ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) -> LockScreenUsage {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    static func recordNow(_ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) {
        var usage = load(defaults)
        let before = usage
        usage.record(Date(), calendar: .current)
        if usage != before { defaults?.set(try? JSONEncoder().encode(usage), forKey: key) }
    }
}
