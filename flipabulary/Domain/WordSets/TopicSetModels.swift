import Foundation

enum TopicSetKind: String, Codable, CaseIterable, Sendable {
    case words, phrases
}

enum TopicSetLevel: String, Codable, CaseIterable, Sendable {
    case easy, middle, hard

    var title: String {
        switch self {
        case .easy: "Easy"
        case .middle: "Medium"
        case .hard: "Hard"
        }
    }
}

/// Any language, not only those of the app. One that the system does not know has only the name the learner typed.
struct TopicLanguage: Codable, Hashable, Sendable {
    var code: String?
    private var typedName: String?

    /// Any tag of a stack or of the system: "pt-BR" is Portuguese here, only Chinese keeps its two scripts.
    init(code: String) {
        let language = Locale.Language(identifier: code)
        let base = language.languageCode?.identifier ?? code
        self.code = base == "zh" ? "zh-" + (language.script?.identifier ?? "Hans") : base
    }

    init?(typed: String) {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        typedName = String(name.prefix(40))
    }

    /// As it stands in a sentence of the interface language.
    func nameInLine(in locale: Locale = L10n.locale) -> String {
        code.flatMap { locale.localizedString(forIdentifier: $0) } ?? typedName ?? code ?? ""
    }

    /// With a capital letter, as in a list.
    func name(in locale: Locale = L10n.locale) -> String {
        let name = nameInLine(in: locale)
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    /// What the service is asked for.
    var englishName: String { name(in: Locale(identifier: "en")) }

    /// Every language the system has a name for, in the order of the interface language.
    static func all(in locale: Locale = L10n.locale) -> [TopicLanguage] {
        let scripts = ["zh-Hans", "zh-Hant"]
        let codes = Locale.LanguageCode.isoLanguageCodes.map(\.identifier).filter { code in
            guard code.count == 2, code != "zh", let name = locale.localizedString(forLanguageCode: code) else { return false }
            return name.lowercased() != code
        }
        return (codes + scripts).map(TopicLanguage.init(code:))
            .sorted { $0.name(in: locale).compare($1.name(in: locale), locale: locale) == .orderedAscending }
    }
}

struct TopicSetRequest: Codable, Equatable, Sendable {
    static let topicLimit = 200

    /// The same number again fetches the same set and is not counted twice.
    var id = UUID()
    var kind = TopicSetKind.words
    var topic = ""
    var learned: TopicLanguage?
    var translation: TopicLanguage?
    var level = TopicSetLevel.easy

    var trimmedTopic: String { topic.trimmingCharacters(in: .whitespacesAndNewlines) }

    enum Problem: Equatable { case noTopic, tooLong, noLanguage, sameLanguage }

    var problem: Problem? {
        if trimmedTopic.isEmpty { return .noTopic }
        if trimmedTopic.count > Self.topicLimit { return .tooLong }
        guard let learned, let translation else { return .noLanguage }
        return learned == translation ? .sameLanguage : nil
    }
}

/// Where the words go.
enum TopicSetPlace: Codable, Equatable, Sendable {
    /// The learner may choose another stack; nil makes a new one.
    case open(UUID?)
    case newStack
    /// More words for the stack that was made by topic.
    case sameStack(UUID)

    var stackID: UUID? {
        switch self {
        case .open(let id): id
        case .newStack: nil
        case .sameStack(let id): id
        }
    }

    var isFixed: Bool { if case .open = self { false } else { true } }
}

/// What a stack was made from: "more words" asks for the same again.
struct StackTopic: Codable, Equatable, Sendable {
    var kind: TopicSetKind
    var topic: String
    var level: TopicSetLevel
    var learned: TopicLanguage?
    var translation: TopicLanguage?

    init(_ request: TopicSetRequest) {
        kind = request.kind
        topic = request.trimmedTopic
        level = request.level
        learned = request.learned
        translation = request.translation
    }
}

struct TopicSetLine: Codable, Equatable, Sendable {
    var word: String
    var translation: String
    var example: String
    var exampleTranslation: String
    var phonetic: String
    var partOfSpeech: String

    init(word: String, translation: String, example: String = "", exampleTranslation: String = "", phonetic: String = "", partOfSpeech: String = "") {
        self.word = word
        self.translation = translation
        self.example = example
        self.exampleTranslation = exampleTranslation
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
    }

    /// After the learner has changed it.
    init(_ draft: CardDraft) {
        self.init(
            word: draft.trimmedWord, translation: draft.trimmedTranslation, example: draft.trimmedSourceExample,
            exampleTranslation: draft.translatedExample.nonBlank ?? "", phonetic: draft.phonetic, partOfSpeech: draft.partOfSpeech
        )
    }

    var draft: CardDraft {
        var draft = CardDraft()
        draft.word = word
        draft.translation = translation
        draft.sourceExample = example
        draft.translatedExample = exampleTranslation
        draft.phonetic = phonetic
        draft.partOfSpeech = partOfSpeech
        return draft
    }
}

/// The set on the screen before it is saved. It outlives the app being closed.
struct TopicSet: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var line: TopicSetLine
        var isChosen = true
        var state = Known.new
    }

    /// What the library already has, compared on the phone: the saved words are never sent.
    enum Known: String, Codable, Sendable {
        case new, saved
        /// The word is there with another translation.
        case otherMeaning
    }

    var request: TopicSetRequest
    var title: String
    var items: [Item]
    /// How many came. A narrow topic has fewer than twenty phrases.
    let found: Int
    /// Nil makes a new stack with the title.
    var stackID: UUID?
    /// Without a choice of another stack.
    var isPlaceFixed = false

    /// What the service sent, without lines that cannot be saved and without doubles.
    init(request: TopicSetRequest, title: String, lines: [TopicSetLine], limit: Int = 20) {
        self.request = request
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = String((title.isEmpty ? request.trimmedTopic : title).prefix(60))
        // With accents: "ano" and "año" are two words.
        var seen = Set<String>()
        let items = lines.filter { line in
            line.draft.validateBasic(stackExists: true).isValid && seen.insert(line.draft.trimmedWord.lowercased()).inserted
        }
        .prefix(limit).map { Item(line: $0) }
        self.items = items
        found = items.count
    }

    /// Lines that are known already; a translation may still be missing.
    init(request: TopicSetRequest, title: String, items: [Item]) {
        (self.request, self.title, self.items) = (request, title, items)
        found = items.count
    }

    var chosen: [Item] { items.filter(\.isChosen) }
    var savedCount: Int { items.filter { $0.state == .saved }.count }

    /// Saved words are not ticked; a tick the learner has set stays.
    mutating func compare(with library: [CardDraft.Pair]) {
        let words = Set(library.map(\.word)), library = Set(library)
        for index in items.indices {
            let pair = items[index].line.draft.pair
            let before = items[index].state
            let state: Known = library.contains(pair) ? .saved : words.contains(pair.word) ? .otherMeaning : .new
            items[index].state = state
            if state == .saved, before != .saved { items[index].isChosen = false }
            if state != .saved, before == .saved { items[index].isChosen = true }
        }
    }
}
