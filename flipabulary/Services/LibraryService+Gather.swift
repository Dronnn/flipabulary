import Foundation
import SwiftData

/// A stack made of words out of other stacks, and what an undo needs.
struct GatheredStack {
    struct Origin {
        let stackID: UUID
        /// The learning steps that the numbers in `before` count.
        let steps: [TimeInterval]
        let updatedAt: Date
        let before: LearningSnapshot
        let after: LearningSnapshot
    }

    let stackID: UUID
    let count: Int
    /// The moment written on the cards.
    let date: Date
    /// Copies by their card, or where the moved cards were.
    var copies: Set<UUID> = []
    var moved: [UUID: Origin] = [:]
}

extension LibraryService {
    /// The words without the ones that are chosen twice; the first one counts.
    func withoutRepeats(_ cards: [VocabularyCard]) -> [VocabularyCard] {
        var seen = Set<CardDraft.Pair>()
        return cards.filter { seen.insert(CardDraft.Pair($0)).inserted }
    }

    /// Copies begin anew and leave the old ones alone. Moved cards keep their progress, answers and places in the sets.
    func gather(_ cardIDs: [UUID], named rawName: String, moves: Bool) -> Result<GatheredStack, LibraryWriteError> {
        let allStacks = stacks()
        if let error = nameError(rawName, among: allStacks) { return .failure(error) }
        let words: [VocabularyCard]
        do { words = withoutRepeats(try cards(ids: cardIDs)) } catch { return .failure(unsaved("The stack could not be created. %@", error)) }
        guard !words.isEmpty else { return .failure(.storage("These words are no longer there.")) }

        let sourceIDs = Set(words.compactMap(\.stack?.id)), sources = allStacks.filter { sourceIDs.contains($0.id) }
        let stack = newStack(named: rawName, above: allStacks)
        stack.wordLanguageCode = Self.shared(sources.map(\.wordLanguageCode))
        stack.translationLanguageCode = Self.shared(sources.map(\.translationLanguageCode))
        // One rhythm for all: the new stack keeps it, and no word changes its day.
        if Set(sources.map(\.steps)).count == 1, let steps = sources.first?.steps { stack.steps = steps }
        let now = clock.now
        var speech = preferences.preferences.speech
        var result = GatheredStack(stackID: stack.id, count: words.count, date: now)

        if moves {
            let moving = Set(words.map(\.id))
            var before: [UUID: LearningSnapshot] = [:]
            for source in sources {
                // In one step per stack: card by card a large stack takes many seconds.
                let leaving = source.cards.filter { moving.contains($0.id) }
                leaving.forEach { before[$0.id] = $0.snapshot }
                keepIntervals(of: leaving, from: source.steps, to: stack.steps)
                source.cards = source.cards.filter { !moving.contains($0.id) }
                for card in leaving {
                    result.moved[card.id] = .init(
                        stackID: source.id, steps: source.steps, updatedAt: card.updatedAt, before: before[card.id] ?? .fresh, after: card.snapshot
                    )
                    card.updatedAt = now
                }
            }
            stack.cards = words
        } else {
            stack.cards = words.map { source in
                let copy = VocabularyCard(
                    word: source.word, translation: source.translation, sourceExample: source.sourceExample, translatedExample: source.translatedExample,
                    phonetic: source.phonetic, partOfSpeech: source.partOfSpeech, stack: nil, createdAt: now
                )
                copy.recording = source.recording
                speech.copyVoice(from: source.id, to: copy.id)
                copy.updatedAt = now
                modelContext.insert(copy)
                copy.tags = source.tags
                if copy.learningState == nil {
                    let state = CardLearningState(card: copy)
                    modelContext.insert(state)
                    copy.learningState = state
                }
                result.copies.insert(copy.id)
                return copy
            }
        }
        if let error = saveError("The stack could not be created. %@") { return .failure(error) }
        if speech != preferences.preferences.speech { preferences.preferences.speech = speech }
        maintenance.refresh()
        return .success(result)
    }

    /// Copies nobody touched are gone, moved cards go back to their stacks. Returns how many words stayed.
    /// - Parameter keepsStack: words without a translation wait in it.
    func takeBack(_ gathered: GatheredStack, keepsStack: Bool = false) -> Result<Int, LibraryWriteError> {
        guard let stack = stack(id: gathered.stackID) else { return .failure(.missingStack) }
        // A copy that was put into a word set is wanted.
        let chosen = Set(preferences.preferences.widgetWordSets.flatMap(\.cardIDs))
        let doomed = stack.cards.filter {
            gathered.copies.contains($0.id) && $0.updatedAt == $0.createdAt && $0.reviewEvents.isEmpty && $0.practiceAnswers.isEmpty
                && games?.words[$0.id] == nil && !chosen.contains($0.id)
        }
        let doomedIDs = Set(doomed.map(\.id))
        var kept = stack.cards.filter { !doomedIDs.contains($0.id) }
        let returning = Dictionary(grouping: kept.filter { gathered.moved[$0.id] != nil }) { gathered.moved[$0.id]?.stackID }
        for source in stacks() {
            // Without their old stack the words stay in the new one.
            guard let cards = returning[source.id] else { continue }
            for card in cards {
                guard let origin = gathered.moved[card.id] else { continue }
                if card.snapshot != origin.after {
                    // Learned meanwhile: that counts.
                    keepIntervals(of: [card], from: stack.steps, to: source.steps)
                } else if let state = card.learningState {
                    let before = LearningEngine.carried(origin.before, from: origin.steps, to: source.steps)
                    if before != origin.after { state.apply(before, rulesVersion: state.rulesVersion) }
                }
                if card.updatedAt == gathered.date { card.updatedAt = origin.updatedAt }
            }
            let gone = Set(cards.map(\.id))
            kept.removeAll { gone.contains($0.id) }
            stack.cards = kept
            source.cards.append(contentsOf: cards)
        }
        stack.cards = kept
        deleteCards(doomed)
        let stayed = kept.count { gathered.copies.contains($0.id) || gathered.moved[$0.id] != nil }
        if kept.isEmpty, !keepsStack { modelContext.delete(stack) }
        if let error = saveError("The words could not be saved. %@") { return .failure(error) }
        removeUnusedTags()
        maintenance.refresh()
        return .success(stayed)
    }

    /// Known only when every stack says the same.
    static func shared(_ codes: [String?]) -> String? {
        Set(codes).count == 1 ? codes[0] : nil
    }
}
