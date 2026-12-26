import Foundation

enum ReminderAuthorization: String, Sendable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral
    case unknown

    var allowsScheduling: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .notDetermined: "Not requested"
        case .denied: "Notifications are off in system settings"
        case .authorized: "Allowed"
        case .provisional: "Quiet delivery allowed"
        case .ephemeral: "Temporary delivery allowed"
        case .unknown: "Status unavailable"
        }
    }
}

/// What waits, or will wait, in a stack.
struct ReminderStackWork: Sendable {
    var id = UUID()
    var hasNewWords: Bool
    var newPerDay: Int
    /// New words already taken today.
    var takenToday = 0
    /// When its first word comes back; in the past when words wait already.
    var nextDueAt: Date?
}

struct ReminderRequest: Equatable, Sendable {
    var identifier: String
    var fireDate: Date
    var scopeID: UUID?
    var isTest: Bool = false
    var soundEnabled: Bool

    static let identifierPrefix = "flipabulary.reminder."
    static let testIdentifier = "flipabulary.reminder.test"
}

enum ReminderScheduler {
    static let horizonDays = 7
    /// iOS keeps 64 waiting notifications of an app. The test reminder needs one of them.
    static let mostRequests = 60

    static func desiredRequests(
        preferences: ReminderPreferences,
        authorization: ReminderAuthorization,
        work: [ReminderStackWork],
        now: Date,
        calendar: Calendar = .current
    ) -> [ReminderRequest] {
        guard preferences.enabled, authorization.allowsScheduling else { return [] }

        let scopeKey = work.first { $0.id == preferences.stackID }?.id.uuidString ?? "all"
        let todayKey = CalendarTools.dayKey(for: now, calendar: calendar)
        let horizon = calendar.date(byAdding: .day, value: horizonDays, to: now) ?? now.addingTimeInterval(Double(horizonDays) * 86_400)
        var requests: [ReminderRequest] = []
        for time in preferences.allTimes {
            // Through the same weekday next week: a once-a-week reminder must not wait for the next app launch.
            for offset in 0...horizonDays {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                let dayKey = CalendarTools.dayKey(for: day, calendar: calendar)
                guard let fireDate = CalendarTools.date(
                    onDayContaining: day, hour: time.hour, minute: time.minute, calendar: calendar
                ), fireDate > now, fireDate <= horizon,
                    // Two equal times give one reminder.
                    !requests.contains(where: { $0.fireDate == fireDate }),
                    preferences.weekdays.contains(calendar.component(.weekday, from: fireDate)),
                    hasWork(scopeID: preferences.stackID, at: fireDate, isToday: dayKey == todayKey, work: work)
                else { continue }
                requests.append(
                    ReminderRequest(
                        identifier: "\(ReminderRequest.identifierPrefix)\(scopeKey).\(time.id.uuidString).\(dayKey)",
                        fireDate: fireDate,
                        scopeID: preferences.stackID,
                        soundEnabled: preferences.soundEnabled
                    )
                )
            }
        }
        return Array(requests.sorted { $0.fireDate < $1.fireDate }.prefix(mostRequests))
    }

    static func hasWork(scopeID: UUID?, at date: Date, isToday: Bool, work: [ReminderStackWork]) -> Bool {
        work.contains { stack in
            guard scopeID == nil || stack.id == scopeID else { return false }
            if let due = stack.nextDueAt, due <= date { return true }
            return stack.hasNewWords && stack.newPerDay > (isToday ? stack.takenToday : 0)
        }
    }
}
