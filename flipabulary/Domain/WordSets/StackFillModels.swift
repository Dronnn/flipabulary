import Foundation

/// What the learner can have filled in for a whole stack.
enum StackFillPart: String, Codable, CaseIterable, Sendable {
    /// Only for words that came without one.
    case translation
    case example, phonetic, partOfSpeech

    var texts: [CardText] {
        switch self {
        case .translation: [.translation]
        case .example: [.example, .exampleTranslation]
        case .phonetic: [.phonetic]
        case .partOfSpeech: [.partOfSpeech]
        }
    }

    func isMissing(in line: TopicSetLine) -> Bool { texts.contains { line[keyPath: $0.inLine].isEmpty } }
}

/// A word from an import that has no translation yet. It becomes a card when it has one.
struct WaitingWord: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var line: TopicSetLine
    var tags: [String] = []
}

/// The cards of a stack on their way to the AI and back. Nothing in the stack changes before the learner has looked at them.
struct StackFillRun: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Identifiable, Sendable {
        enum State: String, Codable, Sendable { case waiting, filled, unknown }

        /// The card, or the waiting word.
        let id: UUID
        var isNew = false
        var tags: [String] = []
        /// As it was when the run began.
        let asked: TopicSetLine
        var state = State.waiting
        var suggestion: String?
        /// Only texts that were empty; more than one when the word has several meanings.
        var meanings: [TopicSetLine] = []
        var chosen = 0
        /// Changed by the learner, with all texts of the card.
        var edited: TopicSetLine?
        var isChosen = true

        /// The card as it will be.
        var line: TopicSetLine {
            if let edited { return edited }
            guard meanings.indices.contains(chosen) else { return asked }
            return asked.filled(with: meanings[chosen])
        }

        var isReady: Bool { state == .filled || edited != nil }
    }

    /// The same number again fetches the same answer and is not counted twice.
    var requestID = UUID()
    let learned: TopicLanguage
    let translation: TopicLanguage
    var parts: [StackFillPart]
    var items: [Item]
    /// The languages of the stack when the run began, to notice newer ones.
    var stackLanguages: [String?]?

    static let partSize = 20

    var waiting: [Item] { items.filter { $0.state == .waiting } }
    var doneCount: Int { items.count - waiting.count }
    var ready: [Item] { items.filter(\.isReady) }
    var chosen: [Item] { ready.filter(\.isChosen) }

    /// New words come alone: they are asked for all texts, the price is the same.
    var nextPart: ArraySlice<Item> {
        let isNew = waiting.first?.isNew
        return waiting.filter { $0.isNew == isNew }.prefix(Self.partSize)
    }

    var nextRequest: CardFillRequest? {
        let part = nextPart
        guard let first = part.first else { return nil }
        return CardFillRequest(
            id: requestID, learned: learned, translation: translation, cards: part.map { .init(id: $0.id, line: $0.asked) },
            wanted: first.isNew ? CardText.allCases : parts.flatMap(\.texts)
        )
    }

    /// The run of a stack that has become part of this one. What has come stays whatever the languages are;
    /// what still waits is asked in the languages of this run, so it comes along only when they are the same.
    func joined(with other: StackFillRun) -> StackFillRun {
        let known = Set(items.map(\.id)), isSame = learned == other.learned && translation == other.translation
        var run = self
        run.items += other.items.filter { !known.contains($0.id) && (isSame || $0.isReady) }
        run.parts = StackFillPart.allCases.filter { parts.contains($0) || other.parts.contains($0) }
        run.requestID = UUID()
        return run
    }

    /// False when no card was left for some of them.
    mutating func take(_ cards: [FilledCard]) -> Bool {
        let answers = Dictionary(cards.map { ($0.id, $0) }) { first, _ in first }
        let asked = Set(nextPart.map(\.id))
        var isEnough = true
        for index in items.indices where asked.contains(items[index].id) {
            let answer = answers[items[index].id]
            switch answer?.state {
            case .over:
                isEnough = false
            case .filled where answer?.meanings.isEmpty == false:
                items[index].state = .filled
                items[index].meanings = answer?.meanings ?? []
            default:
                items[index].state = .unknown
                items[index].suggestion = answer?.suggestion
            }
        }
        requestID = UUID()
        return isEnough
    }
}

extension TopicSetLine {
    /// Texts that are there stay.
    func filled(with other: TopicSetLine) -> TopicSetLine {
        func text(_ path: KeyPath<TopicSetLine, String>) -> String { self[keyPath: path].isEmpty ? other[keyPath: path] : self[keyPath: path] }
        return TopicSetLine(
            word: text(\.word), translation: text(\.translation), example: text(\.example),
            exampleTranslation: text(\.exampleTranslation), phonetic: text(\.phonetic), partOfSpeech: text(\.partOfSpeech)
        )
    }
}

/// What was written into the stack, to take it back.
struct StackFillResult: Equatable, Sendable {
    struct Written: Equatable, Sendable {
        let before: TopicSetLine
        let after: TopicSetLine
    }

    let stackID: UUID
    var changed: [UUID: Written] = [:]
    /// New cards by the waiting words they were made of.
    var created: [UUID: WaitingWord] = [:]
    /// As they were written.
    var createdLines: [UUID: TopicSetLine] = [:]
    let parts: [StackFillPart]
    /// Changed, deleted or already there meanwhile: these texts had no place any more.
    var leftOut = 0
    /// The languages of the stack before and after, by their codes.
    var languagesBefore: [String?] = []
    var languagesAfter: [String?] = []

    var count: Int { changed.count + created.count }
    var cardIDs: [UUID] { Array(changed.keys) + created.keys }
}
