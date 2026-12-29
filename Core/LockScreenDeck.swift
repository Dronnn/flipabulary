import Foundation

/// The words of a source in the order the Lock Screen goes through them.
struct LockScreenDeck {
    /// Which words are shown: the round and the place in it.
    struct Place: Codable, Hashable, Sendable {
        var round = 0
        var start = 0
    }

    private let base: [WidgetCardSnapshot]
    /// None of the chosen words exist, others stand in for them.
    let isReplacement: Bool
    private let order: LockScreenOrder
    /// Never the same word twice running where two rounds meet. Only on the watch: on the phone a running
    /// Live Activity has its place in the order without this.
    private let joinsRounds: Bool
    private var known: (round: Int, cards: [WidgetCardSnapshot])?

    var total: Int { base.count }

    /// Nil when the source was deleted.
    init?(
        snapshot: WidgetSnapshot, source: LockScreenSource,
        words: LockScreenWords = .all, order: LockScreenOrder = .inOrder, at date: Date, joinsRounds: Bool = false
    ) {
        guard let cards = snapshot.cards(of: source) else { return nil }
        (base, isReplacement) = Self.pick(words, from: cards, at: date)
        (self.order, self.joinsRounds) = (order, joinsRounds)
    }

    init(_ cards: [WidgetCardSnapshot], order: LockScreenOrder, joinsRounds: Bool = false) {
        (base, isReplacement, self.order, self.joinsRounds) = (cards, false, order, joinsRounds)
    }

    /// An empty choice falls back to the next best words: an empty Lock Screen helps nobody.
    private static func pick(_ words: LockScreenWords, from cards: [WidgetCardSnapshot], at date: Date) -> ([WidgetCardSnapshot], Bool) {
        switch words {
        case .all:
            return (cards, false)
        case .unlearned:
            let unlearned = cards.filter { $0.lifecycle != "learned" }
            return unlearned.isEmpty ? (cards, true) : (unlearned, false)
        case .due:
            let due = cards.filter { $0.dueAt.map { $0 <= date } ?? false }
            if !due.isEmpty { return (due, false) }
            let next = cards.filter { $0.dueAt != nil }.sorted { $0.comes(before: $1) }.prefix(10)
            return (next.isEmpty ? pick(.unlearned, from: cards, at: date).0 : Array(next), true)
        }
    }

    /// Every round is shuffled anew, but always the same way for the same words.
    private mutating func cards(inRound round: Int) -> [WidgetCardSnapshot] {
        guard order == .shuffled, !joinsRounds || base.count > 2 else { return base }
        if let known, known.round == round { return known.cards }
        let keyed: [(key: UInt64, card: WidgetCardSnapshot)] = base.map { (Self.key($0.id, round: round), $0) }
        var cards = keyed.sorted { $0.key < $1.key }.map(\.card)
        if joinsRounds {
            let last = base.max { Self.key($0.id, round: round - 1) < Self.key($1.id, round: round - 1) }
            if cards[0].id == last?.id { cards.swapAt(0, 1) }
        }
        known = (round, cards)
        return cards
    }

    /// FNV-1a: `Hasher` gives other values after every launch.
    private static func key(_ id: UUID, round: Int) -> UInt64 {
        var value: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ byte: UInt8) { value = (value ^ UInt64(byte)) &* 0x100_0000_01b3 }
        withUnsafeBytes(of: id.uuid) { $0.forEach(mix) }
        withUnsafeBytes(of: Int64(round).littleEndian) { $0.forEach(mix) }
        return value
    }

    mutating func cards(at place: Place, count: Int) -> [WidgetCardSnapshot] {
        Array(cards(inRound: place.round).dropFirst(place.start).prefix(count))
    }

    /// The place of the n-th change.
    func place(ofTurn turn: Int, count: Int) -> Place {
        let pages = max(1, (total + count - 1) / count)
        let round = Int((Double(turn) / Double(pages)).rounded(.down))
        return Place(round: round, start: (turn - round * pages) * count)
    }

    /// What follows the word shown last. The library may have changed since: the word is looked up, not counted.
    mutating func place(after last: UUID?, at place: Place, count: Int) -> Place {
        let cards = cards(inRound: place.round)
        let next = cards.firstIndex { $0.id == last }.map { $0 + 1 } ?? (last == nil ? place.start : place.start + count)
        if next < cards.count { return Place(round: place.round, start: next) }
        // A round that begins with the word just shown goes on with its second one: "Next" would seem to do nothing.
        let repeats = count == 1 && total > 1 && self.cards(inRound: place.round + 1).first?.id == last
        return Place(round: place.round + 1, start: repeats ? 1 : 0)
    }
}

extension WidgetSnapshot {
    /// Nil when the stack or the set was deleted.
    func cards(of source: LockScreenSource) -> [WidgetCardSnapshot]? {
        switch source {
        case .all: stacks.flatMap(\.cards)
        case .stack(let id): stack(id: id)?.cards
        case .wordSet(let id): wordSet(id: id)?.cards
        }
    }

    /// Nil for all words and for a deleted source.
    func name(of source: LockScreenSource) -> String? {
        switch source {
        case .all: nil
        case .stack(let id): stack(id: id)?.name
        case .wordSet(let id): wordSet(id: id)?.name
        }
    }

    func dueCount(of source: LockScreenSource) -> Int? {
        switch source {
        case .all: stacks.reduce(0) { $0 + $1.dueCount }
        case .stack(let id): stack(id: id)?.dueCount
        case .wordSet(let id): wordSet(id: id)?.dueCount
        }
    }
}

/// What a word on the Lock Screen shows at a moment.
enum LockWordContent: Hashable, Sendable {
    case words([WidgetCardSnapshot])
    case noWords
    case sourceDeleted
    /// The words cannot be read, like before the first unlock after a restart.
    case unavailable
}

/// The word follows from the clock, so loading the widget again never changes it.
enum LockWordRotation {
    static func turn(at date: Date, interval: LockScreenInterval, calendar: Calendar) -> Int {
        if interval == .never { return 0 }
        let local = date.timeIntervalSinceReferenceDate + Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int((local / Double(interval.seconds ?? 86_400)).rounded(.down))
    }

    /// Now and every change of the next day, or of the next week when the word changes once a day.
    static func dates(from now: Date, interval: LockScreenInterval, calendar: Calendar) -> [Date] {
        guard interval != .never else { return [now] }
        guard let seconds = interval.seconds else {
            let today = calendar.startOfDay(for: now)
            // Where clocks skip midnight, a day starts at 01:00, but not the days after it.
            return [now] + (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today).map(calendar.startOfDay) }
        }
        let current = turn(at: now, interval: interval, calendar: calendar)
        let changes = (1...(86_400 / seconds)).map { step in
            let local = Double((current + step) * seconds)
            // The clock may be put forward or back in between.
            let guess = Date(timeIntervalSinceReferenceDate: local - Double(calendar.timeZone.secondsFromGMT(for: now)))
            return Date(timeIntervalSinceReferenceDate: local - Double(calendar.timeZone.secondsFromGMT(for: guess)))
        }
        return changes.reduce(into: [now]) { dates, date in if date > dates[dates.count - 1] { dates.append(date) } }
    }

    static func contents(
        snapshot: WidgetSnapshot, settings: LockWordSettings, dates: [Date], calendar: Calendar = .current
    ) -> [LockWordContent] {
        var deck: LockScreenDeck?
        return dates.map { date in
            // Which words are due depends on the moment, the other choices do not.
            if deck == nil || settings.words == .due {
                deck = LockScreenDeck(snapshot: snapshot, source: settings.source, words: settings.words, order: settings.order, at: date)
            }
            guard deck != nil else { return .sourceDeleted }
            if settings.interval == .never, let pinned = snapshot.cards(of: settings.source)?.first(where: { $0.id == settings.cardID }) {
                return .words([pinned])
            }
            let place = deck!.place(ofTurn: turn(at: date, interval: settings.interval, calendar: calendar), count: settings.shownCount)
            let cards = deck!.cards(at: place, count: settings.shownCount)
            return cards.isEmpty ? .noWords : .words(cards)
        }
    }
}
