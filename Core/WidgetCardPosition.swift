import Foundation

/// Where one card stopped. Cards with different words go on independently.
struct WidgetCardPosition: Codable, Equatable, Sendable {
    var last: UUID?
    var place = LockScreenDeck.Place()
    /// Counts the turns: the card always turns on in the same direction.
    var turns = 0

    var showsBack: Bool { turns % 2 == 1 }

    private static func key(_ source: LockScreenSource) -> String { "flipabulary.card." + source.text }

    static func load(_ source: LockScreenSource, _ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) -> Self {
        defaults?.data(forKey: key(source)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    func save(_ source: LockScreenSource, _ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) {
        defaults?.set(try? JSONEncoder().encode(self), forKey: Self.key(source))
    }

    /// The word on the card. The one shown last stays, also when the library changed around it.
    func card(in deck: inout LockScreenDeck) -> WidgetCardSnapshot? {
        let round = deck.cards(at: .init(round: place.round), count: .max)
        return round.first { $0.id == last } ?? deck.cards(at: place, count: 1).first ?? round.first
    }

    /// The word to show. When another one had to take the place of a deleted or learned word, it shows its front.
    mutating func settle(in deck: inout LockScreenDeck) -> WidgetCardSnapshot? {
        let card = card(in: &deck)
        if card?.id != last, showsBack { turns += 1 }
        last = card?.id
        return card
    }

    mutating func turn(in deck: inout LockScreenDeck) {
        guard settle(in: &deck) != nil else { return }
        turns += 1
    }

    mutating func goOn(in deck: inout LockScreenDeck) {
        place = deck.place(after: settle(in: &deck)?.id, at: place, count: 1)
        last = deck.cards(at: place, count: 1).first?.id
        // The next word shows its front without turning back through the old one.
        turns += showsBack ? 1 : 0
    }
}

extension WidgetSnapshot {
    func cardDeck(_ source: LockScreenSource) -> LockScreenDeck? {
        LockScreenDeck(snapshot: self, source: source, words: .unlearned, order: .shuffled, at: .now)
    }
}
