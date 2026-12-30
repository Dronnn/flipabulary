import Foundation
import Observation

/// One collection on the screen, before it is saved. It belongs to its window, and closing it saves nothing.
@MainActor
@Observable
final class LibraryDraft {
    enum State: Equatable {
        case ready
        /// Apple loads the language once.
        case needsLanguage
        case translating
        /// No internet, or the learner closed the window of the system.
        case notLoaded
        /// Some words, or all, are without a translation.
        case unfinished
        /// The device does not know this language.
        case impossible
    }

    let collection: LibraryCollection
    private(set) var words: TopicSet
    private(set) var state = State.ready
    /// The stack that has the word already.
    private(set) var homes: [UUID: String] = [:]
    let translator = PhoneTranslator()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var library: [(pair: CardDraft.Pair, stack: String)] = []

    init(_ collection: LibraryCollection, into language: TopicLanguage) {
        self.collection = collection
        var request = TopicSetRequest()
        (request.topic, request.learned, request.translation) = (collection.name, LibraryCatalog.english, language)
        let translations = LibraryCatalog.translations(into: language) ?? [:], examples = LibraryCatalog.examples(into: language) ?? [:]
        words = TopicSet(request: request, title: collection.stackTitle, items: collection.entries.map { entry in
            let translation = language == LibraryCatalog.english ? entry.meaning : translations[entry.id] ?? ""
            return TopicSet.Item(
                line: TopicSetLine(
                    word: entry.word, translation: translation, example: entry.example, exampleTranslation: examples[entry.id] ?? "",
                    phonetic: entry.phonetic, partOfSpeech: entry.partOfSpeech
                ),
                isChosen: !translation.isEmpty
            )
        })
    }

    var language: TopicLanguage { words.request.translation ?? LibraryCatalog.english }
    var missing: Int { words.items.count(where: Self.isMissing) }
    var translated: Int { words.items.count - missing }
    /// The device translated, not we.
    private(set) var isTranslatedByDevice = false
    /// Written by hand and not in the library yet.
    private(set) var corrected: Set<UUID> = []
    @ObservationIgnored private var hasStack = false

    private static func isMissing(_ item: TopicSet.Item) -> Bool { item.line.translation.isEmpty }

    // MARK: Translating

    private var pair: TranslationPair? { TranslationPair(LibraryCatalog.english, language) }

    /// When the page opens: at once if the language is on the device.
    func begin() async {
        guard missing > 0, state == .ready else { return }
        guard let pair else { return state = .impossible }
        let readiness = await PhoneTranslator.readiness(of: pair)
        guard missing > 0, state == .ready else { return }
        switch readiness {
        case .ready: translate()
        case .needsDownload: state = .needsLanguage
        case .impossible: state = .impossible
        }
    }

    func translate() {
        guard state != .translating, let pair else { return }
        state = .translating
        task = Task {
            let end = await translateAll(pair)
            if !Task.isCancelled { state = end }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if state == .translating { state = missing == 0 ? .ready : .unfinished }
    }

    private func translateAll(_ pair: TranslationPair) async -> State {
        if await PhoneTranslator.readiness(of: pair) != .ready {
            guard !Task.isCancelled, await translator.load(pair) else { return .notLoaded }
        }
        // In parts: the first words are seen soon.
        let ids = words.items.filter { Self.isMissing($0) || $0.line.exampleTranslation.isEmpty }.map(\.id)
        for start in stride(from: 0, to: ids.count, by: 10) {
            let part = ids[start..<min(start + 10, ids.count)].compactMap { id in words.items.first { $0.id == id } }
            let answers = await translator.translate(part.map(\.line.word), pair)
            guard !Task.isCancelled else { return state }
            guard let answers else { return .unfinished }
            // A sentence without its translation is no reason to stop.
            let sentences = await translator.translate(part.map(\.line.example), pair) ?? []
            guard !Task.isCancelled else { return state }
            for (item, sentence) in zip(part, sentences) {
                let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty, text != item.line.example, let index = words.items.firstIndex(where: { $0.id == item.id }),
                      words.items[index].line.example == item.line.example, words.items[index].line.exampleTranslation.isEmpty else { continue }
                words.items[index].line.exampleTranslation = text
            }
            for (item, answer) in zip(part, answers) {
                let text = TranslationCase.fitted(answer.trimmingCharacters(in: .whitespacesAndNewlines), to: item.line.word, language: pair.target)
                // The word itself is no translation, and what the learner has written meanwhile stays.
                guard !text.isEmpty, text.count <= 200, text.caseInsensitiveCompare(item.line.word) != .orderedSame,
                      let index = words.items.firstIndex(where: { $0.id == item.id }), Self.isMissing(words.items[index]) else { continue }
                words.items[index].line.translation = text
                words.items[index].isChosen = words.items[index].state == .new
                isTranslatedByDevice = true
            }
            // With its translation a word can turn out to be there already.
            compare(with: library)
        }
        return missing == 0 ? .ready : .unfinished
    }

    /// Short explanations in English take the place of all translations but those the learner has written.
    func explainInEnglish() {
        stop()
        words.request.translation = LibraryCatalog.english
        isTranslatedByDevice = false
        for (index, entry) in collection.entries.enumerated() where !corrected.contains(words.items[index].id) {
            words.items[index].line.translation = entry.meaning
            words.items[index].line.exampleTranslation = ""
            words.items[index].isChosen = words.items[index].state == .new
        }
        compare(with: library)
        state = .ready
    }

    // MARK: Choosing

    /// What the learner has already. The words are compared first: the same word with another translation is not ticked by itself.
    func compare(with library: [(pair: CardDraft.Pair, stack: String)]) {
        self.library = library
        let pairs = Dictionary(library.map { ($0.pair, $0.stack) }) { first, _ in first }
        let known = Set(library.map(\.pair.word))
        homes = [:]
        for index in words.items.indices {
            let pair = words.items[index].line.draft.pair, before = words.items[index].state
            homes[words.items[index].id] = pairs[pair]
            let state: TopicSet.Known = pairs[pair] != nil ? .saved : known.contains(pair.word) ? .otherMeaning : .new
            words.items[index].state = state
            if state != before { words.items[index].isChosen = state == .new && !Self.isMissing(words.items[index]) }
        }
    }

    func toggle(_ id: UUID) {
        change(id) { if $0.state != .saved, !Self.isMissing($0) { $0.isChosen.toggle() } }
    }

    func chooseAll(_ isChosen: Bool) {
        for index in words.items.indices where words.items[index].state != .saved && !Self.isMissing(words.items[index]) {
            words.items[index].isChosen = isChosen
        }
    }

    /// Nil leaves the word out.
    func correct(_ id: UUID, to draft: CardDraft?) {
        if draft != nil { corrected.insert(id) }
        change(id) {
            if let draft { $0.line = TopicSetLine(draft) }
            $0.isChosen = draft != nil
        }
        if state == .unfinished, missing == 0 { state = .ready }
    }

    func put(into stackID: UUID?) {
        words.stackID = stackID
        hasStack = true
    }

    /// Only until a stack is chosen, also when the page comes back after an undo.
    func suggest(_ stackID: UUID?) {
        if !hasStack { put(into: stackID) }
    }

    private func change(_ id: UUID, _ change: (inout TopicSet.Item) -> Void) {
        words.items.firstIndex { $0.id == id }.map { change(&words.items[$0]) }
    }
}
