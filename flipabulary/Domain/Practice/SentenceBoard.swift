import Foundation

struct PracticeSentence: Equatable {
    /// The words of the sentence in their order.
    let answer: [String]
    /// The same words shuffled.
    let tiles: [String]
    let translation: String
}

/// The words of a sentence being put in order.
struct SentenceBoard: Equatable {
    let answer: [String]
    let tiles: [String]
    /// Indexes of the tiles in the order chosen so far.
    private(set) var placed: [Int] = []

    init(_ sentence: PracticeSentence) {
        answer = sentence.answer
        tiles = sentence.tiles
    }

    var isFull: Bool { placed.count == answer.count }
    var text: String { placed.map { tiles[$0] }.joined(separator: " ") }
    var isRight: Bool { placed.map { tiles[$0] } == answer }

    /// Equal words are interchangeable.
    func isRight(at place: Int) -> Bool { tiles[placed[place]] == answer[place] }

    /// A tap: to the end of the sentence, or back.
    mutating func tap(_ tile: Int) {
        if let place = placed.firstIndex(of: tile) { placed.remove(at: place) } else { placed.append(tile) }
    }

    /// Before the word that stands at `place` when the moved one is taken out; nil: back to the others.
    mutating func move(_ tile: Int, to place: Int?) {
        placed.removeAll { $0 == tile }
        if let place { placed.insert(tile, at: min(max(0, place), placed.count)) }
    }

    /// Puts one more right word after the right beginning.
    mutating func hint() {
        let right = placed.indices.prefix { isRight(at: $0) }.count
        guard right < answer.count else { return }
        let fitting = tiles.indices.filter { tiles[$0] == answer[right] && !placed.prefix(right).contains($0) }
        guard let tile = fitting.first(where: { !placed.contains($0) }) ?? fitting.first else { return }
        move(tile, to: right)
    }
}
