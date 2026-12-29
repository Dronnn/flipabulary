import Foundation

enum ImportFormat: String, Sendable {
    case csv
    case anki
}

struct ImportedCard: Equatable, Sendable {
    var word: String
    var translation: String
    var example: String?
    var translatedExample: String?
    var phonetic: String?
    var partOfSpeech: String?
    var tags: [String]
    /// Out of a file of this app. Joined stacks can have longer examples than the editor takes.
    var isOwn = false
}

extension ImportedCard {
    var draft: CardDraft {
        var draft = CardDraft()
        draft.word = word
        draft.translation = translation
        draft.sourceExample = example ?? ""
        draft.translatedExample = translatedExample ?? ""
        return draft
    }

    /// The four texts of the small editor; tags and part of speech stay.
    func changed(by draft: CardDraft) -> ImportedCard {
        var card = self
        // The transcription belongs to the word that came.
        if card.word != draft.trimmedWord { card.phonetic = nil }
        card.word = draft.trimmedWord
        card.translation = draft.trimmedTranslation
        card.example = draft.trimmedSourceExample.nonBlank
        card.translatedExample = draft.translatedExample.trimmingCharacters(in: .whitespacesAndNewlines).nonBlank
        return card
    }

    /// Without empty ones and repeats, none longer than a tag may be.
    static func cleanTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Imported cards follow the editor rules, so every imported card can be edited and saved later.
    /// Cards that do not fit are skipped and counted, never cut.
    var fitsCardLimits: Bool {
        var draft = draft
        // A word alone is kept apart until it has a translation.
        if translation.isEmpty { draft.translation = "-" }
        let validation = draft.validateBasic(stackExists: true)
        return validation.wordError == nil
            && validation.translationError == nil
            && (isOwn || validation.sourceExampleError == nil && validation.translatedExampleError == nil)
    }
}

struct ImportedDeck: Equatable, Sendable {
    var name: String
    var cards: [ImportedCard]
    /// Words without a translation: no cards yet.
    var untranslated: [ImportedCard] = []

    init(name: String, cards: [ImportedCard], untranslated: [ImportedCard] = []) {
        self.name = name
        self.cards = cards
        self.untranslated = untranslated
    }

    init(name: String, all: [ImportedCard]) {
        self.init(name: name, cards: all.filter { !$0.translation.isEmpty }, untranslated: all.filter(\.translation.isEmpty))
    }

    /// One line that fits the limit, never empty.
    static func cleanName(_ raw: String) -> String {
        let name = raw.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return String((name.isEmpty ? L10n.text("Imported words") : name).prefix(60))
    }

    /// A stack name that fits the limit. Two decks never share one, or their words would end up in one stack.
    static func stackName(for raw: String, avoiding used: inout Set<String>) -> String {
        // Subdecks differ at the end of the name, so a long one loses its beginning.
        let base = raw.count <= 60 ? raw : "…" + raw.suffix(59)
        var unique = base
        var number = 2
        while !used.insert(SearchNormalizer.normalize(unique)).inserted {
            unique = "\(base.prefix(55)) \(number)"
            number += 1
        }
        return unique
    }
}

struct ImportPlan: Equatable, Sendable, Identifiable {
    var format: ImportFormat
    var sourceName: String
    var decks: [ImportedDeck]
    /// Rows without a translation are among them.
    var skippedRows: Int
    var usesDeckNames: Bool
    /// The learner lets the AI find the translations of the words that have none.
    var keepsUntranslated = false

    var id: String {
        "\(format.rawValue)-\(sourceName)-\(totalCards)-\(decks.count)"
    }

    var totalCards: Int {
        decks.reduce(0) { $0 + $1.cards.count }
    }

    /// For a stack that is made by this import.
    var wordLanguageCode: String?
    var translationLanguageCode: String?

    var untranslatedCount: Int { decks.reduce(0) { $0 + $1.untranslated.count } }

    /// The name the learner chose for a new stack; otherwise the name of the first deck.
    var newStackName: String?

    var suggestedStackName: String {
        newStackName ?? decks.first?.name ?? L10n.text("Imported words")
    }
}

struct ImportSummary: Equatable, Sendable {
    var imported: Int
    var skipped: Int
    var stacks: [String]
    /// Words that wait for a translation, by stack.
    var waiting: [UUID: [WaitingWord]] = [:]
    /// What this import made, to take it back.
    var stackIDs: Set<UUID> = []
    var cardIDs: Set<UUID> = []
    var newStackIDs: Set<UUID> = []
    /// Stacks that had no languages before.
    var newLanguages: [UUID: [String?]] = [:]
}

enum ImportExportError: Error, Equatable {
    case unreadableFile
    case invalidCSV
    case noValidRows
    case modernAnki
    case invalidAnki
    case unsupportedArchive
}
