import Foundation

/// Text typed in the word editor and not saved yet. It outlives the app being closed by iOS.
struct UnsavedWord: Codable, Equatable {
    /// Nil for a new word.
    var cardID: UUID?
    /// What the editor showed when it was opened, to tell typed changes from the saved word.
    var opened: CardDraft
    var draft: CardDraft
    var date: Date
}

@MainActor
final class DraftStore {
    static let storageKey = "flipabulary.unsavedWords.v1"

    private let defaults: UserDefaults
    /// By target: windows can have different words open.
    private var words: [String: UnsavedWord]

    init(defaults: UserDefaults = .standard, reset: Bool = false) {
        self.defaults = defaults
        if reset { defaults.removeObject(forKey: Self.storageKey) }
        words = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([String: UnsavedWord].self, from: $0) } ?? [:]
    }

    var latest: UnsavedWord? { words.values.max { $0.date < $1.date } }

    func word(cardID: UUID?) -> UnsavedWord? { words[Self.key(cardID)] }

    func save(_ word: UnsavedWord) {
        words[Self.key(word.cardID)] = word
        write()
    }

    func remove(cardID: UUID?) {
        guard words.removeValue(forKey: Self.key(cardID)) != nil else { return }
        write()
    }

    private func write() {
        defaults.set(try? JSONEncoder().encode(words), forKey: Self.storageKey)
    }

    private static func key(_ cardID: UUID?) -> String { cardID?.uuidString ?? "new" }
}
