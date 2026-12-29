import Foundation

protocol DateProviding: Sendable {
    var now: Date { get }
}

struct SystemClock: DateProviding {
    var now: Date { Date() }
}

enum CalendarTools {
    static func dayKey(for date: Date, calendar: Calendar) -> String {
        CalendarDay.key(for: date, calendar: calendar)
    }

    static func nextMidnight(after date: Date, calendar: Calendar) -> Date {
        CalendarDay.end(of: date, calendar: calendar)
    }

    static func date(
        onDayContaining date: Date,
        hour: Int,
        minute: Int,
        calendar: Calendar
    ) -> Date? {
        let start = calendar.startOfDay(for: date)
        let components = DateComponents(hour: hour, minute: minute)
        return calendar.nextDate(
            after: start.addingTimeInterval(-1),
            matching: components,
            matchingPolicy: .nextTimePreservingSmallerComponents,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}
