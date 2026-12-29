import Foundation
import SwiftData

extension LibraryService {
    /// - Parameter alreadyWaiting: words of a stack that wait for a translation.
    func importPlan(
        _ plan: ImportPlan, destinationStackID: UUID?, alreadyWaiting: (UUID) -> [WaitingWord] = { _ in [] }
    ) -> Result<ImportSummary, LibraryWriteError> {
        let known: [VocabularyStack], knownTags: [VocabularyTag]
        do { (known, knownTags) = try (maintenance.fetchStacks(), fetchTags()) } catch {
            // Not an empty library: every stack would be made a second time.
            return .failure(unsaved("The imported words could not be saved. %@", error))
        }
        var stackCache = Self.byName(known)
        var tagCache: [String: VocabularyTag] = [:]
        for tag in knownTags {
            tagCache[SearchNormalizer.normalize(tag.name)] = tag
        }

        var imported = 0
        var skipped = plan.skippedRows - (plan.keepsUntranslated ? plan.untranslatedCount : 0)
        var waiting: [UUID: [WaitingWord]] = [:]
        var usedStacks = Set<String>()
        var newStacks: [VocabularyStack] = []
        var summary = ImportSummary(imported: 0, skipped: 0, stacks: [])
        let importDate = clock.now
        let topSortOrder = (known.map(\.sortOrder).min() ?? 0) - 1

        func normalized(_ value: String) -> String {
            SearchNormalizer.normalize(value)
        }

        func stack(named raw: String) -> VocabularyStack {
            let name = ImportedDeck.cleanName(raw)
            let key = normalized(name)
            // Same name as an existing stack (normalized): import into it.
            if let existing = stackCache[key] { return existing }
            let stack = VocabularyStack(
                name: name,
                createdAt: importDate,
                sortOrder: topSortOrder - newStacks.count
            )
            stack.wordLanguageCode = plan.wordLanguageCode
            stack.translationLanguageCode = plan.translationLanguageCode
            modelContext.insert(stack)
            newStacks.append(stack)
            stackCache[key] = stack
            return stack
        }

        func tag(named raw: String) -> VocabularyTag? {
            let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
            guard !name.isEmpty else { return nil }
            let key = normalized(name)
            if let existing = tagCache[key] { return existing }
            let tag = VocabularyTag(name: name, createdAt: importDate)
            modelContext.insert(tag)
            tagCache[key] = tag
            return tag
        }

        var filters: [UUID: ImportFilter] = [:]
        func filter(of stack: VocabularyStack) -> ImportFilter {
            filters[stack.id] ?? ImportFilter(cards: stack.cards, waiting: alreadyWaiting(stack.id))
        }

        // Cards join their stacks and tags in one step at the end; one by one is slow for thousands of cards.
        var newCards: [UUID: (stack: VocabularyStack, cards: [VocabularyCard])] = [:]
        var taggedCards: [UUID: (tag: VocabularyTag, cards: [VocabularyCard])] = [:]

        func importCards(_ cards: [ImportedCard], into stack: VocabularyStack) {
            let stackID = stack.id
            var filter = filter(of: stack)

            for card in cards {
                guard filter.takes(card) else {
                    skipped += 1
                    continue
                }

                let created = importDate.addingTimeInterval(Double(imported + 1) / 1_000)
                let model = VocabularyCard(
                    word: card.draft.trimmedWord,
                    translation: card.draft.trimmedTranslation,
                    sourceExample: card.example,
                    translatedExample: card.translatedExample,
                    phonetic: card.phonetic,
                    partOfSpeech: card.partOfSpeech,
                    stack: nil,
                    createdAt: created
                )
                model.updatedAt = created
                modelContext.insert(model)
                newCards[stackID, default: (stack, [])].cards.append(model)
                var seenTags = Set<UUID>()
                for tag in card.tags.compactMap(tag(named:)) where seenTags.insert(tag.id).inserted {
                    taggedCards[tag.id, default: (tag, [])].cards.append(model)
                }
                imported += 1
                summary.cardIDs.insert(model.id)
                usedStacks.insert(stack.name)
            }
            filters[stackID] = filter
        }

        /// Words the stack does not have yet; they are no cards until they have a translation.
        func keepUntranslated(_ deck: ImportedDeck, for stack: VocabularyStack) {
            guard plan.keepsUntranslated, !deck.untranslated.isEmpty else { return }
            var filter = filter(of: stack)
            for card in deck.untranslated {
                guard filter.keeps(card) else {
                    skipped += 1
                    continue
                }
                let line = TopicSetLine(
                    word: card.word, translation: "", example: card.example ?? "", exampleTranslation: card.translatedExample ?? "",
                    phonetic: card.phonetic ?? "", partOfSpeech: card.partOfSpeech ?? ""
                )
                waiting[stack.id, default: []].append(WaitingWord(line: line, tags: card.tags))
                usedStacks.insert(stack.name)
            }
            filters[stack.id] = filter
        }

        if plan.usesDeckNames {
            for deck in plan.decks where !deck.cards.isEmpty || (plan.keepsUntranslated && !deck.untranslated.isEmpty) {
                let destination = stack(named: deck.name)
                importCards(deck.cards, into: destination)
                keepUntranslated(deck, for: destination)
            }
        } else {
            let destination: VocabularyStack
            if let destinationStackID {
                guard let existing = self.stack(id: destinationStackID) else {
                    return .failure(.missingStack)
                }
                destination = existing
            } else {
                // Chosen as a new stack: found only now, another window may have taken the name meanwhile.
                destination = stack(named: plan.newStackName.map { unusedStackName($0, among: known) } ?? plan.suggestedStackName)
            }
            for deck in plan.decks {
                importCards(deck.cards, into: destination)
                keepUntranslated(deck, for: destination)
            }
        }

        for (stack, cards) in newCards.values {
            stack.cards.append(contentsOf: cards)
        }
        for (tag, cards) in taggedCards.values {
            tag.cards.append(contentsOf: cards)
        }

        for stack in newStacks {
            if usedStacks.contains(stack.name) { summary.newStackIDs.insert(stack.id) } else { modelContext.delete(stack) }
        }
        summary.stackIDs = Set(newCards.keys).union(waiting.keys)
        // The learner has said what they are; a stack that knows its languages keeps them.
        for id in summary.stackIDs.subtracting(summary.newStackIDs) {
            guard plan.wordLanguageCode != nil, let stack = self.stack(id: id),
                  stack.wordLanguageCode == nil, stack.translationLanguageCode == nil else { continue }
            stack.wordLanguageCode = plan.wordLanguageCode
            stack.translationLanguageCode = plan.translationLanguageCode
            summary.newLanguages[id] = [plan.wordLanguageCode, plan.translationLanguageCode]
        }

        if let error = saveError("The imported words could not be saved. %@") { return .failure(error) }

        maintenance.refresh()
        summary.imported = imported
        summary.skipped = skipped
        summary.stacks = usedStacks.sorted()
        summary.waiting = waiting
        return .success(summary)
    }

    /// Cards changed or learned since then stay, and their stack with them. Returns how many stayed.
    /// - Parameter inUse: new stacks that have got other words meanwhile.
    func takeBack(_ summary: ImportSummary, keeping inUse: Set<UUID> = []) -> Result<Int, LibraryWriteError> {
        let stacks: [VocabularyStack]
        do { stacks = try maintenance.fetchStacks().filter { summary.stackIDs.contains($0.id) } } catch {
            return .failure(unsaved("The words could not be saved. %@", error))
        }
        let chosen = wordsInSets
        var stayed = 0
        for stack in stacks {
            let made = stack.cards.filter { summary.cardIDs.contains($0.id) }
            let doomed = made.filter { isUntouched($0, chosen: chosen) && $0.recording == nil }
            stayed += made.count - doomed.count
            let rest = stack.cards.count - doomed.count
            deleteCards(doomed)
            if summary.newStackIDs.contains(stack.id), rest == 0, !inUse.contains(stack.id) {
                modelContext.delete(stack)
            } else if summary.newLanguages[stack.id] == [stack.wordLanguageCode, stack.translationLanguageCode] {
                // Chosen anew since then: that stays.
                stack.wordLanguageCode = nil
                stack.translationLanguageCode = nil
            }
        }
        if let error = saveError("The words could not be saved. %@") { return .failure(error) }
        removeUnusedTags()
        maintenance.refresh()
        return .success(stayed)
    }

    /// How many of these words are not added, because the stacks have them already or the list has them twice.
    func duplicates(in plan: ImportPlan, destinationStackID: UUID?, alreadyWaiting: (UUID) -> [WaitingWord] = { _ in [] }) -> Int {
        let byName = plan.usesDeckNames ? Self.byName(stacks()) : [:]
        var filters: [String: ImportFilter] = [:]
        var count = 0
        for deck in plan.decks {
            let place = plan.usesDeckNames ? SearchNormalizer.normalize(ImportedDeck.cleanName(deck.name)) : ""
            let stack = plan.usesDeckNames ? byName[place] : stack(id: destinationStackID)
            var filter = filters[place] ?? ImportFilter(cards: stack?.cards ?? [], waiting: stack.map { alreadyWaiting($0.id) } ?? [])
            count += deck.cards.count { !filter.takes($0) }
            if plan.keepsUntranslated { count += deck.untranslated.count { !filter.keeps($0) } }
            filters[place] = filter
        }
        return count
    }

    /// The first stack counts when two have the same name.
    private static func byName(_ stacks: [VocabularyStack]) -> [String: VocabularyStack] {
        stacks.reduce(into: [:]) { result, stack in
            for key in stack.nameKeys where result[key] == nil { result[key] = stack }
        }
    }
}
