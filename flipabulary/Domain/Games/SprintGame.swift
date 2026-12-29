import Foundation

struct SprintGame: Sendable {
    struct Question: Equatable, Identifiable, Sendable {
        let id: Int
        let word: PracticeWord
        let shown: String
        let isRight: Bool
        /// Missed before in this game.
        let isAgain: Bool
    }

    static let seconds: TimeInterval = 60
    /// So long a card that was being swiped at the end may still be let go.
    static let swipeGrace: TimeInterval = 0.25
    static let row = 5
    /// Without the clock.
    static let calmQuestions = 20

    private let words: GameWords
    private let ids: [UUID]
    private var queue: [UUID] = []
    private var last: [UUID] = []
    private var truths: [Bool] = []
    /// The last three, so that two blocks together keep the rule as well.
    private var asked: [Bool] = []
    private var again: [(id: UUID, at: Int)] = []
    private var shownWrong: [UUID: Set<UUID>] = [:]
    private(set) var question: Question
    private(set) var points = 0
    private(set) var inARow = 0
    private(set) var longestRow = 0
    private(set) var right = 0
    private(set) var wrong: [UUID] = []
    private(set) var corrected: [UUID] = []
    private(set) var answers: [GameAnswer] = []

    init?(
        words: GameWords, after seen: Set<UUID> = [], where fits: (PracticeWord) -> Bool = { _ in true },
        using generator: inout some RandomNumberGenerator
    ) {
        // More than anybody answers in a minute, and only words that have a wrong translation to show.
        let ids = words.pick(80, after: seen, where: fits, using: &generator)
            .filter { words.wrongTranslation(for: $0, using: &generator) != nil }.map(\.id)
        guard ids.count >= GameKind.sprint.leastWords, let first = words.word(ids[0]) else { return nil }
        self.words = words
        self.ids = ids
        question = Question(id: -1, word: first, shown: "", isRight: true, isAgain: false)
        next(using: &generator)
    }

    static func takesAnswer(at time: TimeInterval, isSwipe: Bool) -> Bool { time < seconds + (isSwipe ? swipeGrace : 0) }

    var answered: Int { right + wrong.count }
    var isDouble: Bool { inARow >= Self.row }

    /// Points for the answer; nil for a wrong one.
    mutating func answer(_ isRight: Bool) -> Int? {
        let id = question.word.id, isKnown = isRight == question.isRight
        answers.append(GameAnswer(wordID: id, isKnown: isKnown))
        guard isKnown else {
            inARow = 0
            wrong.append(id)
            again.append((id, answered + 7))
            return nil
        }
        let worth = isDouble ? 2 : 1
        right += 1
        points += worth
        inARow += 1
        longestRow = max(longestRow, inARow)
        if question.isAgain, !corrected.contains(id) { corrected.append(id) }
        return worth
    }

    mutating func next(using generator: inout some RandomNumberGenerator) {
        if truths.isEmpty { truths = Self.block(after: asked, using: &generator) }
        let gap = min(8, ids.count - 1)
        var id: UUID?, isAgain = false
        if let index = again.firstIndex(where: { $0.at <= answered && !last.suffix(gap).contains($0.id) }) {
            id = again.remove(at: index).id
            isAgain = true
        }
        while id == nil {
            if queue.isEmpty { queue = ids.shuffled(using: &generator) }
            // One that was just there waits in the queue.
            let near = Set(last.suffix(gap))
            if let index = queue.firstIndex(where: { !near.contains($0) }) { id = queue.remove(at: index) } else { queue = [] }
        }
        guard let id, let word = words.word(id) else { return }
        last = (last + [id]).suffix(8)
        var isRight = truths.removeFirst(), shown = word.translation
        if !isRight {
            // Another wrong one than the last time, as long as there is one.
            let old = shownWrong[id] ?? []
            if let other = words.wrongTranslation(for: word, besides: old, using: &generator) ?? words.wrongTranslation(for: word, using: &generator) {
                shown = other.translation
                shownWrong[id, default: []].insert(other.id)
            } else {
                isRight = true
            }
        }
        asked = (asked + [isRight]).suffix(3)
        question = Question(id: question.id + 1, word: word, shown: shown, isRight: isRight, isAgain: isAgain)
    }

    /// Ten right and ten wrong, never more than three of a kind in a row.
    static func block(after last: [Bool] = [], using generator: inout some RandomNumberGenerator) -> [Bool] {
        while true {
            let new = (0..<20).map { $0 < 10 }.shuffled(using: &generator), block = last + new
            if zip(zip(block, block.dropFirst()), zip(block.dropFirst(2), block.dropFirst(3))).allSatisfy({ !($0.0 == $0.1 && $0.1 == $1.0 && $1.0 == $1.1) }) { return new }
        }
    }

    var share: Double { answered == 0 ? 0 : Double(right) / Double(answered) }
    /// Tapping blindly never gives more than one.
    var stars: Int { points >= 25 && share >= 0.9 ? 3 : points >= 15 && share >= 0.75 ? 2 : 1 }
    /// Without the clock only the share counts.
    var calmStars: Int { share >= 0.9 ? 3 : share >= 0.75 ? 2 : 1 }
}
