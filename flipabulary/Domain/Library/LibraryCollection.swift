import Foundation

/// Ready English words, free for everybody.
enum LibraryCollection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case first, spoken
    case a1, a1b, a2, a2b, b1, b1b, b2, b2b
    case cafe, shopping, airport, hotel, health, office, school, online, talk
    case family, home, food, body, clothes, town, nature, animals, jobs, time, feelings, hobbies
    case verbs, things, adjectives, questions

    var id: String { rawValue }

    static let levels: [LibraryCollection] = [.a1, .a1b, .a2, .a2b, .b1, .b1b, .b2, .b2b]
    static let situations: [LibraryCollection] = [.cafe, .shopping, .airport, .hotel, .health, .office, .school, .online, .talk]
    static let topics: [LibraryCollection] = [.family, .home, .food, .body, .clothes, .town, .nature, .animals, .jobs, .time, .feelings, .hobbies]
    static let kinds: [LibraryCollection] = [.verbs, .things, .adjectives, .questions]

    /// "A1", also for its second part.
    var level: String? { Self.levels.contains(self) ? String(rawValue.prefix(2)).uppercased() : nil }

    /// "Beginner", "Beginner 2".
    var name: String { [.a1b, .a2b, .b1b, .b2b].contains(self) ? L10n.text(title) + " 2" : L10n.text(title) }

    private var title: String {
        switch self {
        case .first: "First words"
        case .spoken: "Everyday phrases"
        case .a1, .a1b: "Beginner"
        case .a2, .a2b: "Elementary"
        case .b1, .b1b: "Intermediate"
        case .b2, .b2b: "Upper intermediate"
        case .cafe: "At the café"
        case .shopping: "At the shop"
        case .airport: "At the airport"
        case .hotel: "At the hotel"
        case .health: "At the doctor's"
        case .office: "At work"
        case .school: "At school"
        case .online: "Phone and internet"
        case .talk: "Small talk"
        case .family: "Family and people"
        case .home: "At home"
        case .food: "Food"
        case .body: "Body"
        case .clothes: "Clothes"
        case .town: "In the city"
        case .nature: "Nature and weather"
        case .animals: "Animals"
        case .jobs: "Jobs"
        case .time: "Days and months"
        case .feelings: "Feelings"
        case .hobbies: "Free time and sport"
        case .verbs: "Verbs"
        case .things: "Things"
        case .adjectives: "Adjectives"
        case .questions: "Questions"
        }
    }

    /// The name of its stack: "Beginner" alone would say nothing there.
    var stackTitle: String { level.map { $0 + ". " + name } ?? name }

    var entries: [LibraryEntry] { LibraryCatalog.words[rawValue] ?? [] }
}

struct LibraryEntry: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let word: String
    let partOfSpeech: String
    /// In simple English.
    let meaning: String
    let example: String
    let phonetic: String
}

/// What comes with the app: the words and the translations we have checked.
enum LibraryCatalog {
    static let words: [String: [LibraryEntry]] = read("library-words") ?? [:]

    /// By the id of the entry. Nil: nothing checked in this language, the device translates.
    @MainActor
    static func translations(into language: TopicLanguage) -> [String: String]? {
        language.code.flatMap { file("library-" + $0) }
    }

    /// The example sentences, by the id of the entry as well.
    @MainActor
    static func examples(into language: TopicLanguage) -> [String: String]? {
        language.code.flatMap { file("library-examples-" + $0) }
    }

    @MainActor
    private static func file(_ name: String) -> [String: String]? {
        if let known = known[name] { return known }
        let texts: [String: String]? = read(name)
        known[name] = .some(texts)
        return texts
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
