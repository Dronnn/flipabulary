import Foundation

/// Which words and translations of a round of Pairs belong together, and which are found.
struct PracticePairs: Equatable {
    private(set) var found: Set<UUID> = []
    /// Whose translation goes with a word, after a word took the equal one of another.
    private var swapped: [UUID: UUID] = [:]

    func owned(by word: UUID) -> UUID { swapped[word] ?? word }
    func isFound(translation: UUID) -> Bool { found.contains { owned(by: $0) == translation } }

    /// The translation of another word is right as well when both words would still have a fitting one.
    func matches(_ word: UUID, _ translation: UUID, of round: [UUID], in pool: PracticePool) -> Bool {
        let own = owned(by: word)
        if own == translation { return true }
        guard let other = round.first(where: { owned(by: $0) == translation }) else { return false }
        func fits(_ word: UUID, _ translation: UUID) -> Bool {
            guard let word = pool.word(word), let other = pool.word(translation) else { return false }
            // Two cells with the same text cannot be told apart, also when their words are from different stacks.
            return word.word == other.word || pool.accepts(word, translationOf: other)
        }
        return fits(word, translation) && fits(other, own)
    }

    mutating func take(_ translation: UUID, for word: UUID, of round: [UUID]) {
        let own = owned(by: word)
        if own != translation, let other = round.first(where: { owned(by: $0) == translation }) {
            swapped[other] = own
            swapped[word] = translation
        }
        found.insert(word)
    }

    /// A word was deleted: whoever needs its translation gets the one it had taken.
    mutating func remove(_ id: UUID, from round: [UUID]) {
        let freed = owned(by: id)
        if let heir = round.first(where: { owned(by: $0) == id }) { swapped[heir] = freed }
        swapped[id] = nil
        found.remove(id)
    }
}
