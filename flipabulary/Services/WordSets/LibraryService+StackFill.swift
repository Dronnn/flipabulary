import Foundation
import SwiftData

extension LibraryService {
    /// Writes what the learner has ticked. A text typed meanwhile in the card stays.
    func write(_ run: StackFillRun, into stack: VocabularyStack) -> Result<StackFillResult, LibraryWriteError> {
        var result = StackFillResult(stackID: stack.id, parts: run.parts)
        let cards = Dictionary(stack.cards.map { ($0.id, $0) }) { first, _ in first }
        var pairs = Set(stack.cards.map(CardDraft.Pair.init))
        var created: [VocabularyCard] = []
        var tagsByName: [String: [VocabularyCard]] = [:]
        // A second card with the same number would replace the first one, so this must be known for sure.
        let taken: Set<UUID>
        do { taken = Set(try self.cards(ids: run.chosen.filter(\.isNew).map(\.id)).map(\.id)) } catch {
            return .failure(unsaved("The words could not be saved. %@", error))
        }

        for item in run.chosen {
            if item.isNew {
                let draft = item.line.draft
                // The number of the word stays that of the card: the AI counts by it.
                guard !taken.contains(item.id), draft.validateBasic(stackExists: true).isValid, pairs.insert(draft.pair).inserted else {
                    result.leftOut += 1
                    continue
                }
                let card = VocabularyCard(
                    id: item.id, word: draft.trimmedWord, translation: draft.trimmedTranslation,
                    sourceExample: draft.sourceExample.nonBlank, translatedExample: draft.translatedExample.nonBlank,
                    phonetic: draft.phonetic.nonBlank, partOfSpeech: draft.partOfSpeech.nonBlank, stack: nil,
                    // A moment apart, so that they keep their order.
                    createdAt: clock.now.addingTimeInterval(Double(created.count) / 1_000)
                )
                modelContext.insert(card)
                created.append(card)
                item.tags.forEach { tagsByName[$0, default: []].append(card) }
                result.created[card.id] = WaitingWord(id: item.id, line: item.asked, tags: item.tags)
                result.createdLines[card.id] = TopicSetLine(CardDraft(card: card))
            } else if let card = cards[item.id] {
                let before = TopicSetLine(CardDraft(card: card))
                guard let after = Self.merged(item, into: before), after != before,
                      after.draft.validateBasic(stackExists: true).isValid,
                      // Changed into a word the stack has already.
                      after.draft.pair == before.draft.pair || pairs.insert(after.draft.pair).inserted else {
                    result.leftOut += 1
                    continue
                }
                put(after, into: card)
                result.changed[card.id] = .init(before: before, after: after)
            } else {
                result.leftOut += 1
            }
        }
        guard result.count > 0 else { return .success(result) }
        result.languagesBefore = [stack.wordLanguageCode, stack.translationLanguageCode]
        // Chosen anew since the run began: that stays.
        if result.languagesBefore == run.stackLanguages ?? result.languagesBefore {
            stack.wordLanguageCode = run.learned.code
            stack.translationLanguageCode = run.translation.code
        }
        result.languagesAfter = [stack.wordLanguageCode, stack.translationLanguageCode]
        stack.cards.append(contentsOf: created)
        let tags = Dictionary(resolveTags(Array(tagsByName.keys)).map { (SearchNormalizer.normalize($0.name), $0) }) { first, _ in first }
        // Names that are one tag come one after the other, and a card has it once.
        for name in tagsByName.keys.sorted() {
            guard let tag = tags[SearchNormalizer.normalize(name)] else { continue }
            tag.cards.append(contentsOf: (tagsByName[name] ?? []).filter { !$0.tags.contains(tag) })
        }
        if let error = saveError("The words could not be saved. %@") { return .failure(error) }
        maintenance.refresh()
        return .success(result)
    }

    /// Nil when the card is another word now.
    private static func merged(_ item: StackFillRun.Item, into card: TopicSetLine) -> TopicSetLine? {
        guard card.word == item.asked.word, card.translation == item.asked.translation else { return nil }
        var new = item.line
        // Changed in the card since the question: that counts more. The two halves of an example stay together.
        for path in [\TopicSetLine.phonetic, \.partOfSpeech] where card[keyPath: path] != item.asked[keyPath: path] {
            new[keyPath: path] = card[keyPath: path]
        }
        if card.example != item.asked.example || card.exampleTranslation != item.asked.exampleTranslation {
            new.example = card.example
            new.exampleTranslation = card.exampleTranslation
        }
        return new
    }

    private func put(_ line: TopicSetLine, into card: VocabularyCard) {
        let draft = line.draft
        card.word = draft.trimmedWord
        card.translation = draft.trimmedTranslation
        card.sourceExample = draft.sourceExample.nonBlank
        card.translatedExample = draft.translatedExample.nonBlank
        card.phonetic = draft.phonetic.nonBlank
        card.partOfSpeech = draft.partOfSpeech.nonBlank
        card.updatedAt = clock.now
    }

    /// The words that wait for a translation again. Cards changed or learned since then stay as they are.
    /// - Parameter keep: puts the words into their file before their cards are deleted. False when it cannot be written:
    ///   then nothing is taken back.
    func takeBack(_ result: StackFillResult, keep: ([WaitingWord]) -> Bool = { _ in true }) -> Result<[WaitingWord], LibraryWriteError> {
        guard let stack = stack(id: result.stackID) else { return .failure(.missingStack) }
        let chosen = wordsInSets
        var words: [WaitingWord] = [], doomed: [VocabularyCard] = []
        for card in stack.cards {
            if let written = result.changed[card.id], TopicSetLine(CardDraft(card: card)) == written.after {
                put(written.before, into: card)
            } else if let word = result.created[card.id], TopicSetLine(CardDraft(card: card)) == result.createdLines[card.id],
                      isUntouched(card, chosen: chosen), card.recording == nil {
                words.append(word)
                doomed.append(card)
            }
        }
        guard words.isEmpty || keep(words) else {
            modelContext.rollback()
            return .failure(.storage("The words could not be saved on this phone. Do not close the app, make some room and try again."))
        }
        // Chosen anew since then: that stays.
        if result.languagesBefore.count == 2, [stack.wordLanguageCode, stack.translationLanguageCode] == result.languagesAfter {
            (stack.wordLanguageCode, stack.translationLanguageCode) = (result.languagesBefore[0], result.languagesBefore[1])
        }
        deleteCards(doomed)
        if let error = saveError("The words could not be saved. %@") { return .failure(error) }
        removeUnusedTags()
        maintenance.refresh()
        return .success(words)
    }
}
