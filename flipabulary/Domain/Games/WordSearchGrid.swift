import Foundation

/// A square of letters with words in it: to the right, down and along both diagonals.
struct WordSearchGrid: Equatable, Sendable {
    struct Place: Hashable, Sendable {
        var row: Int
        var column: Int
    }

    struct Hidden: Equatable, Sendable, Identifiable {
        let id: UUID
        let letters: [Character]
        let places: [Place]
    }

    let size: Int
    /// Row by row.
    let letters: [Character]
    let hidden: [Hidden]

    subscript(place: Place) -> Character { letters[place.row * size + place.column] }

    func contains(_ place: Place) -> Bool { (0..<size).contains(place.row) && (0..<size).contains(place.column) }

    // MARK: Words

    static let longest = 9

    /// What is laid into the grid, or nil for a phrase, a long word and writing where the letters are joined or marks
    /// change their place. "der Hund" is laid as "HUND".
    static func letters(of word: PracticeWord) -> [Character]? {
        let characters = Array(withoutArticle(word))
        guard let script = characters.first.flatMap(Script.init), characters.allSatisfy({ Script($0) == script }) else { return nil }
        guard (script.isDense ? 2...longest : 3...longest).contains(characters.count) else { return nil }
        guard script.hasCapitals else { return characters }
        let locale = word.wordLanguage.map(Locale.init(identifier:)) ?? Locale(identifier: "en_US_POSIX")
        return characters.map { letter in
            let capital = String(letter).uppercased(with: locale)
            // "ß" would become two letters.
            return capital.count == 1 ? capital.first ?? letter : letter
        }
    }

    /// The first form of the word, "der Hund" as "Hund".
    static func withoutArticle(_ word: PracticeWord) -> String {
        let first = AnswerText.variants(of: word.word).first ?? word.word
        let text = first.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        let rest = AnswerText.splitArticle(text.lowercased(), articles: AnswerText.articles(of: word.wordLanguage)).rest
        return rest.count < text.count ? String(text.suffix(rest.count)) : text
    }

    static func script(of word: PracticeWord) -> Script? { letters(of: word)?.first.flatMap(Script.init) }

    /// Only writing whose letters stand alone and look the same everywhere in a word.
    enum Script: Hashable, Sendable {
        case latin, greek, cyrillic, armenian, georgian, kana, han, hangul

        init?(_ character: Character) {
            guard character.isLetter, let value = character.unicodeScalars.first?.value else { return nil }
            switch value {
            case ..<0x250, 0x1E00...0x1EFF: self = .latin
            case 0x370...0x3FF, 0x1F00...0x1FFF: self = .greek
            case 0x400...0x52F: self = .cyrillic
            case 0x530...0x58F: self = .armenian
            case 0x10A0...0x10FF: self = .georgian
            case 0x3040...0x30FF: self = .kana
            case 0x3400...0x9FFF, 0x20000...0x3FFFF: self = .han
            case 0x1100...0x11FF, 0xAC00...0xD7AF: self = .hangul
            default: return nil
            }
        }

        var hasCapitals: Bool { [.latin, .greek, .cyrillic, .armenian].contains(self) }
        var isAlphabet: Bool { hasCapitals || self == .georgian }
        /// Two characters are a whole word.
        var isDense: Bool { [.kana, .han, .hangul].contains(self) }
    }

    // MARK: Building

    /// Nil when the words do not go into a square of this size.
    init?(words: [PracticeWord], size: Int, using generator: inout some RandomNumberGenerator) {
        let all = words.compactMap { word in Self.letters(of: word).map { (id: word.id, letters: $0) } }
            .sorted { $0.letters.count > $1.letters.count }
        // One kind of writing: strange letters would show where a word lies.
        guard !all.isEmpty, all.count == words.count, Set(words.map(Self.script)).count == 1 else { return nil }
        let directions = [(0, 1), (1, 0), (1, 1), (-1, 1)]
        for _ in 0..<100 {
            var cells = [Character?](repeating: nil, count: size * size)
            var hidden: [Hidden] = []
            // Every direction comes about as often as the others.
            var turns = directions.shuffled(using: &generator)
            for (id, letters) in all {
                turns.append(turns.removeFirst())
                var best: (places: [Place], crossings: Int)?
                for (down, right) in turns {
                    let free = size - letters.count
                    guard free >= 0 else { continue }
                    for _ in 0..<12 {
                        // Only starts from which the word stays inside.
                        let rows = down == 0 ? 0...(size - 1) : down > 0 ? 0...free : (letters.count - 1)...(size - 1)
                        let start = Place(
                            row: .random(in: rows, using: &generator),
                            column: .random(in: right == 0 ? 0...(size - 1) : 0...free, using: &generator)
                        )
                        let places = letters.indices.map { Place(row: start.row + down * $0, column: start.column + right * $0) }
                        var crossings = 0, fits = true
                        for (letter, place) in zip(letters, places) {
                            guard let there = cells[place.row * size + place.column] else { continue }
                            if there == letter { crossings += 1 } else { fits = false; break }
                        }
                        // Lying wholly on another word it would be no word of its own.
                        guard fits, crossings < letters.count else { continue }
                        if best.map({ crossings > $0.crossings }) ?? true { best = (places, crossings) }
                    }
                    if best != nil { break }
                }
                guard let best else { break }
                for (letter, place) in zip(letters, best.places) { cells[place.row * size + place.column] = letter }
                hidden.append(Hidden(id: id, letters: letters, places: best.places))
            }
            guard hidden.count == all.count else { continue }
            // Letters of the words themselves: the learner cannot see by a strange letter where nothing is hidden.
            let filler = all.flatMap(\.letters)
            self.size = size
            self.hidden = hidden
            letters = cells.map { $0 ?? filler.randomElement(using: &generator)! }
            return
        }
        return nil
    }

    // MARK: Finding

    /// The cells from one to the other, or nil when they do not lie on a line.
    func line(from first: Place, to last: Place) -> [Place]? {
        let down = last.row - first.row, right = last.column - first.column
        guard contains(first), contains(last), down == 0 || right == 0 || abs(down) == abs(right) else { return nil }
        let steps = max(abs(down), abs(right))
        return (0...steps).map { Place(row: first.row + down.signum() * $0, column: first.column + right.signum() * $0) }
    }

    /// The line nearest to a finger that is so many cells away from the start; it ends at the edge.
    /// - Parameter held: the line until now. It changes only when the finger is clearly nearer to another one.
    func line(from start: Place, down: Double, right: Double, holding held: [Place] = []) -> [Place] {
        let angle = atan2(down, right)
        var turn = (angle / (.pi / 4)).rounded() * (.pi / 4)
        if held.count >= 3 {
            let old = atan2(Double(held[1].row - held[0].row), Double(held[1].column - held[0].column))
            if abs(remainder(angle - old, 2 * .pi)) < .pi / 4 * 0.7 { turn = old }
        }
        let step = (row: Int(sin(turn).rounded()), column: Int(cos(turn).rounded()))
        let isDiagonal = step.row != 0 && step.column != 0
        let along = (down * sin(turn) + right * cos(turn)) / (isDiagonal ? 2.0.squareRoot() : 1)
        var places = [start]
        while places.count <= Int(max(0, along).rounded()) {
            let next = Place(row: start.row + step.row * places.count, column: start.column + step.column * places.count)
            guard contains(next) else { break }
            places.append(next)
        }
        return places
    }

    /// The word these cells read, from either end. Where it stands does not matter: chance can lay it a second time.
    func word(along line: [Place], notIn found: Set<UUID> = []) -> UUID? {
        guard line.allSatisfy(contains) else { return nil }
        let text = line.map { self[$0] }
        return hidden.first { !found.contains($0.id) && ($0.letters == text || $0.letters == text.reversed()) }?.id
    }
}
