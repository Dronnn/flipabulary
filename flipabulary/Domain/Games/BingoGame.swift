import Foundation

struct BingoGame: Equatable, Sendable {
    enum Event: Equatable { case none, wrong, callLost, stamped(lines: [Int]) }

    static let side = 4
    /// Rows, columns and both diagonals, as places on the board.
    static let lines: [[Int]] = {
        let all = 0..<side
        return all.map { row in all.map { row * side + $0 } } + all.map { column in all.map { $0 * side + column } }
            + [all.map { $0 * side + $0 }, all.map { $0 * side + side - 1 - $0 }]
    }()
    static let grace: TimeInterval = 0.15

    /// The translations as they lie.
    let board: [UUID]
    let calls: [UUID]
    private(set) var number = 0
    private(set) var stamped: Set<Int> = []
    private(set) var closed: Set<Int> = []
    private(set) var log: [GameAnswer] = []

    init?(words: [PracticeWord], using generator: inout some RandomNumberGenerator) {
        guard words.count == Self.side * Self.side else { return nil }
        board = words.map(\.id).shuffled(using: &generator)
        calls = words.map(\.id).shuffled(using: &generator)
    }

    var called: UUID? { calls.indices.contains(number) ? calls[number] : nil }
    var isOver: Bool { number >= calls.count }
    var place: Int? { called.flatMap(board.firstIndex) }
    /// Longer at first, while the board is still full of words.
    var seconds: TimeInterval { number < 8 ? 12 : 8 }
    /// A tap just after the end still counts.
    func takesTap(after time: TimeInterval) -> Bool { time <= seconds + Self.grace }

    mutating func tap(_ tile: Int) -> Event {
        guard let place, let called, !stamped.contains(tile), !closed.contains(tile) else { return .none }
        guard tile == place else {
            closed.insert(tile)
            return closed.count == 3 ? .callLost : .wrong
        }
        let before = doneLines
        stamped.insert(tile)
        log.append(GameAnswer(wordID: called, isKnown: closed.isEmpty))
        return .stamped(lines: doneLines.filter { !before.contains($0) })
    }

    /// After a stamp, after the third mistake or when the time is over.
    mutating func nextCall() {
        guard let called else { return }
        if log.last?.wordID != called { log.append(GameAnswer(wordID: called, isKnown: false)) }
        number += 1
        closed = []
    }

    var doneLines: [Int] { Self.lines.indices.filter { Self.lines[$0].allSatisfy(stamped.contains) } }

    /// The places that alone are missing in a line and can still come.
    var nearPlaces: Set<Int> {
        let coming = Set(calls[min(number, calls.count)...])
        return Set(Self.lines.compactMap { line in
            let open = line.filter { !stamped.contains($0) }
            return open.count == 1 && coming.contains(board[open[0]]) ? open[0] : nil
        })
    }

    var atFirst: Int { log.count { $0.outcome == .known } }
    var stars: Int { atFirst >= 14 ? 3 : atFirst >= 10 ? 2 : 1 }
    var answers: [GameAnswer] { log }
}
