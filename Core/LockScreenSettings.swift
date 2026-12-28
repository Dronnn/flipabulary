import Foundation

/// Where the words of the Lock Screen come from. A deleted stack or set stays chosen: the learner is told
/// instead of seeing other words.
enum LockScreenSource: Hashable, Sendable {
    case all
    case stack(UUID)
    case wordSet(UUID)
}

extension LockScreenSource: Codable {
    /// "all", "stack:<id>" or "set:<id>", also the identifier in Edit Widget.
    var text: String {
        switch self {
        case .all: "all"
        case .stack(let id): "stack:\(id.uuidString)"
        case .wordSet(let id): "set:\(id.uuidString)"
        }
    }

    init?(text: String) {
        let parts = text.split(separator: ":")
        switch (parts.first, parts.last.flatMap { UUID(uuidString: String($0)) }) {
        case ("all", _): self = .all
        case ("stack", let id?): self = .stack(id)
        case ("set", let id?): self = .wordSet(id)
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let source = Self(text: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown source")
        }
        self = source
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

enum LockScreenWords: String, Codable, CaseIterable, Sendable {
    case unlearned, due, all

    var title: String {
        switch self {
        case .unlearned: "Not learned yet"
        case .due: "Due now"
        case .all: "All words"
        }
    }
}

enum LockScreenOrder: String, Codable, CaseIterable, Sendable {
    case shuffled, inOrder

    var title: String {
        switch self {
        case .shuffled: "Shuffled"
        case .inOrder: "In order"
        }
    }
}

enum LockScreenInterval: String, Codable, CaseIterable, Sendable {
    case quarter, halfHour, hour, threeHours, day, never

    /// Nil for the ones without minutes.
    var seconds: Int? {
        switch self {
        case .quarter: 900
        case .halfHour: 1_800
        case .hour: 3_600
        case .threeHours: 10_800
        case .day, .never: nil
        }
    }

    var title: String {
        switch self {
        case .quarter: "Every 15 minutes"
        case .halfHour: "Every 30 minutes"
        case .hour: "Every hour"
        case .threeHours: "Every 3 hours"
        case .day: "Once a day"
        case .never: "Never"
        }
    }
}

/// The word under the clock or the line above it.
struct LockWordSettings: Codable, Equatable, Hashable, Sendable {
    var source = LockScreenSource.all
    var words = LockScreenWords.unlearned
    var order = LockScreenOrder.shuffled
    var interval = LockScreenInterval.halfHour
    /// The word that stays when the interval is `never`.
    var cardID: UUID?
    var count = 1
    var translationFirst = false
    var showsTranslation = true
    var showsTranscription = false

    /// A word that never changes stands alone.
    var shownCount: Int { interval == .never ? 1 : count }
}

extension LockWordSettings {
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.source, into: &source)
        saved.read(.words, into: &words)
        saved.read(.order, into: &order)
        saved.read(.interval, into: &interval)
        saved.read(.cardID, into: &cardID)
        saved.read(.count, into: &count)
        count = min(max(count, 1), 2)
        saved.read(.translationFirst, into: &translationFirst)
        saved.read(.showsTranslation, into: &showsTranslation)
        saved.read(.showsTranscription, into: &showsTranscription)
    }
}

enum LiveWordsTranslation: String, Codable, CaseIterable, Sendable {
    case byTap, shown, off

    var title: String {
        switch self {
        case .byTap: "After a tap"
        case .shown: "Always"
        case .off: "Off"
        }
    }
}

enum LiveWordsColor: String, Codable, CaseIterable, Sendable {
    case cream, mint, blue, sand, lavender

    var title: String {
        switch self {
        case .cream: "Cream"
        case .mint: "Mint"
        case .blue: "Blue"
        case .sand: "Sand"
        case .lavender: "Lavender"
        }
    }
}

struct LiveWordsSchedule: Codable, Equatable, Hashable, Sendable {
    var isOn = false
    /// As in `Calendar`: 1 is Sunday.
    var weekdays: Set<Int> = [2, 3, 4, 5, 6]
    var hour = 9
    var minute = 0
}

extension LiveWordsSchedule {
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.isOn, into: &isOn)
        saved.read(.weekdays, into: &weekdays)
        saved.read(.hour, into: &hour)
        saved.read(.minute, into: &minute)
    }

    /// The next days it starts on, never the moment that has already passed.
    func starts(after now: Date, count: Int, calendar: Calendar) -> [Date] {
        guard isOn, !weekdays.isEmpty else { return [] }
        let today = calendar.startOfDay(for: now)
        return (0..<(7 * count + 7)).lazy
            .compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .filter { weekdays.contains(calendar.component(.weekday, from: $0)) }
            .compactMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
            .filter { $0 > now }
            .prefix(count)
            .map { $0 }
    }
}

/// The large card with the button "Next".
struct LiveWordsSettings: Codable, Equatable, Hashable, Sendable {
    static let hourRange = 1...8

    var source = LockScreenSource.all
    var words = LockScreenWords.unlearned
    var order = LockScreenOrder.shuffled
    var count = 1
    var translationFirst = false
    var translation = LiveWordsTranslation.byTap
    var showsTranscription = false
    var color = LiveWordsColor.cream
    /// iOS keeps it up for eight hours at most.
    var hours = 8
    var schedule = LiveWordsSchedule()
}

extension LiveWordsSettings {
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.source, into: &source)
        saved.read(.words, into: &words)
        saved.read(.order, into: &order)
        saved.read(.count, into: &count)
        count = min(max(count, 1), 4)
        saved.read(.translationFirst, into: &translationFirst)
        saved.read(.translation, into: &translation)
        saved.read(.showsTranscription, into: &showsTranscription)
        saved.read(.color, into: &color)
        saved.read(.hours, into: &hours)
        hours = min(max(hours, Self.hourRange.lowerBound), Self.hourRange.upperBound)
        saved.read(.schedule, into: &schedule)
    }
}

struct LockScreenSettings: Codable, Equatable, Hashable, Sendable {
    var underClock = LockWordSettings()
    var aboveClock = LockWordSettings()
    var dueSource = LockScreenSource.all
    var live = LiveWordsSettings()

    /// After a merge the words live on in the new stack.
    mutating func replaceStacks(_ old: Set<UUID>, with new: UUID) {
        func replace(_ source: inout LockScreenSource) {
            if case .stack(let id) = source, old.contains(id) { source = .stack(new) }
        }
        replace(&underClock.source)
        replace(&aboveClock.source)
        replace(&dueSource)
        replace(&live.source)
    }

    /// A merge keeps one of two equal words.
    mutating func replaceCards(_ map: [UUID: UUID]) {
        underClock.cardID = underClock.cardID.map { map[$0] ?? $0 }
        aboveClock.cardID = aboveClock.cardID.map { map[$0] ?? $0 }
    }
}

extension LockScreenSettings {
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.underClock, into: &underClock)
        saved.read(.aboveClock, into: &aboveClock)
        saved.read(.dueSource, into: &dueSource)
        saved.read(.live, into: &live)
    }
}
