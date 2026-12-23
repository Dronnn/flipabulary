import Foundation

enum SearchNormalizer {
    static func normalize(_ string: String) -> String {
        string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .precomposedStringWithCanonicalMapping
    }
}

struct LibraryAggregate: Equatable, Sendable {
    var saved = 0
    var new = 0
    var learning = 0
    var learned = 0
    var difficult = 0

    mutating func add(_ card: CardDisplayModel) {
        saved += 1
        switch card.lifecycle {
        case .new: new += 1
        case .learning: learning += 1
        case .learned: learned += 1
        }
        if card.isDifficult { difficult += 1 }
    }

    func summary(due: Int) -> LibrarySummary {
        LibrarySummary(
            saved: saved,
            due: due,
            new: new,
            learning: learning,
            learned: learned,
            difficult: difficult
        )
    }

    var categories: [CategorySummary] {
        [
            CategorySummary(filter: .new, count: new),
            CategorySummary(filter: .learning, count: learning),
            CategorySummary(filter: .learned, count: learned),
            CategorySummary(filter: .difficult, count: difficult)
        ]
    }
}

/// Pre-sorted card data with normalized search keys and per-stack counts.
/// Build it once when library data changes; filtering then never re-normalizes
/// or re-sorts the library on every render or keystroke.
struct CardListIndex: Sendable {
    struct Entry: Sendable {
        var card: CardDisplayModel
        var searchKey: Data

        func matches(_ query: Data) -> Bool {
            searchKey.range(of: query) != nil
        }
    }

    let entries: [Entry]
    let all: LibraryAggregate
    let byStack: [UUID: LibraryAggregate]

    init(cards: [CardDisplayModel] = []) {
        let sorted = cards.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        self.init(entries: sorted.map { card in
            let searchKey = ([card.word, card.translation] + card.tagNames)
                .map(SearchNormalizer.normalize)
                .joined(separator: "\u{1f}")
            return Entry(card: card, searchKey: Data(searchKey.utf8))
        })
    }

    private init(entries: [Entry]) {
        self.entries = entries
        var all = LibraryAggregate()
        var byStack: [UUID: LibraryAggregate] = [:]
        for entry in entries {
            all.add(entry.card)
            byStack[entry.card.stackID, default: LibraryAggregate()].add(entry.card)
        }
        self.all = all
        self.byStack = byStack
    }

    func aggregate(stackID: UUID?) -> LibraryAggregate {
        guard let stackID else { return all }
        return byStack[stackID] ?? LibraryAggregate()
    }

    func removing(cardID: UUID) -> CardListIndex {
        CardListIndex(entries: entries.filter { $0.card.id != cardID })
    }

    /// The words of a set in the order of the set.
    func cards(ids: [UUID], search: String) -> [CardDisplayModel] {
        let query = SearchNormalizer.normalize(search)
        let wanted = Set(ids)
        let found = entries.filter { wanted.contains($0.card.id) && (query.isEmpty || $0.matches(Data(query.utf8))) }
        let byID = Dictionary(found.map { ($0.card.id, $0.card) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    func filter(
        stackID: UUID?,
        filter: CardFilter,
        search: String,
        limit: Int? = nil
    ) -> [CardDisplayModel] {
        let normalizedSearch = SearchNormalizer.normalize(search)
        let query = normalizedSearch.isEmpty ? nil : Data(normalizedSearch.utf8)
        var result: [CardDisplayModel] = []
        result.reserveCapacity(min(limit ?? entries.count, entries.count))
        for entry in entries {
            if let stackID, entry.card.stackID != stackID { continue }
            guard filter.matches(lifecycle: entry.card.lifecycle, isDifficult: entry.card.isDifficult) else { continue }
            if let query, !entry.matches(query) { continue }
            result.append(entry.card)
            if let limit, result.count >= limit { break }
        }
        return result
    }
}

extension Double {
    static func ratio(_ count: Int, of total: Int) -> Double { total > 0 ? Double(count) / Double(total) : 0 }
}
