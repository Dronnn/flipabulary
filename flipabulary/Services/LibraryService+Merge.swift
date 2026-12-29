import Foundation
import SwiftData

struct StackMergeResult {
    let stack: VocabularyStack
    let mergedCardCount: Int
    let duplicateCount: Int
    let removedStackCount: Int
}

extension LibraryService {
    func mergeStacks(
        _ stackIDs: [UUID],
        named rawName: String,
        deleteOriginals: Bool
    ) -> Result<StackMergeResult, LibraryWriteError> {
        let ids = uniqueIDs(stackIDs)
        guard ids.count >= 2 else {
            return .failure(.invalidName("Select at least two stacks to merge."))
        }

        let selected = ids.compactMap { stack(id: $0) }
        guard selected.count == ids.count else {
            return .failure(.storage("The selected stacks are no longer available."))
        }

        let allStacks = stacks()
        let selectedIDs = Set(ids)
        let remaining = deleteOriginals ? allStacks.filter { !selectedIDs.contains($0.id) || $0.isDefault } : allStacks
        if let error = nameError(rawName, among: remaining) { return .failure(error) }
        let merged = newStack(named: rawName, above: allStacks)
        // Known only when every stack says the same.
        merged.wordLanguageCode = Self.shared(selected.map(\.wordLanguageCode))
        merged.translationLanguageCode = Self.shared(selected.map(\.translationLanguageCode))

        let protectedStackIDs = Set(selected.filter(\.isDefault).map(\.id))
        let groups = groupedCards(in: selected)
        var removedCardIDMap: [UUID: UUID] = [:]
        var duplicateCount = 0
        // Written once and after the library: every change of the settings encodes them all.
        var speech = preferences.preferences.speech
        var joining: [VocabularyCard] = []
        var duplicates: [VocabularyCard] = []
        let now = clock.now

        for group in groups {
            guard let winner = bestCard(in: group) else { continue }
            duplicateCount += max(0, group.count - 1)

            let winnerIsProtected = isProtected(winner, protectedStackIDs: protectedStackIDs)
            let mergedCard: VocabularyCard
            if deleteOriginals && !winnerIsProtected {
                mergedCard = winner
            } else {
                mergedCard = copyCard(winner, now: now)
                speech.copyVoice(from: winner.id, to: mergedCard.id)
            }
            if let steps = winner.stack?.steps { keepIntervals(of: [mergedCard], from: steps, to: merged.steps) }
            joining.append(mergedCard)

            mergeFields(from: group, into: mergedCard, winner: winner, speech: &speech, now: now)

            if deleteOriginals {
                for card in group where card.id != winner.id && !isProtected(card, protectedStackIDs: protectedStackIDs) {
                    removedCardIDMap[card.id] = mergedCard.id
                    moveAnswers(from: card, to: mergedCard)
                    // The chart of learned words begins with the word.
                    mergedCard.createdAt = min(mergedCard.createdAt, card.createdAt)
                    duplicates.append(card)
                }
            }
        }

        // Read before they are deleted.
        let removedStackIDs = deleteOriginals ? Set(selected.filter { !$0.isDefault }.map(\.id)) : []
        if deleteOriginals {
            let removedStacks = selected.filter { !$0.isDefault }
            // Detached first, so deleting a stack can never take the words that moved to the merged one with it.
            for stack in removedStacks {
                _ = detachCards(from: stack)
                modelContext.delete(stack)
            }
            deleteCards(duplicates)
            do {
                try moveSessions(from: Array(removedStackIDs), to: merged.id)
            } catch {
                return .failure(unsaved("The merged stack could not be saved. %@", error))
            }
        }
        merged.cards = joining

        if let error = saveError("The merged stack could not be saved. %@") { return .failure(error) }
        removeUnusedTags()
        games?.moveWords(removedCardIDMap)

        var updatedPreferences = preferences.preferences
        updatedPreferences.selectedStackID = merged.id
        updatedPreferences.speech = speech
        if deleteOriginals {
            if let widgetStackID = updatedPreferences.widgetDefaults.stackID,
               removedStackIDs.contains(widgetStackID) {
                updatedPreferences.widgetDefaults.stackID = merged.id
            }
            let games = updatedPreferences.gameChoice.stacks
            if games.contains(where: removedStackIDs.contains) {
                updatedPreferences.gameChoice.stacks = games.filter { !removedStackIDs.contains($0) } + [merged.id]
            }
            updatedPreferences.lockScreen.replaceStacks(Set(removedStackIDs), with: merged.id)
            updatedPreferences.lockScreen.replaceCards(removedCardIDMap)
            if let reminderStackID = updatedPreferences.reminders.stackID,
               removedStackIDs.contains(reminderStackID) {
                updatedPreferences.reminders.stackID = merged.id
            }
            updatedPreferences.widgetWordSets = updatedPreferences.widgetWordSets.map { set in
                var seen = Set<UUID>()
                var cardIDs: [UUID] = []
                for cardID in set.cardIDs {
                    let mapped = removedCardIDMap[cardID] ?? cardID
                    if seen.insert(mapped).inserted {
                        cardIDs.append(mapped)
                    }
                }
                var updated = set
                updated.cardIDs = cardIDs
                return updated
            }
        }
        preferences.preferences = updatedPreferences
        maintenance.publishSnapshot()

        return .success(
            StackMergeResult(
                stack: merged,
                mergedCardCount: groups.count,
                duplicateCount: duplicateCount,
                removedStackCount: removedStackIDs.count
            )
        )
    }
}

private extension LibraryService {
    func uniqueIDs(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    func groupedCards(in stacks: [VocabularyStack]) -> [[VocabularyCard]] {
        var groups: [[String]: [VocabularyCard]] = [:]
        var order: [[String]] = []
        for stack in stacks {
            let cards = stack.cards.sorted {
                if $0.createdAt == $1.createdAt {
                    return $0.id.uuidString < $1.id.uuidString
                }
                return $0.createdAt < $1.createdAt
            }
            for card in cards {
                let key = mergeKey(word: card.word, translation: card.translation)
                if groups[key] == nil {
                    order.append(key)
                }
                groups[key, default: []].append(card)
            }
        }
        return order.compactMap { groups[$0] }.flatMap(apart)
    }

    /// A word with a recording of its own stays a word of its own: a recording cannot be made again.
    func apart(_ group: [VocabularyCard]) -> [[VocabularyCard]] {
        guard group.contains(where: { $0.recording != nil }), let winner = bestCard(in: group) else { return [group] }
        let word = SearchNormalizer.normalize(winner.word)
        var recording = winner.recording, alone: Set<UUID> = []
        for card in group where card.id != winner.id {
            guard let own = card.recording else { continue }
            if SearchNormalizer.normalize(card.word) != word || (recording ?? own) != own { alone.insert(card.id) } else { recording = own }
        }
        return [group.filter { !alone.contains($0.id) }] + group.filter { alone.contains($0.id) }.map { [$0] }
    }

    /// The two texts apart: joined to one, a separator inside a word could make two words the same.
    func mergeKey(word: String, translation: String) -> [String] {
        [SearchNormalizer.normalize(word), SearchNormalizer.normalize(translation)].sorted()
    }

    /// The one that waits for the longest interval, then the one answered most and last, then the older one.
    /// Not the number of the step: the stacks can have different steps.
    func bestCard(in group: [VocabularyCard]) -> VocabularyCard? {
        func progress(_ card: VocabularyCard) -> (Int, Double, Int, Int, Int, Date) {
            guard let state = card.learningState else { return (0, 0, 0, 0, 0, .distantPast) }
            let part = switch state.lifecycle {
            case .new: 0
            case .learning: 1
            case .learned: 2
            }
            let steps = card.stack?.steps ?? []
            let interval = state.lifecycle == .learning && steps.indices.contains(state.stepIndex) ? steps[state.stepIndex] : 0
            let stage = state.lifecycle == .learned ? state.reviewStageIndex : state.stepIndex
            return (part, interval, stage, state.totalGrades, state.repeatCount, state.lastGradedAt ?? .distantPast)
        }
        return group.min { lhs, rhs in
            let left = progress(lhs), right = progress(rhs)
            if left != right { return left > right }
            return (lhs.createdAt, lhs.id.uuidString) < (rhs.createdAt, rhs.id.uuidString)
        }
    }

    func isProtected(_ card: VocabularyCard, protectedStackIDs: Set<UUID>) -> Bool {
        guard let stackID = card.stack?.id else { return false }
        return protectedStackIDs.contains(stackID)
    }

    func copyCard(_ source: VocabularyCard, now: Date) -> VocabularyCard {
        let copy = VocabularyCard(
            word: source.word,
            translation: source.translation,
            sourceExample: source.sourceExample,
            translatedExample: source.translatedExample,
            phonetic: source.phonetic,
            partOfSpeech: source.partOfSpeech,
            stack: nil,
            createdAt: now
        )
        copy.difficultOverride = source.difficultOverride
        copy.recording = source.recording
        copy.updatedAt = now
        modelContext.insert(copy)

        if let sourceState = source.learningState {
            let state = copy.learningState ?? CardLearningState(card: copy)
            if copy.learningState == nil {
                modelContext.insert(state)
                copy.learningState = state
            }
            state.apply(sourceState.snapshot, rulesVersion: sourceState.rulesVersion)
            state.totalGrades = sourceState.totalGrades
        }
        return copy
    }

    func mergeFields(
        from group: [VocabularyCard],
        into target: VocabularyCard,
        winner: VocabularyCard,
        speech: inout SpeechSettings,
        now: Date
    ) {
        let winnerWord = SearchNormalizer.normalize(winner.word)
        let winnerTranslation = SearchNormalizer.normalize(winner.translation)

        for card in group where card.id != winner.id {
            let word = SearchNormalizer.normalize(card.word)
            let translation = SearchNormalizer.normalize(card.translation)

            // The same direction first: "hotel" to "hotel" matches both ways.
            if word == winnerWord && translation == winnerTranslation {
                target.sourceExample = CardDraft.joinedExamples(target.sourceExample, card.sourceExample)
                target.translatedExample = CardDraft.joinedExamples(target.translatedExample, card.translatedExample)
                target.phonetic = target.phonetic.nonBlank ?? card.phonetic.nonBlank
                target.partOfSpeech = target.partOfSpeech.nonBlank ?? card.partOfSpeech.nonBlank
                target.recording = target.recording ?? card.recording
                speech.copyVoice(from: card.id, to: target.id)
            } else if word == winnerTranslation && translation == winnerWord {
                target.sourceExample = CardDraft.joinedExamples(target.sourceExample, card.translatedExample)
                target.translatedExample = CardDraft.joinedExamples(target.translatedExample, card.sourceExample)
            }
        }

        var tags: [VocabularyTag] = []
        var seenTags = Set<String>()
        for tag in group.flatMap(\.tags) where seenTags.insert(SearchNormalizer.normalize(tag.name)).inserted {
            tags.append(tag)
        }
        if Set(target.tags.map(\.id)) != Set(tags.map(\.id)) {
            target.tags = tags
        }

        if group.contains(where: { $0.difficultOverride == true }) {
            target.difficultOverride = true
        }
        target.updatedAt = now
    }

    /// The history of a word that is removed goes on under the word that stays: reviews and practice.
    func moveAnswers(from source: VocabularyCard, to target: VocabularyCard) {
        let events = source.reviewEvents
        if !events.isEmpty {
            source.reviewEvents = []
            events.forEach { $0.cardID = target.id }
            target.reviewEvents.append(contentsOf: events)
        }
        let practice = source.practiceAnswers
        if !practice.isEmpty {
            source.practiceAnswers = []
            practice.forEach { $0.cardID = target.id }
            target.practiceAnswers.append(contentsOf: practice)
        }
    }
}
