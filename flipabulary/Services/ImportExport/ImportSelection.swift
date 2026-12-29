import Foundation

/// What the learner has decided about the words of a list: corrected, taken out, and who translates the rest.
struct ImportSelection: Equatable, Sendable {
    /// For the words that came without a translation.
    enum Way: Sendable { case skip, phone, ai }

    struct Row: Hashable, Identifiable, Sendable {
        let deck: Int
        let card: Int
        /// Came without a translation.
        var isAlone = false

        var id: Row { self }
    }

    /// With the corrections made here.
    private(set) var plan: ImportPlan
    var way = Way.skip
    /// Words that came alone and have a translation now, by the phone or by hand.
    private(set) var translated: [Row: ImportedCard] = [:]
    /// Taken out by hand; a tap brings them back.
    private(set) var left: Set<Row> = []
    /// Corrected by hand: neither another stack nor another way throws them away.
    private(set) var corrected: Set<Row> = []
    /// Another number after every change of the words.
    private(set) var version = 0

    init(plan: ImportPlan) { self.plan = plan }

    var hasChanges: Bool { !corrected.isEmpty || !left.isEmpty }

    mutating func leaveOut(_ row: Row) {
        left.insert(row)
        version += 1
    }

    mutating func putBack(_ row: Row) {
        left.remove(row)
        version += 1
    }

    mutating func correct(_ row: Row, to card: ImportedCard) {
        corrected.insert(row)
        if row.isAlone { translated[row] = card } else { plan.decks[row.deck].cards[row.card] = card }
        version += 1
    }

    /// Many at once: one by one every single one costs a copy of them all.
    mutating func add(_ translations: [Row: ImportedCard]) {
        translated.merge(translations) { mine, _ in mine }
        version += 1
    }

    /// Other languages: only what was written by hand stays.
    mutating func forgetTranslations() {
        translated = translated.filter { corrected.contains($0.key) }
        version += 1
    }

    /// The card a word that came alone becomes; nil when it is left out or left to the AI.
    func card(for row: Row) -> ImportedCard? {
        switch way {
        case .skip: nil
        case .phone: translated[row]
        case .ai: corrected.contains(row) ? translated[row] : nil
        }
    }

    /// The words that still need the phone, by deck.
    func missing(in deck: Int) -> [Row] {
        plan.decks[deck].untranslated.indices.map { Row(deck: deck, card: $0, isAlone: true) }.filter { translated[$0] == nil }
    }

    /// How many cards the AI is asked for.
    var askedOfAI: Int {
        plan.untranslatedCount - corrected.union(left).count(where: \.isAlone)
    }

    /// Words that come in, by deck; repeats are still among them.
    var counts: [Int] {
        var counts = plan.decks.map { $0.cards.count + (way == .ai ? $0.untranslated.count : 0) }
        if way == .phone { translated.keys.forEach { counts[$0.deck] += 1 } }
        for row in left where !row.isAlone || way == .ai || (way == .phone && translated[row] != nil) { counts[row.deck] -= 1 }
        return counts
    }

    /// What is imported: without the words taken out, those with a new translation among the others of their deck.
    var chosen: ImportPlan {
        var chosen = plan
        chosen.keepsUntranslated = way == .ai
        for index in plan.decks.indices {
            let deck = plan.decks[index]
            if left.contains(where: { $0.deck == index && !$0.isAlone }) {
                chosen.decks[index].cards = deck.cards.indices.filter { !left.contains(Row(deck: index, card: $0)) }.map { deck.cards[$0] }
            }
            guard way != .skip else { continue }
            var rest: [ImportedCard] = []
            for (place, word) in deck.untranslated.enumerated() {
                let row = Row(deck: index, card: place, isAlone: true), card = card(for: row)
                if left.contains(row), way == .ai || card != nil {
                    chosen.skippedRows -= 1
                } else if let card {
                    chosen.decks[index].cards.append(card)
                    chosen.skippedRows -= 1
                } else {
                    rest.append(word)
                }
            }
            chosen.decks[index].untranslated = rest
        }
        return chosen
    }
}

/// What a stack has already, and what this import has brought. The preview counts with it, the import writes with it.
struct ImportFilter {
    private var pairs: Set<CardDraft.Pair>
    private var words: Set<String>

    init(cards: [VocabularyCard], waiting: [WaitingWord]) {
        pairs = Set(cards.map(CardDraft.Pair.init))
        // "si" and "sí" are two words.
        words = Set(cards.map { $0.word.lowercased() }).union(waiting.map { $0.line.word.lowercased() })
    }

    /// False when the pair is there already or does not fit into a card.
    mutating func takes(_ card: ImportedCard) -> Bool {
        guard card.fitsCardLimits, pairs.insert(CardDraft.Pair(card.draft.trimmedWord, card.draft.trimmedTranslation)).inserted else { return false }
        words.insert(card.draft.trimmedWord.lowercased())
        return true
    }

    /// For a word alone: it waits for its translation.
    mutating func keeps(_ card: ImportedCard) -> Bool { words.insert(card.word.lowercased()).inserted }
}
