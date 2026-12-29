import Foundation

/// Four words with translations, one of them wrong.
struct OddGame: Sendable {
    struct Tile: Equatable, Identifiable, Sendable {
        let id: UUID
        let word: String
        let translation: String
    }

    struct Question: Equatable, Sendable {
        let tiles: [Tile]
        let oddID: UUID
        let right: String
        /// The word the wrong translation belongs to.
        let owner: Tile
    }

    enum Attempt: Equatable, Sendable { case first, second, shown }

    let questions: [Question]
    private(set) var number = 0
    private(set) var log: [Attempt] = []
    /// Tapped wrongly in this question.
    private(set) var missedTiles: [UUID] = []

    init?(
        words: GameWords, after seen: Set<UUID> = [], where fits: (PracticeWord) -> Bool = { _ in true },
        using generator: inout some RandomNumberGenerator
    ) {
        var questions: [Question] = [], used: Set<UUID> = []
        let targets = words.pick(10, after: seen, where: fits, using: &generator)
        for target in targets {
            let others = words.pick(3, after: used, where: { $0.id != target.id && fits($0) && !words.collide($0.id, target.id) }, using: &generator)
            guard others.count == 3,
                  let wrong = words.wrongTranslation(for: target, besides: Set(others.map(\.id)), using: &generator),
                  // The wrong one must not be right for its neighbours either, and its word is not on the board.
                  !others.contains(where: { words.collide($0.id, wrong.id) }) else { continue }
            var tiles = others.map { Tile(id: $0.id, word: $0.word, translation: $0.translation) }
            // Not twice in a row at the same place.
            let last: Int? = questions.last.flatMap { question in question.tiles.firstIndex { $0.id == question.oddID } }
            let place = Array(0..<4).filter { (place: Int) in place != last }.randomElement(using: &generator) ?? 0
            tiles.insert(Tile(id: target.id, word: target.word, translation: wrong.translation), at: place)
            questions.append(Question(
                tiles: tiles, oddID: target.id, right: target.translation,
                owner: Tile(id: wrong.id, word: wrong.word, translation: wrong.translation)
            ))
            used.formUnion(others.map(\.id))
        }
        guard questions.count >= GameKind.odd.leastWords else { return nil }
        self.questions = questions
    }

    var question: Question { questions[min(number, questions.count - 1)] }
    var isAnswered: Bool { log.count > number }
    var isOver: Bool { log.count == questions.count }

    /// True when the odd one was found; nil when the tap does not count.
    mutating func tap(_ id: UUID) -> Bool? {
        guard !isAnswered, !missedTiles.contains(id), question.tiles.contains(where: { $0.id == id }) else { return nil }
        if id == question.oddID {
            log.append(missedTiles.isEmpty ? .first : .second)
            return true
        }
        missedTiles.append(id)
        if missedTiles.count == 2 { log.append(.shown) }
        return false
    }

    mutating func next() {
        guard isAnswered, number + 1 < questions.count else { return }
        number += 1
        missedTiles = []
    }

    var atFirst: Int { log.count { $0 == .first } }

    static func limits(questions: Int) -> (three: Int, two: Int) {
        (Int((Double(questions) * 0.9).rounded(.up)), Int((Double(questions) * 0.6).rounded(.up)))
    }

    var stars: Int {
        let limits = Self.limits(questions: questions.count)
        return atFirst >= limits.three ? 3 : atFirst >= limits.two ? 2 : 1
    }

    var answers: [GameAnswer] { zip(questions, log).map { GameAnswer(wordID: $0.oddID, isKnown: $1 == .first) } }
}
