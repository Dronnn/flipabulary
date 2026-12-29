import Foundation

struct MemoryGame: Equatable, Sendable {
    struct Card: Equatable, Identifiable, Sendable {
        let id: Int
        let wordID: UUID
        let text: String
        let isWord: Bool
    }

    enum Event: Equatable { case none, opened, pair, noPair, finished }

    let cards: [Card]
    /// One or two cards that lie open now.
    private(set) var open: [Int] = []
    /// In the order in which they were found.
    private(set) var found: [UUID] = []
    private(set) var moves = 0
    private(set) var mistakes = 0
    private var seen: Set<Int> = []

    init(words: [PracticeWord], using generator: inout some RandomNumberGenerator) {
        let faces = words.flatMap { [($0.id, $0.word, true), ($0.id, $0.translation, false)] }.shuffled(using: &generator)
        cards = faces.enumerated().map { Card(id: $0, wordID: $1.0, text: $1.1, isWord: $1.2) }
    }

    var isOver: Bool { found.count * 2 == cards.count }
    func isFound(_ card: Int) -> Bool { found.contains(cards[card].wordID) }

    /// When the second of two cards was opened, and which of them were new then.
    private var openedAt: TimeInterval = 0
    private var fresh: Set<Int> = []
    /// Half of the turn: before that the face was not seen.
    static let turn: TimeInterval = 0.16

    /// - Parameter time: of the round.
    mutating func tap(_ card: Int, at time: TimeInterval = .infinity) -> Event {
        guard cards.indices.contains(card), !isFound(card), !(open.count == 1 && open[0] == card) else { return .none }
        // The next tap closes a wrong pair and opens at once.
        if open.count == 2 {
            if time - openedAt < Self.turn { seen.subtract(fresh.intersection(open.suffix(1))) }
            open = []
        }
        open.append(card)
        guard open.count == 2 else { return .opened }
        moves += 1
        let first = cards[open[0]], isPair = first.wordID == cards[card].wordID
        // Only what was seen can be remembered.
        let partner = cards.firstIndex { $0.wordID == first.wordID && $0.id != first.id }
        if !isPair, let partner, seen.contains(partner) {
            mistakes += 1
        }
        fresh = Set(open).subtracting(seen)
        openedAt = time == .infinity ? 0 : time
        seen.formUnion(open)
        guard isPair else { return .noPair }
        found.append(first.wordID)
        open = []
        return isOver ? .finished : .pair
    }

    mutating func close() { if open.count == 2 { open = [] } }

    /// Mistakes that still give three and two stars.
    static func limits(cards: Int) -> (three: Int, two: Int) {
        switch cards {
        case ..<12: (0, 1)
        case ..<16: (1, 2)
        case ..<20: (1, 3)
        default: (2, 4)
        }
    }

    var stars: Int {
        let limits = Self.limits(cards: cards.count)
        return mistakes <= limits.three ? 3 : mistakes <= limits.two ? 2 : 1
    }

    var answers: [GameAnswer] { found.map { GameAnswer(wordID: $0, .met) } }
}
