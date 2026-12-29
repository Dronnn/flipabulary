import Foundation

struct PairsGame: Equatable, Sendable {
    enum Side: Sendable { case word, translation }
    struct Tile: Hashable, Sendable {
        let side: Side
        let id: UUID
    }
    struct Board: Equatable, Sendable {
        let words: [UUID]
        let translations: [UUID]
    }

    enum Event: Equatable { case none, chosen, put(back: Bool), pair, noPair(Tile, Tile), boardDone, finished }

    static let perBoard = 6
    static let penalty: TimeInterval = 2

    let boards: [Board]
    private(set) var board = 0
    private(set) var chosen: Tile?
    private(set) var found: [UUID] = []
    private(set) var mistakes = 0
    private(set) var missed: Set<UUID> = []

    init(words: [PracticeWord], using generator: inout some RandomNumberGenerator) {
        let ids = words.map(\.id)
        var boards: [Board] = []
        for start in stride(from: 0, to: ids.count, by: Self.perBoard) {
            let left = Array(ids[start..<min(start + Self.perBoard, ids.count)])
            var right = left.shuffled(using: &generator)
            // No pair lies side by side.
            while left.count > 1, zip(left, right).contains(where: { $0 == $1 }) { right.shuffle(using: &generator) }
            boards.append(Board(words: left, translations: right))
        }
        self.boards = boards
    }

    var pairs: Int { boards.reduce(0) { $0 + $1.words.count } }
    var isOver: Bool { found.count == pairs }

    mutating func tap(_ tile: Tile) -> Event {
        guard !found.contains(tile.id), boards[board].words.contains(tile.id) else { return .none }
        guard let first = chosen else {
            chosen = tile
            return .chosen
        }
        if first == tile {
            chosen = nil
            return .put(back: true)
        }
        // Another one of the same column takes over.
        guard first.side != tile.side else {
            chosen = tile
            return .chosen
        }
        chosen = nil
        guard first.id == tile.id else {
            mistakes += 1
            missed.formUnion([first.id, tile.id])
            return .noPair(first, tile)
        }
        found.append(tile.id)
        if isOver { return .finished }
        return boards[board].words.allSatisfy(found.contains) ? .boardDone : .pair
    }

    mutating func nextBoard() { if board + 1 < boards.count { board += 1 } }

    static func limits(pairs: Int) -> (three: TimeInterval, two: TimeInterval) { (Double(pairs) * 4, Double(pairs) * 7) }

    /// - Parameter seconds: with what the mistakes added.
    func stars(seconds: TimeInterval) -> Int {
        let limits = Self.limits(pairs: pairs)
        return seconds <= limits.three && mistakes <= 1 ? 3 : seconds <= limits.two ? 2 : 1
    }

    var answers: [GameAnswer] { found.map { GameAnswer(wordID: $0, isKnown: !missed.contains($0)) } }
}
