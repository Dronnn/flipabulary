import Foundation

/// The words of the chosen stacks, for any game. Meanings are compared across the stacks: two of them can hold the same word.
struct GameWords: Sendable {
    let words: [PracticeWord]
    /// Forms two texts are compared in, by the place in `words`.
    private let wordKeys: [Set<String>]
    private let translationKeys: [Set<String>]
    private let places: [UUID: Int]
    private let byWord: [String: [Int]]
    private let byTranslation: [String: [Int]]
    private let stacks: [[Int]]
    private let otherMeanings: [String: Set<String>]

    /// - Parameter others: words that are not played with. What the learner saved on them is right as well.
    init(_ all: [PracticeWord], knowing others: [PracticeWord] = []) {
        let words = all.filter { !$0.word.allSatisfy(\.isWhitespace) && !$0.translation.allSatisfy(\.isWhitespace) }
        self.words = words
        func keys(_ text: String, _ language: String?) -> Set<String> {
            Set((AnswerText.variants(of: text) + [text]).map { AnswerText.key($0, language: language) }).subtracting([""])
        }
        wordKeys = words.map { keys($0.word, $0.wordLanguage) }
        translationKeys = words.map { keys($0.translation, $0.translationLanguage) }
        places = Dictionary(words.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        var byWord: [String: [Int]] = [:]
        for (index, keys) in wordKeys.enumerated() {
            for key in keys { byWord[key, default: []].append(index) }
        }
        self.byWord = byWord
        var byTranslation: [String: [Int]] = [:]
        for (index, keys) in translationKeys.enumerated() {
            for key in keys { byTranslation[key, default: []].append(index) }
        }
        self.byTranslation = byTranslation
        var otherMeanings: [String: Set<String>] = [:]
        for other in others {
            let shared = keys(other.word, other.wordLanguage).filter { byWord[$0] != nil }
            guard !shared.isEmpty else { continue }
            let its = keys(other.translation, other.translationLanguage)
            for key in shared { otherMeanings[key, default: []].formUnion(its) }
        }
        self.otherMeanings = otherMeanings
        stacks = Dictionary(grouping: words.indices, by: { words[$0].stackID }).sorted { $0.key.uuidString < $1.key.uuidString }.map(\.value)
    }

    func word(_ id: UUID) -> PracticeWord? { places[id].map { words[$0] } }

    /// Every translation the learner has saved for this word, on any card.
    private func meanings(_ index: Int) -> Set<String> {
        wordKeys[index].reduce(into: translationKeys[index]) { result, key in
            for other in byWord[key] ?? [] { result.formUnion(translationKeys[other]) }
            if let more = otherMeanings[key] { result.formUnion(more) }
        }
    }

    /// On one board nobody could tell which of the two is meant.
    func collide(_ first: UUID, _ second: UUID) -> Bool {
        guard let first = places[first], let second = places[second] else { return false }
        return !wordKeys[first].isDisjoint(with: wordKeys[second])
            || !meanings(first).isDisjoint(with: translationKeys[second])
            || !meanings(second).isDisjoint(with: translationKeys[first])
    }

    /// Another word has the same translation, so the translation alone does not tell which one is asked for.
    func isAmbiguous(_ id: UUID) -> Bool {
        guard let index = places[id] else { return false }
        return translationKeys[index].contains { key in
            (byTranslation[key] ?? []).contains { wordKeys[$0].isDisjoint(with: wordKeys[index]) }
        }
    }

    /// Words for one board: the same number from every stack as far as it goes, none of them in doubt with another.
    /// - Parameter seen: words of the last games; they come only when there are no others.
    func pick(
        _ count: Int,
        after seen: Set<UUID> = [],
        where fits: (PracticeWord) -> Bool = { _ in true },
        using generator: inout some RandomNumberGenerator
    ) -> [PracticeWord] {
        var best: [PracticeWord] = []
        // One word can shut out two others, so a second order may find more.
        for _ in 0..<8 where best.count < count {
            let picked = pickOnce(count, after: seen, where: fits, using: &generator)
            if picked.count > best.count { best = picked }
        }
        return best
    }

    private func pickOnce(
        _ count: Int, after seen: Set<UUID>, where fits: (PracticeWord) -> Bool, using generator: inout some RandomNumberGenerator
    ) -> [PracticeWord] {
        var queues = stacks.shuffled(using: &generator).map { stack in
            let mixed = stack.shuffled(using: &generator)
            return Array((mixed.filter { seen.contains(words[$0].id) } + mixed.filter { !seen.contains(words[$0].id) }))
        }
        var result: [Int] = [], taken: Set<String> = [], takenMeanings: Set<String> = []
        // Seen ones lie at the bottom of each stack, but a new word of another stack comes before them.
        for allowsSeen in [false, true] {
            var isMoving = true
            while result.count < count, isMoving {
                isMoving = false
                for queue in queues.indices where result.count < count {
                    while let next = queues[queue].last, allowsSeen || !seen.contains(words[next].id) {
                        queues[queue].removeLast()
                        let its = meanings(next)
                        guard fits(words[next]), wordKeys[next].isDisjoint(with: taken), its.isDisjoint(with: takenMeanings) else { continue }
                        taken.formUnion(wordKeys[next])
                        takenMeanings.formUnion(its)
                        result.append(next)
                        isMoving = true
                        break
                    }
                }
            }
        }
        return result.map { words[$0] }.shuffled(using: &generator)
    }

    /// Another language or other letters would give the wrong one away.
    private func looksAlike(_ first: PracticeWord, _ second: PracticeWord) -> Bool {
        if let one = first.translationLanguage, let other = second.translationLanguage { return one == other }
        func letter(_ text: String) -> Character? { text.first(where: \.isLetter) }
        /// Arabic, Thai and others have no script of the grid: their letters lie in one block of 256.
        func block(_ letter: Character?) -> UInt32? { letter?.unicodeScalars.first.map { $0.value >> 8 } }
        let one = letter(first.translation), other = letter(second.translation)
        let script = one.flatMap(WordSearchGrid.Script.init)
        return script == other.flatMap(WordSearchGrid.Script.init) && (script != nil || block(one) == block(other))
    }

    /// Several wrong ones for one question, all different.
    func wrongTranslations(
        _ count: Int, for word: PracticeWord, besides shown: Set<UUID> = [], using generator: inout some RandomNumberGenerator
    ) -> [PracticeWord] {
        var result: [PracticeWord] = [], shown = shown
        while result.count < count, let next = wrongTranslation(for: word, besides: shown, using: &generator) {
            result.append(next)
            shown.insert(next.id)
        }
        return result
    }

    /// A translation that is wrong for this word on every card of the learner. From the same stack where there is one.
    /// - Parameter shown: words whose translations are seen already.
    func wrongTranslation(
        for word: PracticeWord, besides shown: Set<UUID> = [], using generator: inout some RandomNumberGenerator
    ) -> PracticeWord? {
        guard let index = places[word.id] else { return nil }
        let right = shown.compactMap { places[$0] }.reduce(into: meanings(index)) { $0.formUnion(translationKeys[$1]) }
        let own = stacks.first { $0.contains(index) } ?? []
        func candidates(_ from: [Int], _ generator: inout some RandomNumberGenerator) -> [Int] {
            // A few tries are enough in a big stack.
            func isUnfit(_ other: Int) -> Bool { !translationKeys[other].isDisjoint(with: right) || !looksAlike(words[other], word) }
            if from.count > 60 {
                let found = (0..<60).compactMap { _ in from.randomElement(using: &generator) }.filter { !isUnfit($0) }.prefix(5)
                if !found.isEmpty { return Array(found) }
            }
            return Array(from.shuffled(using: &generator).lazy.filter { !isUnfit($0) }.prefix(5))
        }
        var found = candidates(own, &generator)
        if found.isEmpty { found = candidates(Array(words.indices), &generator) }
        // Of like length, or the length gives it away.
        let length = word.translation.count
        return found.min { abs(words[$0].translation.count - length) < abs(words[$1].translation.count - length) }.map { words[$0] }
    }
}
