import Foundation

struct AppUsageInterval: Sendable, Equatable {
    var start: Date
    var end: Date

    var seconds: Double {
        max(0, end.timeIntervalSince(start))
    }
}

enum AppUsageDaySplitter {
    static func split(
        from start: Date,
        to end: Date,
        calendar: Calendar
    ) -> [(dayKey: String, seconds: Double)] {
        guard end > start else { return [] }
        var totals: [String: Double] = [:]
        var cursor = start
        while cursor < end {
            let segmentEnd = min(end, CalendarTools.nextMidnight(after: cursor, calendar: calendar))
            let key = CalendarTools.dayKey(for: cursor, calendar: calendar)
            totals[key, default: 0] += segmentEnd.timeIntervalSince(cursor)
            cursor = segmentEnd
        }
        return totals
            .map { (dayKey: $0.key, seconds: $0.value) }
            .sorted { $0.dayKey < $1.dayKey }
    }
}

@MainActor
final class AppUsageTracker {
    private let clock: DateProviding
    private(set) var startedAt: Date?

    init(clock: DateProviding = SystemClock()) {
        self.clock = clock
    }

    func start() {
        startedAt = startedAt ?? clock.now
    }

    func stop() -> AppUsageInterval? {
        defer { startedAt = nil }
        return liveInterval()
    }

    func liveInterval(now: Date? = nil) -> AppUsageInterval? {
        let now = now ?? clock.now
        return startedAt.flatMap { $0 < now ? AppUsageInterval(start: $0, end: now) : nil }
    }
}
