import Foundation

/// Text typed in the word editor and not saved yet. It outlives the app being closed by iOS.
struct UnsavedWord: Codable, Equatable {
    /// One per open editor: two windows can both have a new word, or the same word, open.
    var id: UUID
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
    private var words: [UUID: UnsavedWord]
    /// Drafts of editors that are open now. Another window must not take them.
    private var inUse: Set<UUID> = []

    init(defaults: UserDefaults = .standard, reset: Bool = false) {
        self.defaults = defaults
        if reset { defaults.removeObject(forKey: Self.storageKey) }
        let saved = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([UnsavedWord].self, from: $0) } ?? []
        words = Dictionary(saved.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    }

    /// The newest text left behind by an editor that is gone.
    var latest: UnsavedWord? { abandoned.max { $0.date < $1.date } }

    private var abandoned: [UnsavedWord] { words.values.filter { !inUse.contains($0.id) } }

    /// Hands the text left behind for this word to the editor that opens it now.
    func take(cardID: UUID?) -> UnsavedWord? {
        let word = abandoned.filter { $0.cardID == cardID }.max { $0.date < $1.date }
        if let word { inUse.insert(word.id) }
        return word
    }

    func save(_ word: UnsavedWord) {
        inUse.insert(word.id)
        words[word.id] = word
        write()
    }

    /// The word itself is gone, the text is not: it becomes a new word.
    func detach(_ id: UUID) {
        words[id]?.cardID = nil
        words[id]?.opened = CardDraft()
        write()
    }

    /// Its editor is gone, the text stays for the next one.
    func release(_ id: UUID) {
        inUse.remove(id)
    }

    func remove(_ id: UUID) {
        inUse.remove(id)
        guard words.removeValue(forKey: id) != nil else { return }
        write()
    }

    private func write() {
        defaults.set(try? JSONEncoder().encode(Array(words.values)), forKey: Self.storageKey)
    }
}
