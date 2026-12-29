import Foundation

/// Ready English words, free for everybody.
enum LibraryCollection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case first, spoken, a1, a2, b1, cafe, shopping, airport, verbs, things, adjectives, questions

    var id: String { rawValue }

    static let levels: [LibraryCollection] = [.a1, .a2, .b1]
    static let situations: [LibraryCollection] = [.cafe, .shopping, .airport]
    static let kinds: [LibraryCollection] = [.verbs, .things, .adjectives, .questions]

    var title: String {
        switch self {
        case .first: "First words"
        case .spoken: "Everyday phrases"
        case .a1: "Beginner"
        case .a2: "Elementary"
        case .b1: "Intermediate"
        case .cafe: "At the café"
        case .shopping: "At the shop"
        case .airport: "At the airport"
        case .verbs: "Verbs"
        case .things: "Things"
        case .adjectives: "Adjectives"
        case .questions: "Questions"
        }
    }

    /// The name of its stack: "Beginner" alone would say nothing there.
    var stackTitle: String { Self.levels.contains(self) ? rawValue.uppercased() + ". " + L10n.text(title) : L10n.text(title) }

    var entries: [LibraryEntry] { LibraryCatalog.words[rawValue] ?? [] }
}

struct LibraryEntry: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let word: String
    let partOfSpeech: String
    /// In simple English.
    let meaning: String
    let example: String
}

/// What comes with the app: the words and the translations we have checked.
enum LibraryCatalog {
    static let words: [String: [LibraryEntry]] = read("library-words") ?? [:]

    /// By the id of the entry. Nil: nothing checked in this language, the device translates.
    @MainActor
    static func translations(into language: TopicLanguage) -> [String: String]? {
        guard let code = language.code else { return nil }
        if let known = known[code] { return known }
        let translations: [String: String]? = read("library-" + code)
        known[code] = .some(translations)
        return translations
    }

    /// Read once; a language without a file is remembered too.
    @MainActor private static var known: [String: [String: String]?] = [:]

    /// The explanations take the place of the translation.
    static let english = TopicLanguage(code: "en")

    /// Languages shown by name; any other can be found in the full list.
    static let languages: [AppLanguage] = AppLanguage.allCases.filter { !$0.isSystem && $0 != .english }

    private static func read<Value: Decodable>(_ name: String) -> Value? {
        Bundle.main.url(forResource: name, withExtension: "json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }
}
