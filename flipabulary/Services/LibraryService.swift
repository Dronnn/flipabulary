import Foundation
import SwiftData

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
        // Tags add up: one window may add one and the other window another.
        result.tagNames = saved.tagNames.filter { !opened.tagNames.contains($0) || tagNames.contains($0) }
            + tagNames.filter { !opened.tagNames.contains($0) }
        result.tagNames = result.normalizedTagNames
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

struct LibraryListSnapshot: Sendable {
    var index: CardListIndex
    var dueCount: Int
}

struct StackCardStats: Sendable {
    var total: Int
    var learned: Int
    var due: Int
}

struct CardValidation: Equatable, Sendable {
    var wordError: String?
    var translationError: String?
    var sourceExampleError: String?
    var translatedExampleError: String?
    var stackError: String?
    var tagError: String?

    static let valid = CardValidation(
        wordError: nil,
        translationError: nil,
        sourceExampleError: nil,
        translatedExampleError: nil,
        stackError: nil,
        tagError: nil
    )

    var isValid: Bool {
        wordError == nil && translationError == nil && sourceExampleError == nil
            && translatedExampleError == nil && stackError == nil && tagError == nil
    }
}

enum LibraryWriteError: Error, LocalizedError {
    case invalid(CardValidation)
    case duplicate(UUID)
    case missingStack
    case invalidName(String)
    case storage(String)

    var errorDescription: String? {
        switch self {
        case .invalid:
            return "Check the highlighted fields."
        case .duplicate:
            return "This word and translation already exist in the selected stack."
        case .missingStack:
            return "Choose a stack before saving."
        case .invalidName(let message):
            return message
        case .storage(let message):
            return message
        }
    }
}

enum StackDeletionMode: Sendable {
    case moveCardsToDefault
    case deleteCards
}

@MainActor
final class LibraryService {
    let modelContext: ModelContext
    let preferences: PreferencesStore
    let maintenance: MaintenanceService
    let clock: DateProviding
    /// Progress of words moved on their ladder or marked as fully learned by hand, so that it can be taken back. Memory only.
    var progressBeforeMark: [UUID: ProgressBeforeMark] = [:]

    init(
        modelContext: ModelContext,
        preferences: PreferencesStore,
        maintenance: MaintenanceService,
        clock: DateProviding = SystemClock()
    ) {
        self.modelContext = modelContext
        self.preferences = preferences
        self.maintenance = maintenance
        self.clock = clock
    }

    // MARK: Reads

    func stacks() -> [VocabularyStack] {
        maintenance.stacks()
    }

    func cards() -> [VocabularyCard] {
        maintenance.cards()
    }

    func tags() -> [VocabularyTag] {
        (try? modelContext.fetch(FetchDescriptor<VocabularyTag>(sortBy: [SortDescriptor(\.name)]))) ?? []
    }

    func displayModels() -> [CardDisplayModel] {
        displayModels(stacks: stacks())
    }

    func displayModels(stacks: [VocabularyStack]) -> [CardDisplayModel] {
        LibraryProjection.displayModels(
            cards: maintenance.cardsForList(),
            stacks: stacks,
            globalRules: preferences.preferences.rules,
            recentGradesByCard: recentGradesByCard()
        )
    }

    func buildListSnapshot(
        scopeID: UUID?,
        rules: LearningRules,
        now: Date,
        calendar: Calendar
    ) async -> LibraryListSnapshot? {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var cardDescriptor = FetchDescriptor<VocabularyCard>()
            cardDescriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState, \.tags]
            // A failed read must not look like an empty library; the list keeps what it shows.
            guard let stacks = try? context.fetch(
                FetchDescriptor<VocabularyStack>(
                    sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
                )
            ), let cards = try? context.fetch(cardDescriptor) else { return nil }
            let records = (try? context.fetch(FetchDescriptor<DailyAdmissionRecord>())) ?? []
            let events = (try? context.fetch(
                FetchDescriptor<ReviewEvent>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
            )) ?? []

            var recentByCard: [UUID: [CardHistoryItem]] = [:]
            recentByCard.reserveCapacity(events.count)
            for event in events {
                var items = recentByCard[event.cardID, default: []]
                guard items.count < 5 else { continue }
                items.append(CardHistoryItem(grade: event.grade, timestamp: event.timestamp))
                recentByCard[event.cardID] = items
            }

            let displays = LibraryProjection.displayModels(
                cards: cards,
                stacks: stacks,
                globalRules: rules,
                recentGradesByCard: recentByCard
            )
            let index = CardListIndex(cards: displays)
            let dueCount = LibraryProjection.dueCount(
                scopeID: scopeID,
                stacks: stacks,
                cards: cards,
                records: records,
                globalRules: rules,
                now: now,
                calendar: calendar
            )
            return LibraryListSnapshot(index: index, dueCount: dueCount)
        }.value
    }

    /// Nil when the library could not be read, so that the caller keeps what it shows.
    func computeStackDisplays(
        rules: LearningRules,
        now: Date,
        calendar: Calendar
    ) async -> [StackDisplayModel]? {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            var cardDescriptor = FetchDescriptor<VocabularyCard>()
            cardDescriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
            guard let stacks = try? context.fetch(FetchDescriptor<VocabularyStack>()),
                  let cards = try? context.fetch(cardDescriptor),
                  let records = try? context.fetch(FetchDescriptor<DailyAdmissionRecord>()) else { return nil }
            return LibraryProjection.stackDisplays(
                stacks: stacks,
                cards: cards,
                records: records,
                globalRules: rules,
                now: now,
                calendar: calendar
            )
        }.value
    }

    func computeStackStats(
        stackID: UUID,
        rules: LearningRules,
        now: Date,
        calendar: Calendar
    ) async -> StackCardStats? {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            let targetID = stackID
            guard let stack = try? context.fetch(
                FetchDescriptor<VocabularyStack>(predicate: #Predicate { $0.id == targetID })
            ).first else { return nil }

            var cardDescriptor = FetchDescriptor<VocabularyCard>(predicate: #Predicate { $0.stack?.id == targetID })
            cardDescriptor.relationshipKeyPathsForPrefetching = [\.learningState]
            guard let cards = try? context.fetch(cardDescriptor) else { return nil }
            let learned = cards.reduce(0) { total, card in
                total + (card.learningState?.lifecycle == .learned ? 1 : 0)
            }

            let dayKey = CalendarTools.dayKey(for: now, calendar: calendar)
            let scopeKey = "\(stackID.uuidString)|\(dayKey)"
            let record = try? context.fetch(
                FetchDescriptor<DailyAdmissionRecord>(predicate: #Predicate { $0.scopeKey == scopeKey })
            ).first
            let due = LibraryProjection.dueCount(
                cards: cards,
                rules: stack.effectiveRules(global: rules),
                newCardsPerDay: stack.newCardsPerDay,
                consumed: record?.cardIDs ?? [],
                now: now,
                calendar: calendar
            )
            return StackCardStats(total: cards.count, learned: learned, due: due)
        }.value
    }

    func computeDueCount(
        scopeID: UUID?,
        rules: LearningRules,
        now: Date,
        calendar: Calendar
    ) async -> Int {
        let container = modelContext.container
        return await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            let stacks = (try? context.fetch(FetchDescriptor<VocabularyStack>())) ?? []
            var cardDescriptor = FetchDescriptor<VocabularyCard>()
            cardDescriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState]
            let cards = (try? context.fetch(cardDescriptor)) ?? []
            let records = (try? context.fetch(FetchDescriptor<DailyAdmissionRecord>())) ?? []
            return LibraryProjection.dueCount(
                scopeID: scopeID,
                stacks: stacks,
                cards: cards,
                records: records,
                globalRules: rules,
                now: now,
                calendar: calendar
            )
        }.value
    }

    func recentGradesByCard(limit: Int = 5) -> [UUID: [CardHistoryItem]] {
        let descriptor = FetchDescriptor<ReviewEvent>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        guard let events = try? modelContext.fetch(descriptor), !events.isEmpty else { return [:] }
        var result: [UUID: [CardHistoryItem]] = [:]
        result.reserveCapacity(events.count)
        for event in events {
            var items = result[event.cardID, default: []]
            guard items.count < limit else { continue }
            items.append(CardHistoryItem(grade: event.grade, timestamp: event.timestamp))
            result[event.cardID] = items
        }
        return result
    }

    func defaultStack() -> VocabularyStack? {
        let descriptor = FetchDescriptor<VocabularyStack>(predicate: #Predicate { $0.isDefault })
        if let stack = try? modelContext.fetch(descriptor).first {
            return stack
        }
        return stacks().first
    }

    func stack(id: UUID?) -> VocabularyStack? {
        guard let id else { return nil }
        let targetID = id
        let descriptor = FetchDescriptor<VocabularyStack>(predicate: #Predicate { $0.id == targetID })
        return try? modelContext.fetch(descriptor).first
    }

    /// A stack whose only waiting words are new ones that its daily limit of 0 never lets in.
    func stackWithNewWordsSwitchedOff(scopeID: UUID?) -> VocabularyStack? {
        stacks().first { stack in
            (scopeID == nil || stack.id == scopeID)
                && stack.newCardsPerDay == 0
                && stack.cards.contains { $0.snapshot.lifecycle == .new }
        }
    }

    func card(id: UUID) -> VocabularyCard? {
        try? findCard(id: id)
    }

    /// Nil only when the word is gone. A library that cannot be read is an error, not a missing word.
    func findCard(id: UUID) throws -> VocabularyCard? {
        let targetID = id
        var descriptor = FetchDescriptor<VocabularyCard>(predicate: #Predicate { $0.id == targetID })
        descriptor.relationshipKeyPathsForPrefetching = [\.stack, \.learningState, \.tags]
        return try modelContext.fetch(descriptor).first
    }

    // MARK: Validation

    func validate(_ draft: CardDraft, excluding: UUID? = nil) -> CardValidation {
        let exists = draft.stackID != nil && stack(id: draft.stackID) != nil
        return draft.validateBasic(stackExists: exists)
    }

    func duplicate(of draft: CardDraft, excluding cardID: UUID? = nil) -> VocabularyCard? {
        guard let stackID = draft.stackID, let stack = stack(id: stackID) else { return nil }
        let word = SearchNormalizer.normalize(draft.trimmedWord)
        let translation = SearchNormalizer.normalize(draft.trimmedTranslation)
        return stack.cards.first { card in
            card.id != cardID
                && SearchNormalizer.normalize(card.word) == word
                && SearchNormalizer.normalize(card.translation) == translation
        }
    }

    func duplicateInLibrary(of draft: CardDraft, excluding cardID: UUID? = nil) -> VocabularyCard? {
        let word = SearchNormalizer.normalize(draft.trimmedWord)
        let translation = SearchNormalizer.normalize(draft.trimmedTranslation)
        guard !word.isEmpty, !translation.isEmpty else { return nil }
        return maintenance.cards().first { card in
            card.id != cardID
                && SearchNormalizer.normalize(card.word) == word
                && SearchNormalizer.normalize(card.translation) == translation
        }
    }

    /// A word anywhere in the library with the same pair the other way round. The learner may want both
    /// directions on purpose, so this only feeds a quiet hint and never blocks saving.
    func reversedPair(of draft: CardDraft, excluding cardID: UUID? = nil) async -> SavedWord? {
        let word = SearchNormalizer.normalize(draft.trimmedWord)
        let translation = SearchNormalizer.normalize(draft.trimmedTranslation)
        guard !word.isEmpty, !translation.isEmpty, word != translation else { return nil }
        return await firstSavedWord(excluding: cardID) { card in
            SearchNormalizer.normalize(card.word) == translation
                && SearchNormalizer.normalize(card.translation) == word
        }
    }

    /// A word anywhere in the library that is the same (ignoring case, accents and width, as merge does) but has
    /// another translation, so the learner sees the meaning they saved before. Feeds a quiet hint only.
    func sameWordWithAnotherTranslation(of draft: CardDraft, excluding cardID: UUID? = nil) async -> SavedWord? {
        let word = SearchNormalizer.normalize(draft.trimmedWord)
        let translation = SearchNormalizer.normalize(draft.trimmedTranslation)
        guard !word.isEmpty else { return nil }
        return await firstSavedWord(excluding: cardID) { card in
            SearchNormalizer.normalize(card.word) == word
                && SearchNormalizer.normalize(card.translation) != translation
        }
    }

    /// Reads every word, so it runs in the background: the learner is typing meanwhile.
    private func firstSavedWord(
        excluding cardID: UUID?,
        where matches: @escaping @Sendable (VocabularyCard) -> Bool
    ) async -> SavedWord? {
        let container = modelContext.container
        return await Task.detached(priority: .userInitiated) {
            let cards = (try? ModelContext(container).fetch(FetchDescriptor<VocabularyCard>())) ?? []
            return cards.first { $0.id != cardID && matches($0) }.map(SavedWord.init(card:))
        }.value
    }

    func pairChanged(draft: CardDraft, from existing: VocabularyCard?) -> Bool {
        guard let existing else { return true }
        return SearchNormalizer.normalize(draft.trimmedWord) != SearchNormalizer.normalize(existing.word)
            || SearchNormalizer.normalize(draft.trimmedTranslation) != SearchNormalizer.normalize(existing.translation)
    }

    func duplicateWarning(for draft: CardDraft, existing: VocabularyCard?) -> VocabularyCard? {
        guard pairChanged(draft: draft, from: existing) else { return nil }
        return duplicateInLibrary(of: draft, excluding: existing?.id)
    }

    // MARK: Card writes

    func saveCard(
        draft: CardDraft,
        existing: VocabularyCard?,
        addAnyway: Bool = false
    ) -> Result<VocabularyCard, LibraryWriteError> {
        let validation = validate(draft, excluding: existing?.id)
        guard validation.isValid else { return .failure(.invalid(validation)) }
        guard let stackID = draft.stackID, let stack = stack(id: stackID) else {
            return .failure(.missingStack)
        }
        if !addAnyway, pairChanged(draft: draft, from: existing), let duplicate = duplicate(of: draft, excluding: existing?.id) {
            return .failure(.duplicate(duplicate.id))
        }

        let card: VocabularyCard
        if let existing {
            card = existing
        } else {
            card = VocabularyCard(
                word: draft.trimmedWord,
                translation: draft.trimmedTranslation,
                stack: stack,
                createdAt: clock.now
            )
            modelContext.insert(card)
        }

        card.word = draft.trimmedWord
        card.translation = draft.trimmedTranslation
        card.sourceExample = draft.trimmedSourceExample.isEmpty ? nil : draft.trimmedSourceExample
        card.translatedExample = draft.trimmedTranslatedExample.isEmpty ? nil : draft.trimmedTranslatedExample
        card.phonetic = draft.phonetic.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        card.partOfSpeech = draft.partOfSpeech.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        if card.recording != draft.recording { card.recording = draft.recording }
        if let old = card.stack, old.id != stack.id { keepIntervals(of: [card], from: old.steps, to: stack.steps) }
        card.stack = stack
        card.updatedAt = clock.now
        card.tags = resolveTags(draft.normalizedTagNames)

        if existing == nil, card.learningState == nil {
            let state = CardLearningState(card: card)
            modelContext.insert(state)
            card.learningState = state
        }

        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The card could not be saved. Your draft is still here. %@", error.localizedDescription)))
        }
        removeUnusedTags()

        maintenance.publishSnapshot()
        return .success(card)
    }

    func deleteCard(_ card: VocabularyCard) -> Result<Void, LibraryWriteError> {
        modelContext.delete(card)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The card could not be deleted. %@", error.localizedDescription)))
        }
        removeUnusedTags()
        maintenance.publishSnapshot()
        return .success(())
    }

    /// Tags live only through their words: once no word uses a tag, it leaves the tag picker.
    func removeUnusedTags() {
        let descriptor = FetchDescriptor<VocabularyTag>(predicate: #Predicate { $0.cards.isEmpty })
        guard let unused = try? modelContext.fetch(descriptor), !unused.isEmpty else { return }
        unused.forEach(modelContext.delete)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
        }
    }

    func findOrCreateTag(named name: String) -> VocabularyTag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 60 else { return nil }
        let normalized = SearchNormalizer.normalize(trimmed)
        if let existing = tags().first(where: { SearchNormalizer.normalize($0.name) == normalized }) {
            return existing
        }
        let tag = VocabularyTag(name: trimmed, createdAt: clock.now)
        modelContext.insert(tag)
        return tag
    }

    func resolveTags(_ names: [String]) -> [VocabularyTag] {
        guard !names.isEmpty else { return [] }
        var cache: [String: VocabularyTag] = [:]
        for tag in tags() {
            cache[SearchNormalizer.normalize(tag.name)] = tag
        }
        return names.compactMap { rawName in
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 60 else { return nil }
            let key = SearchNormalizer.normalize(name)
            if let existing = cache[key] { return existing }
            let tag = VocabularyTag(name: name, createdAt: clock.now)
            modelContext.insert(tag)
            cache[key] = tag
            return tag
        }
    }

    // MARK: Stack writes

    /// Empties a stack and hands over its cards in one step. Moving thousands of cards with `card.stack = …`
    /// updates both stacks once per card and freezes the app for many seconds.
    func detachCards(from stack: VocabularyStack) -> [VocabularyCard] {
        let cards = stack.cards
        stack.cards = []
        return cards
    }

    func stack(named name: String) -> VocabularyStack? {
        let key = SearchNormalizer.normalize(name)
        return stacks().first { $0.nameKeys.contains(key) }
    }

    /// The name itself, or with the first number that makes it different from every stack.
    func unusedStackName(_ name: String) -> String {
        let taken = stacks().reduce(into: Set<String>()) { $0.formUnion($1.nameKeys) }
        var unused = name
        var number = 2
        while taken.contains(SearchNormalizer.normalize(unused)) {
            unused = "\(name.prefix(55)) \(number)"
            number += 1
        }
        return unused
    }

    func createStack(named rawName: String) -> Result<VocabularyStack, LibraryWriteError> {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.invalidName("Enter a stack name.")) }
        guard name.count <= 60 else { return .failure(.invalidName("Stack names are limited to 60 characters.")) }
        let normalized = SearchNormalizer.normalize(name)
        if stacks().contains(where: { $0.nameKeys.contains(normalized) }) {
            return .failure(.invalidName("A stack with this name already exists."))
        }
        let sortOrder = (stacks().map(\.sortOrder).min() ?? 0) - 1
        let stack = VocabularyStack(name: name, createdAt: clock.now, sortOrder: sortOrder)
        modelContext.insert(stack)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The stack could not be created. %@", error.localizedDescription)))
        }
        maintenance.publishSnapshot()
        return .success(stack)
    }

    func renameStack(_ stack: VocabularyStack, to rawName: String) -> Result<Void, LibraryWriteError> {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.invalidName("Enter a stack name.")) }
        guard name.count <= 60 else { return .failure(.invalidName("Stack names are limited to 60 characters.")) }
        let normalized = SearchNormalizer.normalize(name)
        if stacks().contains(where: { $0.id != stack.id && $0.nameKeys.contains(normalized) }) {
            return .failure(.invalidName("A stack with this name already exists."))
        }
        stack.name = name
        stack.updatedAt = clock.now
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The stack could not be renamed. %@", error.localizedDescription)))
        }
        maintenance.publishSnapshot()
        return .success(())
    }

    func reorderStacks(_ orderedIDs: [UUID]) -> Result<Void, LibraryWriteError> {
        let allStacks = stacks()
        let stacksByID = Dictionary(uniqueKeysWithValues: allStacks.map { ($0.id, $0) })
        guard orderedIDs.count == allStacks.count,
              Set(orderedIDs) == Set(stacksByID.keys) else {
            return .failure(.storage("The stack order changed. Try again."))
        }
        for (index, id) in orderedIDs.enumerated() {
            stacksByID[id]?.sortOrder = index
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The stack order could not be saved. %@", error.localizedDescription)))
        }
        maintenance.publishSnapshot()
        return .success(())
    }

    /// Finished reviews of a stack that is going away follow its cards, so statistics keep them. An unfinished
    /// one stays behind and ends, because its stack and settings are gone.
    func moveSessions(from stackIDs: [UUID], to destinationID: UUID) {
        let active = ReviewSessionStatus.active.rawValue
        let descriptor = FetchDescriptor<ReviewSession>(
            predicate: #Predicate { stackIDs.contains($0.stackID) && $0.statusRaw != active }
        )
        for session in (try? modelContext.fetch(descriptor)) ?? [] {
            session.stackID = destinationID
        }
    }

    /// Deletes many cards. Tags let go of them in one step first; otherwise every card updates its tags alone.
    func deleteCards(_ cards: [VocabularyCard]) {
        let doomed = Set(cards.map(\.id))
        for tag in tags() where tag.cards.contains(where: { doomed.contains($0.id) }) {
            tag.cards = tag.cards.filter { !doomed.contains($0.id) }
        }
        cards.forEach(modelContext.delete)
    }

    func deleteStack(_ stack: VocabularyStack, mode: StackDeletionMode) -> Result<Void, LibraryWriteError> {
        if stack.isDefault {
            return .failure(.invalidName("The My words stack can't be deleted."))
        }
        switch mode {
        case .moveCardsToDefault:
            guard let destination = defaultStack(), destination.id != stack.id else {
                return .failure(.invalidName("A destination stack is unavailable."))
            }
            let now = clock.now
            let moving = detachCards(from: stack)
            moving.forEach { $0.updatedAt = now }
            keepIntervals(of: moving, from: stack.steps, to: destination.steps)
            destination.cards.append(contentsOf: moving)
            moveSessions(from: [stack.id], to: destination.id)
        case .deleteCards:
            deleteCards(detachCards(from: stack))
        }
        let stackID = stack.id
        modelContext.delete(stack)
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("The stack could not be deleted. %@", error.localizedDescription)))
        }
        if preferences.preferences.selectedStackID == stackID {
            preferences.preferences.selectedStackID = defaultStack()?.id
        }
        if preferences.preferences.widgetDefaults.stackID == stackID {
            preferences.preferences.widgetDefaults.stackID = defaultStack()?.id
        }
        if preferences.preferences.reminders.stackID == stackID {
            preferences.preferences.reminders.stackID = nil
        }
        removeUnusedTags()
        maintenance.publishSnapshot()
        return .success(())
    }

    /// Words in the middle of learning go on from the interval they wait for now, whatever number it has in the
    /// new steps. Also for words that move to a stack with other steps.
    func keepIntervals(of cards: [VocabularyCard], from old: [TimeInterval], to new: [TimeInterval]) {
        guard old != new else { return }
        for state in cards.compactMap(\.learningState) where state.lifecycle == .learning {
            let before = state.snapshot, after = LearningEngine.carried(before, from: old, to: new)
            if after != before { state.apply(after, rulesVersion: state.rulesVersion) }
        }
    }

    /// Words in the middle of learning keep their place.
    func saveSteps(_ steps: [TimeInterval], for stack: VocabularyStack) -> Result<Void, LibraryWriteError> {
        let old = stack.steps
        stack.steps = steps
        let new = stack.steps
        keepIntervals(of: stack.cards, from: old, to: new)
        // A paused review counts the steps of its words in its own copy, so that copy changes with them.
        let stackID = stack.id
        let active = ReviewSessionStatus.active.rawValue
        let sessions = try? modelContext.fetch(
            FetchDescriptor<ReviewSession>(predicate: #Predicate { $0.stackID == stackID && $0.statusRaw == active })
        )
        for session in sessions ?? [] {
            session.setSteps(new)
        }
        return saveStackSettings(stack)
    }

    func saveStackSettings(_ stack: VocabularyStack) -> Result<Void, LibraryWriteError> {
        stack.cardsPerSession = min(max(stack.cardsPerSession, 1), 100)
        stack.newCardsPerDay = min(max(stack.newCardsPerDay, 0), 100)
        stack.steps = LearningRules.validatedSteps(stack.steps)
        stack.updatedAt = clock.now
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            return .failure(.storage(L10n.format("Settings could not be saved. %@", error.localizedDescription)))
        }
        maintenance.publishSnapshot()
        return .success(())
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

/// A saved word as a hint shows it.
struct SavedWord: Equatable, Sendable {
    let id: UUID
    let word: String
    let translation: String
    let stackName: String?

    init(card: VocabularyCard) {
        id = card.id
        word = card.word
        translation = card.translation
        stackName = card.stack?.displayName
    }
}

extension Optional where Wrapped == String {
    /// The trimmed text, or nil when there is nothing to show.
    var nonBlank: String? {
        guard let text = self?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
