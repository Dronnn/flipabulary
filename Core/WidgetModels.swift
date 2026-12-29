import Foundation

// MARK: - Shared widget read model

enum WidgetSort: String, Codable, CaseIterable, Identifiable, Sendable {
    case dueFirst
    case alphabetical
    case recentlyAdded
    case manual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dueFirst: "Due first"
        case .alphabetical: "Alphabetical"
        case .recentlyAdded: "Recently added"
        case .manual: "Manual"
        }
    }
}

struct WidgetCardSnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var word: String
    var translation: String
    var lifecycle: String
    var repeatCount: Int
    var threshold: Int
    var dueAt: Date?
    var createdAt: Date
    /// Typed by the learner.
    var phonetic: String? = nil
    /// The last answer in a review.
    var reviewedAt: Date? = nil

    /// Comes back by a moment. New words have no date yet; a word in learning without one is due, as in the app.
    func isScheduled(by date: Date) -> Bool { lifecycle != "new" && (dueAt.map { $0 <= date } ?? (lifecycle == "learning")) }

    /// Due first, new words last.
    func comes(before other: WidgetCardSnapshot) -> Bool {
        let mine = (dueAt ?? .distantFuture, createdAt), others = (other.dueAt ?? .distantFuture, other.createdAt)
        return mine == others ? id.uuidString < other.id.uuidString : mine < others
    }
}

struct WidgetStackSnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var savedCount: Int
    var dueCount: Int
    var learnedCount: Int
    var learningCount: Int
    var newCount: Int
    var cards: [WidgetCardSnapshot]
    var newCardsPerDay: Int? = nil
    var remainingNewCards: Int? = nil
}

struct WidgetWordSetSnapshot: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var cards: [WidgetCardSnapshot]
    var savedCount: Int
    var dueCount: Int
    var learnedCount: Int
    var learningCount: Int
    var newCount: Int
}

struct WidgetSnapshot: Codable, Hashable, Sendable {
    static let currentSchemaVersion = 3

    var schemaVersion: Int
    var generatedAt: Date
    var stacks: [WidgetStackSnapshot]
    var defaultStackID: UUID?
    var defaultSort: WidgetSort
    var defaultShowTranslations: Bool
    var languageCode: String? = nil
    var wordSets: [WidgetWordSetSnapshot] = []
    var defaultWordSetID: UUID? = nil
    var lockScreen = LockScreenSettings()

    static let empty = WidgetSnapshot(
        schemaVersion: currentSchemaVersion,
        generatedAt: .distantPast,
        stacks: [],
        defaultStackID: nil,
        defaultSort: .dueFirst,
        defaultShowTranslations: false
    )

    static var galleryPlaceholder: WidgetSnapshot {
        let stackID = UUID()
        let now = Date()
        let cards = [
            WidgetCardSnapshot(id: UUID(), word: "ephemeral", translation: "мимолетный", lifecycle: "learning", repeatCount: 3, threshold: 13, dueAt: now, createdAt: now),
            WidgetCardSnapshot(id: UUID(), word: "ubiquitous", translation: "вездесущий", lifecycle: "learning", repeatCount: 1, threshold: 13, dueAt: now, createdAt: now),
            WidgetCardSnapshot(id: UUID(), word: "mitigate", translation: "смягчать", lifecycle: "new", repeatCount: 0, threshold: 13, dueAt: nil, createdAt: now),
            WidgetCardSnapshot(id: UUID(), word: "resilient", translation: "устойчивый", lifecycle: "learning", repeatCount: 2, threshold: 13, dueAt: now, createdAt: now),
            WidgetCardSnapshot(id: UUID(), word: "ambiguous", translation: "двусмысленный", lifecycle: "learning", repeatCount: 4, threshold: 13, dueAt: now, createdAt: now)
        ]
        return WidgetSnapshot(
            schemaVersion: currentSchemaVersion,
            generatedAt: now,
            stacks: [
                WidgetStackSnapshot(
                    id: stackID,
                    name: "My words",
                    savedCount: 5,
                    dueCount: 4,
                    learnedCount: 0,
                    learningCount: 4,
                    newCount: 1,
                    cards: cards
                )
            ],
            defaultStackID: stackID,
            defaultSort: .dueFirst,
            defaultShowTranslations: false
        )
    }

    /// Project only pending dates; later learning stages always require an answer in the app.
    func projected(at date: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        var copy = self
        func due(_ cards: [WidgetCardSnapshot], in stack: WidgetStackSnapshot) -> Int {
            let new = cards.reduce(0) { $0 + ($1.lifecycle == "new" ? 1 : 0) }
            let scheduled = cards.reduce(0) { $0 + ($1.isScheduled(by: date) ? 1 : 0) }
            return scheduled + min(new, newWordsLeft(in: stack, at: date, calendar: calendar) ?? new)
        }
        for index in copy.stacks.indices { copy.stacks[index].dueCount = due(stacks[index].cards, in: stacks[index]) }
        guard !wordSets.isEmpty else { return copy }
        let byID = Dictionary(stacks.flatMap(\.cards).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in copy.wordSets.indices {
            let cards = wordSets[index].cards.compactMap { byID[$0.id] }
            let ids = Set(cards.map(\.id))
            copy.wordSets[index].cards = cards
            copy.wordSets[index].dueCount = stacks.reduce(0) { sum, stack in
                sum + due(stack.cards.filter { ids.contains($0.id) }, in: stack)
            }
        }
        return copy
    }

    /// New words the daily limit still lets in. Nil when the copy is too old to know.
    func newWordsLeft(in stack: WidgetStackSnapshot, at date: Date, calendar: Calendar) -> Int? {
        (calendar.isDate(generatedAt, inSameDayAs: date) ? stack.remainingNewCards : stack.newCardsPerDay).map { max(0, $0) }
    }

    var isEmpty: Bool { stacks.allSatisfy(\.cards.isEmpty) }

    func stack(id: UUID?) -> WidgetStackSnapshot? {
        guard let id else { return nil }
        return stacks.first(where: { $0.id == id })
    }

    func resolvedStackID(_ requested: UUID?) -> UUID? {
        if let requested, stack(id: requested) != nil { return requested }
        if let defaultStackID, stack(id: defaultStackID) != nil { return defaultStackID }
        return stacks.first(where: { !$0.cards.isEmpty })?.id ?? stacks.first?.id
    }

    func wordSet(id: UUID?) -> WidgetWordSetSnapshot? {
        guard let id else { return nil }
        return wordSets.first(where: { $0.id == id })
    }

    func projectedCards(stackID: UUID?, wordSetID: UUID? = nil, sort: WidgetSort) -> [WidgetCardSnapshot] {
        let selectedSet = wordSet(id: wordSetID)
        let cards: [WidgetCardSnapshot]
        if let selectedSet {
            cards = selectedSet.cards
        } else if let stack = stack(id: stackID) {
            cards = stack.cards
        } else {
            cards = stacks.flatMap(\.cards)
        }
        switch sort {
        case .manual:
            return selectedSet == nil ? dueFirstSorted(cards) : cards
        case .dueFirst:
            return dueFirstSorted(cards)
        case .alphabetical:
            return alphabeticalSorted(cards)
        case .recentlyAdded:
            return recentlyAddedSorted(cards)
        }
    }

    func summary(stackID: UUID?, wordSetID: UUID? = nil) -> WidgetSummary {
        if let set = wordSet(id: wordSetID) {
            return WidgetSummary(
                saved: set.savedCount,
                due: set.dueCount,
                learned: set.learnedCount,
                learning: set.learningCount,
                new: set.newCount,
                cards: set.cards
            )
        }
        if let stack = stack(id: stackID) {
            return WidgetSummary(
                saved: stack.savedCount,
                due: stack.dueCount,
                learned: stack.learnedCount,
                learning: stack.learningCount,
                new: stack.newCount,
                cards: stack.cards
            )
        }
        return WidgetSummary(
            saved: stacks.reduce(0) { $0 + $1.savedCount },
            due: stacks.reduce(0) { $0 + $1.dueCount },
            learned: stacks.reduce(0) { $0 + $1.learnedCount },
            learning: stacks.reduce(0) { $0 + $1.learningCount },
            new: stacks.reduce(0) { $0 + $1.newCount },
            cards: stacks.flatMap(\.cards)
        )
    }

    private func dueFirstSorted(_ cards: [WidgetCardSnapshot]) -> [WidgetCardSnapshot] {
        cards.sorted { $0.comes(before: $1) }
    }

    private func alphabeticalSorted(_ cards: [WidgetCardSnapshot]) -> [WidgetCardSnapshot] {
        cards.sorted { lhs, rhs in
            let comparison = lhs.word.localizedStandardCompare(rhs.word)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private func recentlyAddedSorted(_ cards: [WidgetCardSnapshot]) -> [WidgetCardSnapshot] {
        cards.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

extension WidgetSnapshot {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case generatedAt
        case stacks
        case defaultStackID
        case defaultSort
        case defaultShowTranslations
        case languageCode
        case wordSets
        case defaultWordSetID
        case lockScreen
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        stacks = try container.decode([WidgetStackSnapshot].self, forKey: .stacks)
        defaultStackID = try container.decodeIfPresent(UUID.self, forKey: .defaultStackID)
        defaultSort = try container.decode(WidgetSort.self, forKey: .defaultSort)
        defaultShowTranslations = try container.decode(Bool.self, forKey: .defaultShowTranslations)
        languageCode = try container.decodeIfPresent(String.self, forKey: .languageCode)
        wordSets = try container.decodeIfPresent([WidgetWordSetSnapshot].self, forKey: .wordSets) ?? []
        defaultWordSetID = try container.decodeIfPresent(UUID.self, forKey: .defaultWordSetID)
        container.read(.lockScreen, into: &lockScreen)
    }
}

enum WidgetSizeClass: String, CaseIterable, Sendable {
    case small
    case medium
    case large
    case extraLarge

    var entryCapacity: Int {
        switch self {
        case .small: 3
        case .medium: 6
        case .large: 14
        case .extraLarge: 18
        }
    }

    /// Few words stand in one column and are larger there.
    func columns(for count: Int) -> Int {
        switch self {
        case .small: 1
        case .medium: count > 3 ? 2 : 1
        case .large: count > 7 ? 2 : 1
        case .extraLarge: count > 12 ? 3 : (count > 4 ? 2 : 1)
        }
    }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra Large"
        }
    }
}

extension WidgetSnapshot {
    func listCards(stackID: UUID?, wordSetID: UUID? = nil, sort: WidgetSort, size: WidgetSizeClass) -> [WidgetCardSnapshot] {
        Array(projectedCards(stackID: stackID, wordSetID: wordSetID, sort: sort).prefix(size.entryCapacity))
    }
}

struct WidgetSummary: Hashable, Sendable {
    var saved: Int
    var due: Int
    var learned: Int
    var learning: Int
    var new: Int
    var cards: [WidgetCardSnapshot]

    var learnedProgress: Double {
        guard saved > 0 else { return 0 }
        return Double(learned) / Double(saved)
    }

    /// New words and those that come back; what is learned for good is left out.
    private var pending: [WidgetCardSnapshot] { cards.filter { $0.lifecycle == "new" || $0.dueAt != nil } }

    var nextCard: WidgetCardSnapshot? { pending.min { $0.comes(before: $1) } }
    var upcomingCards: [WidgetCardSnapshot] { pending.sorted { $0.comes(before: $1) } }
}

// MARK: - Deep links

enum AppLinks {
    static let scheme = "flipabulary"

    static func words(stackID: UUID?, wordSetID: UUID? = nil) -> URL {
        wordSetID.map { url("words", "set", $0) } ?? url("words", "stack", stackID)
    }

    static func review(stackID: UUID?) -> URL { url("review", "stack", stackID) }
    static let lockScreen = url("lockscreen", "", nil)
    static let newWord = url("new", "", nil)
    static func card(id: UUID) -> URL { url("card", "id", id) }

    private static func url(_ host: String, _ name: String, _ id: UUID?) -> URL {
        URL(string: "\(scheme)://\(host)" + (id.map { "?\(name)=\($0.uuidString)" } ?? ""))!
    }
}

extension URL {
    private static let lockScreenMark = URLQueryItem(name: "from", value: "lock")

    private static let answerMark = URLQueryItem(name: "side", value: "answer")

    /// Opens the card with its answer: the tap came from a place that shows only the word.
    var withAnswer: URL { appending(queryItems: [Self.answerMark]) }

    var isWithAnswer: Bool {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.contains(Self.answerMark) == true
    }

    /// Tells the app that a tap came from the Lock Screen.
    var fromLockScreen: URL { appending(queryItems: [Self.lockScreenMark]) }

    var isFromLockScreen: Bool {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?.contains(Self.lockScreenMark) == true
    }
}

enum AppDestination: Hashable, Sendable {
    case words(stackID: UUID?, wordSetID: UUID? = nil)
    case review(stackID: UUID?)
    case card(id: UUID)
    case settings
    case widgets
    case lockScreen
    case newWord
    case reminders
    /// A deck or word list opened from Files, Mail or another app.
    case importFile(URL)

    static func parse(_ url: URL) -> AppDestination? {
        if url.isFileURL { return .importFile(url) }
        guard url.scheme == AppLinks.scheme, let host = url.host else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func uuid(_ name: String) -> UUID? {
            items.first(where: { $0.name == name })?.value.flatMap(UUID.init(uuidString:))
        }
        switch host {
        case "words":
            return .words(stackID: uuid("stack"), wordSetID: uuid("set"))
        case "review":
            return .review(stackID: uuid("stack"))
        case "card":
            guard let id = uuid("id") else { return .words(stackID: nil) }
            return .card(id: id)
        case "settings":
            return .settings
        case "widgets":
            return .widgets
        case "lockscreen":
            return .lockScreen
        case "new":
            return .newWord
        case "reminders":
            return .reminders
        default:
            return nil
        }
    }
}
