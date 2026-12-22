import Foundation

/// The words a practice is taken from.
enum PracticeScope: Hashable, Sendable {
    case all
    case stack(UUID)
    case wordSet(UUID)
    case difficult
    case mistakes
    /// The words of a finished review. They are asked even when just learned.
    case words([UUID])
}

/// The library as the setup shows it.
struct PracticeLibrary {
    var cards: [CardDisplayModel] = []
    var sets: [WidgetWordSet] = []
    var mistakes: Set<UUID> = []

    func cards(in scope: PracticeScope) -> [CardDisplayModel] {
        switch scope {
        case .all: cards
        case .stack(let id): cards.filter { $0.stackID == id }
        case .wordSet(let id): cards(ids: sets.first { $0.id == id }?.cardIDs ?? [])
        case .difficult: cards.filter(\.isDifficult)
        case .mistakes: cards.filter { mistakes.contains($0.id) }
        case .words(let ids): cards(ids: ids)
        }
    }

    private func cards(ids: [UUID]) -> [CardDisplayModel] {
        let ids = Set(ids)
        return cards.filter { ids.contains($0.id) }
    }
}
