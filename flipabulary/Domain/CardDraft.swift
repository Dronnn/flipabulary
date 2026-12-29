import Foundation

/// A word in the editor, not saved yet.
struct CardDraft: Codable, Equatable, Sendable {
    static let exampleLimit = 2_000

    var word: String = ""
    var sourceExample: String = ""
    var translation: String = ""
    var translatedExample: String = ""
    var phonetic: String = ""
    var partOfSpeech: String = ""
    var stackID: UUID?
    var tagNames: [String] = []
    /// The learner's own voice.
    var recording: Data?

    init() {}

    init(card: VocabularyCard) {
        word = card.word
        sourceExample = card.sourceExample ?? ""
        translation = card.translation
        translatedExample = card.translatedExample ?? ""
        phonetic = card.phonetic ?? ""
        partOfSpeech = card.partOfSpeech ?? ""
        stackID = card.stack?.id
        tagNames = card.tags.map(\.name).sorted()
        recording = card.recording
    }

    /// Both examples of one word, each on its own line, unless one already holds the other. Nothing is cut: if
    /// the two together are too long, the editor asks to shorten them at the next change.
    static func joinedExamples(_ first: String?, _ second: String?) -> String? {
        guard let first = first.nonBlank else { return second.nonBlank }
        guard let second = second.nonBlank, !first.contains(second) else { return first }
        if second.contains(first) { return second }
        return first + "\n" + second
    }

    /// The same word may be open in two windows. Fields not touched here take what was saved meanwhile.
    func rebased(from opened: CardDraft, onto saved: CardDraft) -> CardDraft {
        var result = self
        func update<Value: Equatable>(_ field: WritableKeyPath<CardDraft, Value>) {
            if self[keyPath: field] == opened[keyPath: field] { result[keyPath: field] = saved[keyPath: field] }
        }
        update(\.word)
        update(\.sourceExample)
        update(\.translation)
        update(\.translatedExample)
        update(\.phonetic)
        update(\.partOfSpeech)
        update(\.stackID)
        update(\.recording)
        // Recorded here for a word that has become another one in the other window: the voice would say the old word.
        if word == opened.word, SearchNormalizer.normalize(saved.word) != SearchNormalizer.normalize(opened.word) { result.recording = saved.recording }
        // Tags add up: one window may add one and the other window another.
        result.tagNames = saved.tagNames.filter { !opened.tagNames.contains($0) || tagNames.contains($0) }
            + tagNames.filter { !opened.tagNames.contains($0) }
        result.tagNames = result.normalizedTagNames
        return result
    }

    /// Both windows changed the pair, and not into two spellings of one: with the word or the translation in common it is
    /// a correction, and the last one counts. Otherwise one would be lost, or half of each make a pair nobody has written.
    func isAnotherWord(than saved: CardDraft, opened: CardDraft) -> Bool {
        let mine = pair, theirs = saved.pair, before = opened.pair
        // In common means letter by letter: "si" and "sí" are two words.
        return mine != before && theirs != before && trimmedWord != saved.trimmedWord && trimmedTranslation != saved.trimmedTranslation
    }

    /// Only what was typed or recorded since the editor opened. The rest belongs to the word it showed.
    func changes(since opened: CardDraft) -> CardDraft {
        var result = self
        for field in [\CardDraft.sourceExample, \.translatedExample, \.phonetic, \.partOfSpeech]
        where self[keyPath: field] == opened[keyPath: field] {
            result[keyPath: field] = ""
        }
        if recording == opened.recording { result.recording = nil }
        result.tagNames = tagNames.filter { !opened.tagNames.contains($0) }
        return result
    }

    /// Keeps what this draft has and takes the rest from another draft of the same word.
    func filled(from other: CardDraft) -> CardDraft {
        func pick(_ own: String, _ typed: String) -> String {
            own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? typed : own
        }
        var result = self
        result.sourceExample = Self.joinedExamples(sourceExample, other.sourceExample) ?? ""
        result.translatedExample = Self.joinedExamples(translatedExample, other.translatedExample) ?? ""
        result.phonetic = pick(phonetic, other.phonetic)
        result.partOfSpeech = pick(partOfSpeech, other.partOfSpeech)
        result.recording = recording ?? other.recording
        result.tagNames = tagNames + other.tagNames
        result.tagNames = result.normalizedTagNames
        return result
    }

    var trimmedWord: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedTranslation: String { translation.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedSourceExample: String { sourceExample.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedTranslatedExample: String { translatedExample.trimmingCharacters(in: .whitespacesAndNewlines) }

    var normalizedTagNames: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for name in tagNames {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = SearchNormalizer.normalize(trimmed)
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }
}

extension CardDraft {
    /// Compared as the learner reads them: case, accents and width do not count.
    struct Pair: Hashable, Sendable {
        let word: String
        let translation: String

        init(_ word: String, _ translation: String) {
            self.word = SearchNormalizer.normalize(word)
            self.translation = SearchNormalizer.normalize(translation)
        }

        init(_ card: VocabularyCard) { self.init(card.word, card.translation) }

        var isComplete: Bool { !word.isEmpty && !translation.isEmpty }
        var reversed: Pair { Pair(translation, word) }
    }

    var pair: Pair { Pair(word, translation) }

    func validateBasic(stackExists: Bool) -> CardValidation {
        var result = CardValidation.valid
        if trimmedWord.isEmpty {
            result.wordError = L10n.text("Enter a word.")
        } else if trimmedWord.count > 200 {
            result.wordError = L10n.format("Use %lld fewer characters.", trimmedWord.count - 200)
        }
        if trimmedTranslation.isEmpty {
            result.translationError = L10n.text("Enter a translation.")
        } else if trimmedTranslation.count > 200 {
            result.translationError = L10n.format("Use %lld fewer characters.", trimmedTranslation.count - 200)
        }
        if trimmedSourceExample.count > Self.exampleLimit {
            result.sourceExampleError = L10n.text("Examples are limited to 2,000 characters.")
        }
        if trimmedTranslatedExample.count > Self.exampleLimit {
            result.translatedExampleError = L10n.text("Examples are limited to 2,000 characters.")
        }
        if !stackExists {
            result.stackError = L10n.text("Choose a stack.")
        }
        if normalizedTagNames.contains(where: { $0.count > 60 }) {
            result.tagError = L10n.text("Tag names are limited to 60 characters.")
        }
        return result
    }
}

struct CardValidation: Equatable, Sendable {
    var wordError: String?
    var translationError: String?
    var sourceExampleError: String?
    var translatedExampleError: String?
    var stackError: String?
    var tagError: String?

    static let valid = CardValidation()

    var isValid: Bool { self == .valid }
}
