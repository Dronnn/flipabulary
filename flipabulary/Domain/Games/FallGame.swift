import Foundation

struct FallGame: Sendable {
    struct Drop: Equatable, Identifiable, Sendable {
        let id: Int
        let word: PracticeWord
        let options: [PracticeWord]
        let isAgain: Bool
        /// The whole way of this word.
        var seconds: TimeInterval = 0
    }

    enum Event: Equatable { case none, wrong, lost, caught(mends: Bool) }

    static let hearts = 3
    static let calmCatches = 20

    private let words: GameWords
    private let ids: [UUID]
    private var queue: [UUID] = []
    private var again: [(id: UUID, at: Int)] = []
    private var last: [UUID] = []
    private(set) var drop: Drop
    private(set) var hearts = Self.hearts
    private(set) var hasMended = false
    private(set) var caught = 0
    private(set) var inARow = 0
    private(set) var longestRow = 0
    private(set) var missed: [UUID] = []
    /// Answers tapped wrongly for this word.
    private(set) var closed: Set<UUID> = []
    private(set) var isLanded = false
    private(set) var answers: [GameAnswer] = []

    init?(
        words: GameWords, after seen: Set<UUID> = [], where fits: (PracticeWord) -> Bool = { _ in true },
        using generator: inout some RandomNumberGenerator
    ) {
        // Only words with three wrong answers: the game must not run dry with hearts left.
        let picked = words.pick(150, after: seen, where: fits, using: &generator).filter { words.wrongTranslations(3, for: $0, using: &generator).count == 3 }
        guard picked.count >= GameKind.fall.leastWords, let first = picked.first else { return nil }
        self.words = words
        ids = picked.map(\.id)
        drop = Drop(id: -1, word: first, options: [], isAgain: false)
        guard next(using: &generator) else { return nil }
    }

    var isOver: Bool { hearts == 0 }

    /// One speed for eight words.
    var level: Int { caught / 8 }

    /// Long answers take longer to read.
    private func seconds(for options: [PracticeWord]) -> TimeInterval {
        let longest = options.map(\.translation.count).max() ?? 0
        return max(3, 6 * pow(0.9, Double(level))) + min(2, Double(max(0, longest - 12)) * 0.1)
    }

    mutating func tap(_ id: UUID) -> Event {
        guard !isLanded, !isOver, !closed.contains(id), drop.options.contains(where: { $0.id == id }) else { return .none }
        guard id == drop.word.id else {
            closed.insert(id)
            guard closed.count == 2 else { return .wrong }
            land()
            return .lost
        }
        isLanded = true
        caught += 1
        inARow += 1
        longestRow = max(longestRow, inARow)
        answers.append(GameAnswer(wordID: id, isKnown: closed.isEmpty))
        let mends = drop.isAgain && closed.isEmpty && !hasMended && hearts < Self.hearts
        if mends {
            hearts += 1
            hasMended = true
        }
        return .caught(mends: mends)
    }

    /// The word is on the ground, or two answers were wrong.
    mutating func land() {
        guard !isLanded else { return }
        isLanded = true
        hearts -= 1
        inARow = 0
        missed.append(drop.word.id)
        answers.append(GameAnswer(wordID: drop.word.id, isKnown: false))
        again.append((drop.word.id, drop.id + 4))
    }

    /// False when nothing can be asked any more.
    @discardableResult
    mutating func next(using generator: inout some RandomNumberGenerator) -> Bool {
        let number = drop.id + 1
        // A word that has no three wrong answers is left out.
        for _ in 0..<(ids.count * 2) {
            var id: UUID?, isAgain = false
            if let index = again.firstIndex(where: { $0.at <= number }) {
                id = again.remove(at: index).id
                isAgain = true
            } else {
                let near = Set(last.suffix(min(4, ids.count - 1)))
                if !queue.contains(where: { !near.contains($0) }) { queue += ids.shuffled(using: &generator) }
                if let index = queue.firstIndex(where: { !near.contains($0) }) { id = queue.remove(at: index) }
            }
            guard let id, let word = words.word(id) else { continue }
            let wrong = words.wrongTranslations(3, for: word, using: &generator)
            guard wrong.count == 3 else { continue }
            last = (last + [id]).suffix(8)
            let options = (wrong + [word]).shuffled(using: &generator)
            drop = Drop(id: number, word: word, options: options, isAgain: isAgain, seconds: seconds(for: options))
            closed = []
            isLanded = false
            return true
        }
        return false
    }

    var stars: Int { caught >= 30 ? 3 : caught >= 15 ? 2 : 1 }
    /// Without falling: the share of the words caught at once.
    var calmStars: Int {
        let share = answers.isEmpty ? 0 : Double(answers.count { $0.outcome == .known }) / Double(answers.count)
        return share >= 0.9 ? 3 : share >= 0.6 ? 2 : 1
    }
}
