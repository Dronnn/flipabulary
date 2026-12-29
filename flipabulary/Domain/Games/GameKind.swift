import Foundation

enum GameKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case memory, search, sprint, pairs, guess, bingo, fall, odd

    var id: String { rawValue }

    /// Words it cannot do without.
    var leastWords: Int {
        switch self {
        case .search, .guess: 3
        case .memory: 4
        case .pairs, .fall, .odd: 6
        case .sprint: 8
        case .bingo: 16
        }
    }

    /// Cards or pairs to choose from; none where the game has one size.
    var sizes: [Int] {
        switch self {
        case .memory: [8, 12, 16, 20]
        case .pairs: [6, 12]
        default: []
        }
    }

    /// Counts 3, 2, 1 before it begins.
    var hasClock: Bool { self == .sprint || self == .pairs || self == .fall || self == .bingo }

    /// Moves and seconds are better when there are fewer of them.
    var fewerIsBetter: Bool { self == .memory || self == .search || self == .pairs }

    /// The mode under which the answers about words are kept.
    var answerMode: String { "game." + rawValue }
}

/// One game that was played to its end.
struct GameResult: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let kind: GameKind
    /// Cards, pairs, words or questions: only games of one size are compared.
    var size: Int
    var date: Date
    /// Moves, seconds, points, petals, lines, words or questions - what the game counts.
    var value: Double
    /// Decides between two with the same value: more is better.
    var extra: Double = 0
    var stars: Int
    /// With a hint or without the clock: no record.
    var isAided = false

    /// Seconds are compared as they are shown, in tenths.
    private var shown: Double { (value * 10).rounded() / 10 }

    /// The number that is seen is the same.
    func looks(like other: GameResult) -> Bool { shown == other.shown }

    func isBetter(than other: GameResult) -> Bool {
        if !looks(like: other) { return kind.fewerIsBetter ? shown < other.shown : shown > other.shown }
        return extra > other.extra
    }

    static func record(of kind: GameKind, size: Int, in results: [GameResult]) -> GameResult? {
        results.filter { $0.kind == kind && $0.size == size && !$0.isAided }
            .reduce(nil) { best, next in best.map { next.isBetter(than: $0) ? next : $0 } ?? next }
    }
}

/// What a game has shown about a word.
struct GameAnswer: Equatable, Sendable {
    enum Outcome: String, Codable, Sendable {
        case known, retried, helped
        /// The game does not ask for the translation.
        case met
    }

    let wordID: UUID
    let outcome: Outcome

    init(wordID: UUID, _ outcome: Outcome) {
        self.wordID = wordID
        self.outcome = outcome
    }

    init(wordID: UUID, isKnown: Bool) { self.init(wordID: wordID, isKnown ? .known : .retried) }

    /// The first answer to a word counts.
    static func first(of answers: [GameAnswer]) -> [GameAnswer] {
        var seen = Set<UUID>()
        return answers.filter { seen.insert($0.wordID).inserted }
    }
}

/// Time that can stand still.
struct GameClock: Equatable, Sendable {
    private var passed: TimeInterval = 0
    private var since: Date?

    var isRunning: Bool { since != nil }

    func elapsed(at now: Date) -> TimeInterval { passed + (since.map { max(0, now.timeIntervalSince($0)) } ?? 0) }

    mutating func start(at now: Date) { if since == nil { since = now } }

    mutating func stop(at now: Date) {
        passed = elapsed(at: now)
        since = nil
    }

    mutating func add(_ seconds: TimeInterval) { passed += seconds }
}

/// Which words are played with. Several can be chosen together.
struct GameChoice: Codable, Equatable, Sendable {
    var stacks: [UUID] = []
    var sets: [UUID] = []
    var difficult = false
    var mistakes = false

    var scopes: [PracticeScope] {
        let chosen = stacks.map(PracticeScope.stack) + sets.map(PracticeScope.wordSet) + (difficult ? [.difficult] : []) + (mistakes ? [.mistakes] : [])
        return chosen.isEmpty ? [.all] : chosen
    }

    mutating func toggle(_ scope: PracticeScope) {
        func flip(_ id: UUID, _ list: inout [UUID]) {
            if list.contains(id) { list.removeAll { $0 == id } } else { list.append(id) }
        }
        switch scope {
        case .all, .words: self = GameChoice()
        case .stack(let id): flip(id, &stacks)
        case .wordSet(let id): flip(id, &sets)
        case .difficult: difficult.toggle()
        case .mistakes: mistakes.toggle()
        }
    }
}

/// What the games have shown about one word.
struct GameWordTally: Codable, Equatable, Sendable {
    var known = 0
    var retried = 0
    var helped = 0
    var met = 0
    var last: Date
    var kind: GameKind

    /// Answers in which the translation was asked for.
    var asked: Int { known + retried + helped }
    var isHard: Bool { asked >= 3 && Double(known) < 0.7 * Double(asked) }

    mutating func add(_ outcome: GameAnswer.Outcome) {
        switch outcome {
        case .known: known += 1
        case .retried: retried += 1
        case .helped: helped += 1
        case .met: met += 1
        }
    }

    mutating func add(_ other: GameWordTally) {
        known += other.known
        retried += other.retried
        helped += other.helped
        met += other.met
        if other.last > last { (last, kind) = (other.last, other.kind) }
    }
}
