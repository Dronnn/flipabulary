import Foundation
import SwiftData

enum LibraryProjection {
    static func displayModels(
        cards: [VocabularyCard],
        stacks: [VocabularyStack],
        globalRules: LearningRules,
        recentGradesByCard: [UUID: [CardHistoryItem]]
    ) -> [CardDisplayModel] {
        let rules = Dictionary(stacks.map { ($0.id, $0.effectiveRules(global: globalRules)) }, uniquingKeysWith: { first, _ in first })
        return cards.compactMap { card in
            guard let stack = card.stack, let rules = rules[stack.id] else { return nil }
            return displayModel(card: card, stack: stack, rules: rules, recentGrades: recentGradesByCard[card.id] ?? [])
        }
    }

    static func displayModel(
        card: VocabularyCard,
        stack: VocabularyStack,
        rules: LearningRules,
        recentGrades: [CardHistoryItem]
    ) -> CardDisplayModel {
        let state = card.learningState
        let ladder = RepeatLadder(
            rules: rules, lifecycle: state?.lifecycle ?? .new,
            stepIndex: state?.stepIndex ?? 0, stage: state?.reviewStageIndex ?? 0
        )
        return CardDisplayModel(
            id: card.id,
            word: card.word,
            translation: card.translation,
            sourceExample: card.sourceExample,
            translatedExample: card.translatedExample,
            phonetic: card.phonetic,
            partOfSpeech: card.partOfSpeech,
            stackID: stack.id,
            stackName: stack.displayName,
            tagNames: card.tags.map(\.name).sorted(),
            lifecycle: state?.lifecycle ?? .new,
            repeatCount: ladder.reached,
            threshold: ladder.count,
            nextDueAt: state?.nextDueAt,
            createdAt: card.createdAt,
            recentGrades: recentGrades,
            difficultOverride: card.difficultOverride,
            wordLanguage: card.stack?.wordLanguageCode,
            translationLanguage: card.stack?.translationLanguageCode
        )
    }

    static func candidates(_ cards: [VocabularyCard]) -> [LearningEngine.QueueCandidate] {
        cards.map { card in
            LearningEngine.QueueCandidate(
                id: card.id,
                lifecycle: card.learningState?.lifecycle ?? .new,
                nextDueAt: card.learningState?.nextDueAt,
                createdAt: card.createdAt
            )
        }
    }

    static func widgetSnapshot(
        stacks: [VocabularyStack],
        cards: [VocabularyCard],
        records: [DailyAdmissionRecord],
        preferences: AppPreferences,
        now: Date,
        calendar: Calendar
    ) -> WidgetSnapshot {
        let today = CalendarTools.dayKey(for: now, calendar: calendar)
        let takenToday = Dictionary(
            records.filter { $0.dayKey == today }.map { ($0.stackID, $0.cardIDs.count) }, uniquingKeysWith: { _, last in last }
        )
        let cardsByStack = Dictionary(grouping: cards) { $0.stack?.id }
        let stacks = stacks.map { stack in
            let rules = stack.effectiveRules(global: preferences.rules)
            let cards = (cardsByStack[stack.id] ?? []).map { widgetCard($0, rules: rules, now: now, calendar: calendar) }
            return WidgetStackSnapshot(
                id: stack.id,
                name: stack.displayName,
                // The finished values: every comparison of two models would read the store again.
                cards: cards.sorted { $0.createdAt < $1.createdAt },
                newCardsPerDay: stack.newCardsPerDay,
                remainingNewCards: max(0, stack.newCardsPerDay - (takenToday[stack.id] ?? 0))
            )
        }
        let cardsByID = Dictionary(stacks.flatMap(\.cards).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let wordSets = preferences.widgetWordSets.map { set in
            var seen = Set<UUID>()
            return WidgetWordSetSnapshot(
                id: set.id, name: set.name,
                cards: set.cardIDs.filter { seen.insert($0).inserted }.compactMap { cardsByID[$0] }
            )
        }
        let defaults = preferences.widgetDefaults
        return WidgetSnapshot(
            schemaVersion: WidgetSnapshot.currentSchemaVersion,
            generatedAt: now,
            stacks: stacks,
            defaultStackID: stacks.first { $0.id == defaults.stackID }?.id,
            defaultSort: defaults.sort,
            defaultShowTranslations: defaults.showTranslations,
            languageCode: preferences.language.flatMap { $0.isSystem ? nil : $0.rawValue },
            wordSets: wordSets,
            defaultWordSetID: wordSets.first { $0.id == defaults.wordSetID }?.id,
            lockScreen: preferences.lockScreen
        ).projected(at: now, calendar: calendar)
    }

    private static func widgetCard(_ card: VocabularyCard, rules: LearningRules, now: Date, calendar: Calendar) -> WidgetCardSnapshot {
        let state = LearningEngine.reconcileDecay(card.snapshot, rules: rules, at: now, calendar: calendar).after
        let ladder = RepeatLadder(rules: rules, snapshot: state)
        return WidgetCardSnapshot(
            id: card.id,
            word: card.word,
            translation: card.translation,
            lifecycle: state.lifecycle.rawValue,
            repeatCount: ladder.reached,
            threshold: ladder.count,
            dueAt: state.nextDueAt,
            createdAt: card.createdAt,
            phonetic: card.phonetic,
            reviewedAt: state.lastGradedAt
        )
    }
}

/// Counted from the words. What is due depends on the moment: `projected(at:)` adds it.
private extension WidgetStackSnapshot {
    init(id: UUID, name: String, cards: [WidgetCardSnapshot], newCardsPerDay: Int, remainingNewCards: Int) {
        self.init(
            id: id, name: name, savedCount: cards.count, dueCount: 0,
            learnedCount: cards.count(in: .learned), learningCount: cards.count(in: .learning), newCount: cards.count(in: .new),
            cards: cards, newCardsPerDay: newCardsPerDay, remainingNewCards: remainingNewCards
        )
    }
}

private extension WidgetWordSetSnapshot {
    init(id: UUID, name: String, cards: [WidgetCardSnapshot]) {
        self.init(
            id: id, name: name, cards: cards, savedCount: cards.count, dueCount: 0,
            learnedCount: cards.count(in: .learned), learningCount: cards.count(in: .learning), newCount: cards.count(in: .new)
        )
    }
}

private extension [WidgetCardSnapshot] {
    func count(in lifecycle: CardLifecycle) -> Int { reduce(0) { $0 + ($1.lifecycle == lifecycle.rawValue ? 1 : 0) } }
}
