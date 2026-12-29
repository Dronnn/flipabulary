import Foundation

struct SearchGame: Equatable, Sendable {
    let grid: WordSearchGrid
    private(set) var found: [UUID] = []
    /// 1: the first letter is shown, 2: the direction as well.
    private(set) var hints: [UUID: Int] = [:]

    /// Five words, or six short ones; three at least. Nil when the choice does not have them.
    init?(
        words: GameWords, after seen: Set<UUID> = [], isLarge: Bool = false, where fits: (PracticeWord) -> Bool = { _ in true },
        using generator: inout some RandomNumberGenerator
    ) {
        // The writing most words have.
        var counts: [WordSearchGrid.Script: Int] = [:]
        for word in words.words { if let script = WordSearchGrid.script(of: word) { counts[script, default: 0] += 1 } }
        let scripts = counts.sorted { ($0.value, $1.key.hashValue) > ($1.value, $0.key.hashValue) }.map(\.key)
        for script in scripts {
            for count in [6, 5, 4, 3] {
                let picked = words.pick(count, after: seen, where: {
                    guard let letters = WordSearchGrid.letters(of: $0), letters.first.flatMap(WordSearchGrid.Script.init) == script, fits($0) else { return false }
                    return letters.count <= (count == 6 ? 6 : isLarge ? 7 : WordSearchGrid.longest)
                }, using: &generator)
                guard picked.count == count else { continue }
                let longest = picked.compactMap { WordSearchGrid.letters(of: $0)?.count }.max() ?? 0
                let size = isLarge ? 7 : longest > 7 ? 9 : 8
                guard let grid = WordSearchGrid(words: picked, size: size, using: &generator) else { continue }
                self.grid = grid
                return
            }
        }
        return nil
    }

    var isOver: Bool { found.count == grid.hidden.count }

    /// The word that was found by this line.
    mutating func draw(_ line: [WordSearchGrid.Place]) -> UUID? {
        guard let id = grid.word(along: line, notIn: Set(found)) else { return nil }
        found.append(id)
        return id
    }

    /// Without a word: help with the shortest one that is open.
    mutating func help(with id: UUID? = nil) -> WordSearchGrid.Hidden? {
        let open = grid.hidden.filter { !found.contains($0.id) }
        guard let word = id.flatMap({ id in open.first { $0.id == id } }) ?? (id == nil ? open.min { $0.letters.count < $1.letters.count } : nil)
        else { return nil }
        hints[word.id] = min(2, (hints[word.id] ?? 0) + 1)
        return word
    }

    var stars: Int { hints.isEmpty ? 3 : hints.count == 1 ? 2 : 1 }
    /// The size of the grid and the number of words in one number.
    var size: Int { grid.size * 10 + grid.hidden.count }
    /// Not seen among the letters is not the same as not known: a hint tells nothing about the word.
    var answers: [GameAnswer] { found.map { GameAnswer(wordID: $0, .met) } }
}
