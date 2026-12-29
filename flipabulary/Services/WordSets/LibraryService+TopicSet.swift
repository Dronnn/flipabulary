import Foundation
import SwiftData

struct SavedTopicSet: Equatable, Sendable {
    let stackID: UUID
    let stackName: String
    let isNewStack: Bool
    let count: Int
    let cardIDs: [UUID]
    /// New words a day in this stack.
    let dailyLimit: Int
    /// How many a review that starts at once brings.
    var now = 0
    /// Words of the stack that can be reviewed now, with the new ones still allowed today.
    let today: Int
}

extension LibraryService {
    var savedPairs: [CardDraft.Pair] { cards().map(CardDraft.Pair.init) }

    /// The newest first, no more than the service takes.
    func wordsNotToRepeat(in stackID: UUID) -> [String] {
        (stack(id: stackID)?.cards ?? []).sorted { $0.createdAt > $1.createdAt }.map(\.word).filter { $0.count <= 60 }.prefix(300).map { $0 }
    }

    /// All words or none. Words the stack already has are left out.
    func save(_ set: TopicSet) -> Result<SavedTopicSet, LibraryWriteError> {
        let existing = set.stackID.flatMap { stack(id: $0) }
        if set.stackID != nil, existing == nil { return .failure(.missingStack) }

        var pairs = Set(existing?.cards.map(CardDraft.Pair.init) ?? [])
        let drafts = set.chosen.map(\.line.draft).filter {
            $0.validateBasic(stackExists: true).isValid && pairs.insert($0.pair).inserted
        }
        guard !drafts.isEmpty else { return .failure(.storage("These words are already in the stack.")) }

        let stack: VocabularyStack
        if let existing {
            stack = existing
        } else {
            let name = unusedStackName(set.title.trimmingCharacters(in: .whitespacesAndNewlines)), others = stacks()
            if let error = nameError(name, among: others) { return .failure(error) }
            stack = newStack(named: name, above: others)
            stack.wordLanguageCode = set.request.learned?.code
            stack.translationLanguageCode = set.request.translation?.code
        }
        let cards = drafts.enumerated().map { index, draft in
            let card = VocabularyCard(
                word: draft.trimmedWord,
                translation: draft.trimmedTranslation,
                sourceExample: draft.sourceExample.nonBlank,
                translatedExample: draft.translatedExample.nonBlank,
                phonetic: draft.phonetic.nonBlank,
                partOfSpeech: draft.partOfSpeech.nonBlank,
                stack: nil,
                // A moment apart, so that they keep their order.
                createdAt: clock.now.addingTimeInterval(Double(index) / 1_000)
            )
            modelContext.insert(card)
            return card
        }
        stack.cards.append(contentsOf: cards)
        if let error = saveError("The words could not be saved. %@") { return .failure(error) }
        maintenance.refresh()
        return .success(SavedTopicSet(
            stackID: stack.id, stackName: stack.displayName, isNewStack: existing == nil,
            count: cards.count, cardIDs: cards.map(\.id), dailyLimit: stack.newCardsPerDay,
            now: (try? maintenance.sessionQueue(of: stack, config: stack.makeSessionConfig(globalRules: preferences.preferences.rules, seed: 0), now: clock.now))?.count ?? 0,
            today: maintenance.dueCount(scopeID: stack.id) ?? 0
        ))
    }
}
