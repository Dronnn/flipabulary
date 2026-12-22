import Foundation

enum DurationFormatting {
    static func short(_ seconds: Double) -> String {
        let safe = max(0, seconds)
        return format(safe > 0 && safe < 1 ? 1 : safe, units: [.hour, .minute, .second], count: 2)
    }

    /// A learning step: days, hours or minutes, whichever divides the interval exactly ("1 d", "4 h", "10 min").
    static func step(_ interval: TimeInterval) -> String {
        if interval >= 86_400, interval.truncatingRemainder(dividingBy: 86_400) == 0 {
            return format(interval, units: [.day], count: 1)
        }
        if interval >= 3_600, interval.truncatingRemainder(dividingBy: 3_600) == 0 {
            return format(interval, units: [.hour], count: 1)
        }
        return format(TimeInterval(max(1, Int(interval / 60)) * 60), units: [.minute], count: 1)
    }

    /// Abbreviated units in the in-app language.
    private static func format(_ seconds: TimeInterval, units: NSCalendar.Unit, count: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = L10n.locale
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropAll
        formatter.allowedUnits = units
        formatter.maximumUnitCount = count
        return formatter.string(from: seconds) ?? ""
    }
}

/// Practice apart from reviews. Only the first answer to a word counts, a repeat after a mistake does not;
/// the time is that of all answers.
struct PracticeStatistics: Sendable, Equatable {
    struct Mode: Identifiable, Sendable, Equatable {
        let mode: PracticeMode
        var answers = 0
        var right = 0

        var id: PracticeMode { mode }
        var accuracy: Double { answers > 0 ? Double(right) / Double(answers) : 0 }
    }

    private(set) var answers = 0
    private(set) var right = 0
    private(set) var seconds: Double = 0
    private var byMode: [PracticeMode: Mode] = [:]

    var mistakes: Int { answers - right }
    var accuracy: Double { answers > 0 ? Double(right) / Double(answers) : 0 }
    var modes: [Mode] { PracticeMode.allCases.compactMap { byMode[$0] } }

    mutating func add(_ answer: PracticeAnswer) {
        seconds += answer.seconds
        guard !answer.isRepeat else { return }
        let isRight = answer.result.countsAsRight
        answers += 1
        right += isRight ? 1 : 0
        // A mode of a newer version counts in the sum only.
        guard let mode = answer.mode else { return }
        byMode[mode, default: Mode(mode: mode)].answers += 1
        byMode[mode, default: Mode(mode: mode)].right += isRight ? 1 : 0
    }
}

struct PracticeHistoryItem: Identifiable, Sendable {
    var id: UUID
    var date: Date
    var mode: PracticeMode?
    var result: PracticeResult
    var isRepeat: Bool
}

struct WordReviewHistoryItem: Identifiable, Sendable {
    var id: UUID
    var date: Date
    var grade: ReviewGrade
    var frontSeconds: Double
    var backSeconds: Double
}

struct WordStatistics: Sendable {
    var cardID: UUID
    var word: String
    var translation: String
    var lifecycle: CardLifecycle
    var repeatCount: Int
    var threshold: Int
    var totalGrades: Int
    var timedGrades: Int
    var goodCount: Int
    var againCount: Int
    var frontSeconds: Double
    var backSeconds: Double
    var lastReviewedAt: Date?
    var nextDueAt: Date?
    var isFullyMastered: Bool
    var isDifficult: Bool
    var history: [WordReviewHistoryItem]
    var practice = PracticeStatistics()
    var ladder = RepeatLadder()

    var totalSeconds: Double { frontSeconds + backSeconds }
    var averageSeconds: Double {
        timedGrades > 0 ? totalSeconds / Double(timedGrades) : 0
    }
    var accuracy: Double {
        totalGrades > 0 ? Double(goodCount) / Double(totalGrades) : 0
    }
}

struct DayStatistics: Identifiable, Sendable {
    var date: Date
    var dayKey: String
    var good = 0
    var again = 0
    var reviewSeconds: Double = 0
    var appSeconds: Double = 0
    var practiceSeconds: Double = 0
    /// Learned words at the end of the day.
    var learned = 0

    var id: String { dayKey }
    var reviews: Int { good + again }
}

struct StackStatistics: Identifiable, Sendable {
    var id: UUID
    var name: String
    var saved: Int
    var learned: Int
    var mastered: Int
    var reviews: Int
    var good: Int
    var again: Int
    var reviewSeconds: Double
    var frontSeconds: Double
    var backSeconds: Double
    var activeSessionSeconds: Double
    var lastReviewedAt: Date?

    var accuracy: Double {
        reviews > 0 ? Double(good) / Double(reviews) : 0
    }
}

struct LibraryStatistics: Sendable {
    var days: [DayStatistics]
    var stacks: [StackStatistics]
    var totalAppSeconds: Double
    var totalReviewSeconds: Double
    var totalReviews: Int
    var totalGood: Int
    var totalAgain: Int
    var saved: Int
    var learned: Int
    var mastered: Int
    var practice = PracticeStatistics()

    var accuracy: Double {
        totalReviews > 0 ? Double(totalGood) / Double(totalReviews) : 0
    }
}
