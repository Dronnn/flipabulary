import Foundation
import SwiftData

extension LibraryService {
    func importPlan(_ plan: ImportPlan, destinationStackID: UUID?) -> Result<ImportSummary, LibraryWriteError> {
        var stackCache: [String: VocabularyStack] = [:]
        for stack in stacks() {
            for key in stack.nameKeys where stackCache[key] == nil { stackCache[key] = stack }
        }
        var tagCache: [String: VocabularyTag] = [:]
        for tag in tags() {
            tagCache[SearchNormalizer.normalize(tag.name)] = tag
        }

        var imported = 0
        var skipped = plan.skippedRows - (plan.keepsUntranslated ? plan.untranslatedCount : 0)
        var waiting: [UUID: [WaitingWord]] = [:]
        var usedStacks = Set<String>()
        var newStacks: [VocabularyStack] = []
        let importDate = clock.now
        let topSortOrder = (stacks().map(\.sortOrder).min() ?? 0) - 1

        func normalized(_ value: String) -> String {
            SearchNormalizer.normalize(value)
        }

        func sanitizedStackName(_ raw: String) -> String {
            let cleaned = raw
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let base = cleaned.isEmpty ? L10n.text("Imported words") : cleaned
            return String(base.prefix(60))
        }

        func stack(named raw: String) -> VocabularyStack {
            let name = sanitizedStackName(raw)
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

        var duplicateKeys: [UUID: Set<String>] = [:]
        // Cards join their stacks and tags in one step at the end; one by one is slow for thousands of cards.
        var newCards: [UUID: (stack: VocabularyStack, cards: [VocabularyCard])] = [:]
        var taggedCards: [UUID: (tag: VocabularyTag, cards: [VocabularyCard])] = [:]

        func importCards(_ cards: [ImportedCard], into stack: VocabularyStack) {
            let stackID = stack.id
            var keys = duplicateKeys[stackID] ?? Set(
                stack.cards.map { normalized($0.word) + "\u{1f}" + normalized($0.translation) }
            )

            for card in cards {
                guard card.fitsCardLimits else {
                    skipped += 1
                    continue
                }
                let word = card.word.trimmingCharacters(in: .whitespacesAndNewlines)
                let translation = card.translation.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = normalized(word) + "\u{1f}" + normalized(translation)
                guard keys.insert(key).inserted else {
                    skipped += 1
                    continue
                }

                let created = importDate.addingTimeInterval(Double(imported + 1) / 1_000)
                let model = VocabularyCard(
                    word: word,
                    translation: translation,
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
                usedStacks.insert(stack.name)
            }
            duplicateKeys[stackID] = keys
        }

        /// Words the stack does not have yet; they are no cards until they have a translation.
        func keepUntranslated(_ deck: ImportedDeck, for stack: VocabularyStack) {
            guard plan.keepsUntranslated, !deck.untranslated.isEmpty else { return }
            // "si" and "sí" are two words.
            var known = Set((stack.cards + (newCards[stack.id]?.cards ?? [])).map { $0.word.lowercased() })
            known.formUnion((waiting[stack.id] ?? []).map { $0.line.word.lowercased() })
            for card in deck.untranslated {
                guard known.insert(card.word.lowercased()).inserted else {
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
                destination = stack(named: plan.suggestedStackName)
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

        for stack in newStacks where !usedStacks.contains(stack.name) {
            modelContext.delete(stack)
        }

        if let error = saveError("The imported words could not be saved. %@") { return .failure(error) }

        maintenance.refresh()
        return .success(
            ImportSummary(
                imported: imported,
                skipped: skipped,
                stacks: usedStacks.sorted(),
                waiting: waiting
            )
        )
    }
}
