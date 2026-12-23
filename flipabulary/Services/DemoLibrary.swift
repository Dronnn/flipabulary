#if DEBUG
import Foundation
import SwiftData

/// Words for UI tests and for work on the screens.
@MainActor
enum DemoLibrary {
    /// Fills a library without words when the launch asks for it.
    static func seed(in context: ModelContext, stacks: [VocabularyStack], home: VocabularyStack, now: Date, calendar: Calendar) throws {
        guard stacks.allSatisfy(\.cards.isEmpty) else { return }
        if let file = StoreDemo.file {
            try StoreDemo.seed(from: file, context: context, stack: home, now: now, calendar: calendar)
        } else if DebugLaunch.has("-UITestLargeLibrary") {
            home.shuffleOrder = false
            seedLargeLibrary(context: context, stack: home, now: now)
        } else if DebugLaunch.has("-UITestDemoData") {
            home.shuffleOrder = false
            seedDemo(context: context, stack: home, now: now)
            guard !stacks.contains(where: { $0.name == "Spanish B1" }) else { return }
            context.insert(VocabularyStack(name: "Spanish B1", createdAt: now.addingTimeInterval(-86_400)))
        }
    }

    private static func seedLargeLibrary(context: ModelContext, stack: VocabularyStack, now: Date) {
        for index in 0..<800 {
            context.insert(VocabularyCard(
                word: "word \(index)",
                translation: "перевод \(index)",
                stack: stack,
                createdAt: now.addingTimeInterval(Double(index) / 1_000)
            ))
        }
    }

    private static func seedDemo(context: ModelContext, stack: VocabularyStack, now: Date) {
        let tag = VocabularyTag(name: "B1", createdAt: now.addingTimeInterval(-200_000))
        context.insert(tag)

        struct Fixture {
            let word: String
            let translation: String
            let sourceExample: String
            let translatedExample: String
            let phonetic: String
            let partOfSpeech: String
            let count: Int
            let lifecycle: CardLifecycle
            let dueOffset: TimeInterval?
            let grades: [ReviewGrade]
        }

        let fixtures: [Fixture] = [
            Fixture(
                word: "ephemeral",
                translation: "мимолетный",
                sourceExample: "Fame can be ephemeral.",
                translatedExample: "Слава может быть мимолетной.",
                phonetic: "ɪˈfem(ə)rəl",
                partOfSpeech: "adj",
                count: 3,
                lifecycle: .learning,
                dueOffset: -120,
                grades: [.good, .good, .good]
            ),
            Fixture(
                word: "ubiquitous",
                translation: "вездесущий",
                sourceExample: "Phones are ubiquitous now.",
                translatedExample: "Телефоны сейчас повсюду.",
                phonetic: "juːˈbɪkwɪtəs",
                partOfSpeech: "adj",
                count: 5,
                lifecycle: .learned,
                dueOffset: 86_400,
                grades: [.good, .good, .good, .good, .good]
            ),
            Fixture(
                word: "mitigate",
                translation: "смягчать",
                sourceExample: "We can mitigate the risk.",
                translatedExample: "Мы можем смягчить риск.",
                phonetic: "ˈmɪtɪɡeɪt",
                partOfSpeech: "vt",
                count: 1,
                lifecycle: .learning,
                dueOffset: -30,
                grades: [.good]
            ),
            Fixture(
                word: "resilient",
                translation: "устойчивый",
                sourceExample: "Children are wonderfully resilient.",
                translatedExample: "Дети удивительно устойчивы.",
                phonetic: "rɪˈzɪliənt",
                partOfSpeech: "adj",
                count: 2,
                lifecycle: .learning,
                dueOffset: 3_600,
                grades: [.good, .good]
            ),
            Fixture(
                word: "ambiguous",
                translation: "двусмысленный",
                sourceExample: "The answer was ambiguous.",
                translatedExample: "Ответ был двусмысленным.",
                phonetic: "amˈbɪɡjuəs",
                partOfSpeech: "adj",
                count: 4,
                lifecycle: .learning,
                dueOffset: -60,
                grades: [.good, .good, .good, .good]
            )
        ]

        for (index, fixture) in fixtures.enumerated() {
            let card = VocabularyCard(
                word: fixture.word,
                translation: fixture.translation,
                sourceExample: fixture.sourceExample,
                translatedExample: fixture.translatedExample,
                phonetic: fixture.phonetic,
                partOfSpeech: fixture.partOfSpeech,
                stack: stack,
                tags: [tag],
                createdAt: now.addingTimeInterval(-Double((fixtures.count - index) * 3_600))
            )
            context.insert(card)
            let state = card.learningState ?? CardLearningState(card: card)
            state.repeatCount = fixture.count
            state.lifecycle = fixture.lifecycle
            state.stepIndex = max(0, fixture.count - 1)
            state.nextDueAt = fixture.dueOffset.map { now.addingTimeInterval($0) }
            state.lastGradedAt = now.addingTimeInterval(-600)
            state.learnedAnchor = fixture.lifecycle == .learned ? now : nil
            state.totalGrades = fixture.grades.count
            state.rulesVersion = LearningRules.default.version
            state.card = card
            card.learningState = state
            let sessionID = UUID()
            for (gradeIndex, grade) in fixture.grades.enumerated() {
                let before = gradeIndex
                let after = grade == .good ? min(before + 1, 5) : 0
                let event = ReviewEvent(
                    presentationID: UUID(),
                    sessionID: sessionID,
                    cardID: card.id,
                    grade: grade,
                    timestamp: now.addingTimeInterval(-Double((fixture.grades.count - gradeIndex) * 120)),
                    beforeRepeatCount: before,
                    afterRepeatCount: after,
                    beforeLifecycle: before == 0 ? .new : .learning,
                    afterLifecycle: after >= 5 ? .learned : .learning,
                    rulesVersion: LearningRules.default.version,
                    card: card,
                    frontSeconds: 2 + Double(gradeIndex),
                    backSeconds: 3
                )
                context.insert(event)
            }
        }
    }
}
#endif
