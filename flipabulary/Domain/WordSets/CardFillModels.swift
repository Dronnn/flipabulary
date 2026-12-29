import Foundation

/// The texts of a card that the AI can fill in.
enum CardText: String, Codable, CaseIterable, Sendable {
    case word, translation, example, exampleTranslation, phonetic, partOfSpeech

    var inDraft: WritableKeyPath<CardDraft, String> {
        switch self {
        case .word: \.word
        case .translation: \.translation
        case .example: \.sourceExample
        case .exampleTranslation: \.translatedExample
        case .phonetic: \.phonetic
        case .partOfSpeech: \.partOfSpeech
        }
    }

    var inLine: KeyPath<TopicSetLine, String> {
        switch self {
        case .word: \.word
        case .translation: \.translation
        case .example: \.example
        case .exampleTranslation: \.exampleTranslation
        case .phonetic: \.phonetic
        case .partOfSpeech: \.partOfSpeech
        }
    }
}

extension CardDraft {
    func isBlank(_ text: CardText) -> Bool { self[keyPath: text.inDraft].nonBlank == nil }
}

struct CardFillRequest: Equatable, Sendable {
    /// A repeat under the same number is not counted twice.
    var id = UUID()
    var learned: TopicLanguage
    var translation: TopicLanguage
    var cards: [Card]
    var wanted = CardText.allCases

    struct Card: Encodable, Equatable, Sendable {
        /// Counted once a day, also in another request.
        let id: UUID
        let line: TopicSetLine

        private enum Key: CodingKey { case id }

        func encode(to encoder: Encoder) throws {
            try line.encode(to: encoder)
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(id, forKey: .id)
        }
    }
}

struct FilledCard: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        case filled, misspelt, unknown
        /// No card was left for it.
        case over
    }

    var id: UUID
    var state: State
    var suggestion: String?
    /// Only texts that were empty. More than one when the word has several meanings.
    var meanings: [TopicSetLine] = []
}

struct CardFillAnswer: Codable, Equatable, Sendable {
    var cards: [FilledCard]
    /// Cards left after this request.
    var cardsLeft: Int
}

/// What the AI wrote into the open card. What the learner typed always wins.
struct CardFilling: Equatable, Sendable {
    let asked: CardDraft
    let meanings: [TopicSetLine]
    private(set) var chosen = 0
    private var written: [CardText: String] = [:]

    init(asked: CardDraft, meanings: [TopicSetLine]) {
        self.asked = asked
        self.meanings = meanings
    }

    /// Still as the AI wrote it.
    func isWritten(_ text: CardText, in draft: CardDraft) -> Bool {
        written[text] != nil && written[text] == draft[keyPath: text.inDraft]
    }

    func isAnyWritten(in draft: CardDraft) -> Bool { CardText.allCases.contains { isWritten($0, in: draft) } }

    mutating func choose(_ index: Int, in draft: inout CardDraft) {
        guard meanings.indices.contains(index) else { return }
        chosen = index
        for text in CardText.allCases {
            guard draft.isBlank(text) || isWritten(text, in: draft) else { continue }
            let value = isOfAnotherSentence(text, in: draft) ? "" : meanings[index][keyPath: text.inLine]
            draft[keyPath: text.inDraft] = value
            written[text] = value.isEmpty ? nil : value
        }
    }

    mutating func undo(in draft: inout CardDraft) {
        for text in CardText.allCases where isWritten(text, in: draft) { draft[keyPath: text.inDraft] = "" }
        written = [:]
    }

    /// The learner wrote an example of their own meanwhile: the other half of ours does not belong to it.
    private func isOfAnotherSentence(_ text: CardText, in draft: CardDraft) -> Bool {
        let other: CardText
        switch text {
        case .example: other = .exampleTranslation
        case .exampleTranslation: other = .example
        default: return false
        }
        return !draft.isBlank(other) && !isWritten(other, in: draft) && draft[keyPath: other.inDraft] != asked[keyPath: other.inDraft]
    }
}
