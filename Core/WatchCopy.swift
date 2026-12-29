import Foundation

/// Everything the watch knows, sent by the phone as one file. Nothing comes back: only the phone counts repetitions.
struct WatchCopy: Codable, Sendable {
    static let currentVersion = 1

    var version = currentVersion
    var snapshot: WidgetSnapshot
    /// Apart from the words, so the widgets of the phone do not have to carry them.
    var examples: [UUID: String] = [:]
    var difficult: Set<UUID> = []
    /// Answers in reviews by day, for the last days.
    var answers: [String: Int] = [:]
    /// The answers of the day this was made, by word.
    var today: [String: Int] = [:]
    /// What the stacks teach, so that the watch can read the words aloud. Empty when nobody shall read them.
    var languages: [UUID: String] = [:]
    /// Words without a sound.
    var silent: Set<UUID> = []

    /// Nil when the word is not read aloud.
    func language(of cardID: UUID) -> String? {
        guard !silent.contains(cardID), !languages.isEmpty else { return nil }
        return snapshot.stacks.first { $0.cards.contains { $0.id == cardID } }.flatMap { languages[$0.id] }
    }

    func encoded() throws -> Data { try (json() as NSData).compressed(using: .lzfse) as Data }

    /// The same words give the same bytes: they need not be sent twice.
    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    init(
        snapshot: WidgetSnapshot, examples: [UUID: String] = [:], difficult: Set<UUID> = [], answers: [String: Int] = [:], today: [String: Int] = [:],
        languages: [UUID: String] = [:], silent: Set<UUID> = []
    ) {
        (self.languages, self.silent) = (languages, silent)
        (self.snapshot, self.examples, self.difficult, self.answers, self.today) = (snapshot, examples, difficult, answers, today)
        // Only the phone needs them, and a set of weekdays has another order in every launch.
        self.snapshot.lockScreen = LockScreenSettings()
        self.snapshot.lockScreen.live.schedule.weekdays = []
        (self.snapshot.defaultStackID, self.snapshot.defaultWordSetID) = (nil, nil)
        (self.snapshot.defaultSort, self.snapshot.defaultShowTranslations) = (.dueFirst, false)
    }

    init(encoded data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self = try decoder.decode(Self.self, from: (data as NSData).decompressed(using: .lzfse) as Data)
        // A newer app on the phone may mean something else by the same names.
        guard version <= Self.currentVersion, snapshot.schemaVersion <= WidgetSnapshot.currentSchemaVersion else { throw CocoaError(.coderReadCorrupt) }
    }

    private enum CodingKeys: CodingKey { case version, snapshot, examples, difficult, answers, today, languages, silent }

    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        version = try saved.decode(Int.self, forKey: .version)
        snapshot = try saved.decode(WidgetSnapshot.self, forKey: .snapshot)
        func texts(_ key: CodingKeys) -> [UUID: String] {
            guard let texts = try? saved.decode([String: String].self, forKey: key) else { return [:] }
            return Dictionary(uniqueKeysWithValues: texts.compactMap { id, text in UUID(uuidString: id).map { ($0, text) } })
        }
        examples = texts(.examples)
        languages = texts(.languages)
        saved.read(.silent, into: &silent)
        saved.read(.difficult, into: &difficult)
        saved.read(.answers, into: &answers)
        saved.read(.today, into: &today)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(snapshot, forKey: .snapshot)
        try container.encode(Dictionary(uniqueKeysWithValues: examples.map { ($0.uuidString, $1) }), forKey: .examples)
        try container.encode(difficult.sorted { $0.uuidString < $1.uuidString }, forKey: .difficult)
        try container.encode(answers, forKey: .answers)
        try container.encode(today, forKey: .today)
        if !languages.isEmpty { try container.encode(Dictionary(uniqueKeysWithValues: languages.map { ($0.uuidString, $1) }), forKey: .languages) }
        if !silent.isEmpty { try container.encode(silent.sorted { $0.uuidString < $1.uuidString }, forKey: .silent) }
    }
}

/// The names both sides use when they talk.
enum WatchMessage {
    /// The watch asks for the words. The value is the fingerprint of those it has, empty without any.
    static let wantsWords = "wantsWords"
    /// Goes with the file: which words these are.
    static let fingerprint = "fingerprint"
    /// The phone has looked at the words and they are still the same. The value is the moment.
    static let checked = "checked"
}

// MARK: - What the watch shows

/// Chosen on the watch, kept there.
struct WatchChoice: Codable, Equatable, Sendable {
    enum Words: String, Codable, CaseIterable, Sendable {
        case all, difficult, due

        var title: String {
            switch self {
            case .all: "All words"
            case .difficult: "Difficult"
            case .due: "Waiting for review"
            }
        }
    }

    var source = LockScreenSource.all
    var words = Words.all
    var order = LockScreenOrder.inOrder
    var translationFirst = false
}

extension WatchChoice {
    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.source, into: &source)
        saved.read(.words, into: &words)
        saved.read(.order, into: &order)
        saved.read(.translationFirst, into: &translationFirst)
    }
}

extension WatchCopy {
    /// Nil when the stack or the set was deleted.
    func cards(of source: LockScreenSource, words: WatchChoice.Words, at date: Date, calendar: Calendar = .current) -> [WidgetCardSnapshot]? {
        guard let cards = snapshot.cards(of: source) else { return nil }
        switch words {
        case .all: return cards
        case .difficult: return cards.filter { difficult.contains($0.id) }
        case .due:
            let waiting = snapshot.waiting(among: cards, at: date, calendar: calendar)
            return cards.filter { waiting.contains($0.id) }
        }
    }

    /// How many answers these words have had on a day, as far as the phone has told.
    func answers(to cards: [WidgetCardSnapshot], on date: Date, calendar: Calendar = .current) -> Int {
        guard calendar.isDate(date, inSameDayAs: snapshot.generatedAt) else { return 0 }
        return cards.reduce(0) { $0 + (today[$1.id.uuidString] ?? 0) }
    }

    /// The last seven days, today at the end.
    func week(until date: Date, calendar: Calendar = .current) -> [(day: Date, answers: Int)] {
        (0..<7).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: date).map { ($0, answers[CalendarDay.key(for: $0, calendar: calendar)] ?? 0) }
        }
    }
}

extension WidgetSnapshot {
    /// The words behind `dueCount`: the scheduled ones and as many new ones as today still lets in.
    func waiting(among cards: [WidgetCardSnapshot], at date: Date, calendar: Calendar = .current) -> Set<UUID> {
        let chosen = Set(cards.map(\.id))
        return stacks.reduce(into: []) { waiting, stack in
            let cards = stack.cards.filter { chosen.contains($0.id) }
            waiting.formUnion(cards.filter { $0.isScheduled(by: date) }.map(\.id))
            let new = cards.filter { $0.lifecycle == "new" }
            waiting.formUnion(new.prefix(newWordsLeft(in: stack, at: date, calendar: calendar) ?? new.count).map(\.id))
        }
    }
}

/// The cards of the watch one after the other. A step counts on through the rounds.
struct WatchDeck {
    private var deck: LockScreenDeck

    var count: Int { deck.total }

    init(_ cards: [WidgetCardSnapshot], order: LockScreenOrder) {
        deck = LockScreenDeck(cards, order: order, joinsRounds: true)
    }

    mutating func card(at step: Int) -> WidgetCardSnapshot? {
        guard count > 0, step >= 0 else { return nil }
        return deck.cards(at: .init(round: step / count, start: step % count), count: 1).first
    }

    mutating func round(at step: Int) -> [WidgetCardSnapshot] {
        count > 0 ? deck.cards(at: .init(round: step / count), count: .max) : []
    }

    /// Where a word stands in a round. Nil when it is not among the words.
    mutating func step(of id: UUID?, inRound round: Int) -> Int? {
        deck.cards(at: .init(round: round), count: .max).firstIndex { $0.id == id }.map { round * count + $0 }
    }
}

// MARK: - The word of the hour

/// The word on the watch face and in the Smart Stack. It follows from the clock, "Next" moves it on by one.
struct WatchWord: Codable, Equatable, Sendable {
    /// How many words "Next" has skipped.
    var offset = 0
    /// Counts the turns: the card always turns on in the same direction.
    var turns = 0
    /// The word that was turned. Any other word shows its front, also one that takes the same place in a changed deck.
    var turned: Turned?

    struct Turned: Codable, Equatable, Sendable {
        var step: Int
        var cardID: UUID
    }

    static let interval = LockScreenInterval.halfHour

    static func step(at date: Date, calendar: Calendar) -> Int { LockWordRotation.turn(at: date, interval: interval, calendar: calendar) }

    func step(at date: Date, calendar: Calendar) -> Int { Self.step(at: date, calendar: calendar) + offset }

    func turns(of cardID: UUID, atStep step: Int) -> Int {
        turned == Turned(step: step, cardID: cardID) || turns % 2 == 0 ? turns : turns + 1
    }

    mutating func turn(_ cardID: UUID, at date: Date, calendar: Calendar) {
        let step = step(at: date, calendar: calendar)
        turns = turns(of: cardID, atStep: step) + 1
        turned = turns % 2 == 1 ? Turned(step: step, cardID: cardID) : nil
    }

    mutating func goOn() {
        offset += 1
        if turns % 2 == 1 { turns += 1 }
        turned = nil
    }
}

extension WatchCopy {
    /// Not learned words of the source, shuffled. Nil when it was deleted.
    func wordDeck(_ source: LockScreenSource, at date: Date) -> LockScreenDeck? {
        LockScreenDeck(snapshot: snapshot, source: source, words: .unlearned, order: .shuffled, at: date, joinsRounds: true)
    }
}
