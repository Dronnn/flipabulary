#if DEBUG
import Foundation
import SwiftData

/// Fills an empty in-memory library for App Store screenshots: `-StoreDemo <file.json>` together with
/// `-UITestInMemory`. The texts come from the file, so each store page shows its own language.
@MainActor
enum StoreDemo {
    private struct Content: Decodable {
        let stacks: [String: String]
        /// English word: translation and translated example.
        let words: [String: [String]]
        /// Of the translations.
        var language: String?
        /// Short words for the games: word and translation.
        var game: [[String]]?
        var topic: Topic?
    }

    private struct Topic: Decodable {
        let title: String
        let request: String
        /// Word, translation, example, translated example, transcription, part of speech.
        let lines: [[String]]
    }

    private struct Word {
        let word: String
        let example: String
        let phonetic: String
        let partOfSpeech: String
        let repeats: Int
        let isDue: Bool
    }

    private static let main = [
        Word(word: "ephemeral", example: "Fame can be ephemeral.", phonetic: "ɪˈfem(ə)rəl", partOfSpeech: "adj", repeats: 3, isDue: true),
        Word(word: "resilient", example: "Children are wonderfully resilient.", phonetic: "rɪˈzɪliənt", partOfSpeech: "adj", repeats: 6, isDue: true),
        Word(word: "serendipity", example: "We met by pure serendipity.", phonetic: "ˌserənˈdɪpəti", partOfSpeech: "n", repeats: 1, isDue: true),
        Word(word: "ubiquitous", example: "Phones are ubiquitous now.", phonetic: "juːˈbɪkwɪtəs", partOfSpeech: "adj", repeats: 9, isDue: false),
        Word(word: "ambiguous", example: "The answer was ambiguous.", phonetic: "amˈbɪɡjuəs", partOfSpeech: "adj", repeats: 4, isDue: true),
        Word(word: "reluctant", example: "He was reluctant to leave.", phonetic: "rɪˈlʌktənt", partOfSpeech: "adj", repeats: 9, isDue: false),
        Word(word: "mitigate", example: "We can mitigate the risk.", phonetic: "ˈmɪtɪɡeɪt", partOfSpeech: "v", repeats: 2, isDue: true),
        Word(word: "thorough", example: "She did a thorough check.", phonetic: "ˈθʌrə", partOfSpeech: "adj", repeats: 0, isDue: false)
    ]
    private static let travel = [
        Word(word: "boarding pass", example: "Please show your boarding pass.", phonetic: "", partOfSpeech: "n", repeats: 5, isDue: true),
        Word(word: "itinerary", example: "Our itinerary is full.", phonetic: "", partOfSpeech: "n", repeats: 2, isDue: true),
        Word(word: "luggage", example: "My luggage is missing.", phonetic: "", partOfSpeech: "n", repeats: 9, isDue: false)
    ]
    private static let work = [
        Word(word: "deadline", example: "The deadline is on Friday.", phonetic: "", partOfSpeech: "n", repeats: 9, isDue: false),
        Word(word: "negotiate", example: "They agreed to negotiate.", phonetic: "", partOfSpeech: "v", repeats: 3, isDue: true),
        Word(word: "feedback", example: "Thanks for your feedback.", phonetic: "", partOfSpeech: "n", repeats: 0, isDue: false)
    ]

    static var file: String? { DebugLaunch.value(of: "-StoreDemo") }

    private static func content(of path: String) throws -> Content {
        try JSONDecoder().decode(Content.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    }

    /// Words of the games and the language of their translations.
    static var game: (stack: String, words: [[String]], language: String)? {
        guard let content = file.flatMap({ try? content(of: $0) }), let words = content.game, let language = content.language else { return nil }
        let name = (content.stacks["english"] ?? "English").replacingOccurrences(of: "B[12]", with: "A2", options: .regularExpression)
        return (name, words, language)
    }

    /// Words by topic as they come from the AI.
    static var topicSet: TopicSet? {
        guard let content = file.flatMap({ try? content(of: $0) }), let topic = content.topic else { return nil }
        var request = TopicSetRequest()
        request.topic = topic.request
        request.learned = TopicLanguage(code: "en")
        request.translation = content.language.map(TopicLanguage.init(code:))
        return TopicSet(request: request, title: topic.title, lines: topic.lines.map {
            TopicSetLine(word: $0[0], translation: $0[1], example: $0[2], exampleTranslation: $0[3], phonetic: $0[4], partOfSpeech: $0[5])
        })
    }

    static func seed(from path: String, context: ModelContext, stack: VocabularyStack, now: Date, calendar: Calendar) throws {
        let content = try content(of: path)
        let tag = VocabularyTag(name: "B2", createdAt: now)
        context.insert(tag)
        stack.name = content.stacks["english"] ?? stack.name
        stack.shuffleOrder = false
        // The words are English, the translations have the language of the page: the speaker asks nothing.
        stack.wordLanguageCode = "en"
        stack.translationLanguageCode = content.language
        var cards: [VocabularyCard] = []
        for (offset, part) in [(0, main), (1, travel), (2, work)] {
            var target = stack
            if offset > 0 {
                target = VocabularyStack(name: content.stacks[offset == 1 ? "travel" : "work"] ?? "", createdAt: now.addingTimeInterval(Double(offset)))
                context.insert(target)
                target.wordLanguageCode = "en"
                target.translationLanguageCode = content.language
            }
            for (index, item) in part.enumerated() {
                let texts = content.words[item.word] ?? []
                let card = VocabularyCard(
                    word: item.word,
                    translation: texts.first ?? "",
                    sourceExample: item.example,
                    translatedExample: texts.last,
                    phonetic: item.phonetic.isEmpty ? nil : item.phonetic,
                    partOfSpeech: item.partOfSpeech,
                    stack: target,
                    tags: [tag],
                    createdAt: now.addingTimeInterval(-Double(1_300 - offset * 100 - index) * 3_600)
                )
                if item.word == "ephemeral" { card.recording = Data("voice".utf8) }
                context.insert(card)
                let state = CardLearningState(card: card)
                context.insert(state)
                card.learningState = state
                state.lifecycle = item.repeats == 0 ? .new : item.repeats > 8 ? .learned : .learning
                state.repeatCount = item.repeats
                state.stepIndex = max(0, item.repeats - 1)
                state.totalGrades = item.repeats
                if item.repeats > 0 { state.nextDueAt = now.addingTimeInterval(item.isDue ? -Double(20 - index) * 60 : 86_400) }
                cards.append(card)
            }
        }
        seedHistory(context: context, cards: cards.filter { $0.learningState?.lifecycle != .new }, now: now, calendar: calendar)
    }

    /// A month of short daily reviews.
    private static func seedHistory(context: ModelContext, cards: [VocabularyCard], now: Date, calendar: Calendar) {
        var random = SeededGenerator(seed: 16)
        // The learned words were learned one after the other, so the chart climbs.
        let learned = cards.filter { $0.learningState?.lifecycle == .learned }
        func lifecycle(_ card: VocabularyCard, _ day: Int) -> CardLifecycle {
            learned.firstIndex { $0.id == card.id }.map { day <= 25 - $0 * 7 } == true ? .learned : .learning
        }
        for day in 0..<30 where day % 9 != 4 {
            guard let date = calendar.date(byAdding: .day, value: -day, to: now) else { continue }
            let answers = Int.random(in: 14...34, using: &random)
            let sessionID = UUID()
            for index in 0..<answers {
                let card = cards[(day + index) % cards.count]
                context.insert(ReviewEvent(
                    presentationID: UUID(),
                    sessionID: sessionID,
                    cardID: card.id,
                    grade: card.id != cards[0].id && Int.random(in: 0..<100, using: &random) < 12 ? .again : .good,
                    // Before the words became due.
                    timestamp: date.addingTimeInterval(-3_600 - Double(index) * 12),
                    beforeRepeatCount: 1,
                    afterRepeatCount: 2,
                    beforeLifecycle: lifecycle(card, day),
                    afterLifecycle: lifecycle(card, day),
                    rulesVersion: LearningRules.default.version,
                    card: card,
                    frontSeconds: Double.random(in: 4...9, using: &random),
                    backSeconds: Double.random(in: 3...8, using: &random)
                ))
            }
            let seconds = Double(answers) * 14 + Double.random(in: 60...240, using: &random)
            context.insert(AppUsageRecord(dayKey: CalendarTools.dayKey(for: date, calendar: calendar), seconds: seconds))
        }
    }
}

/// Allows everything and sends nothing.
@MainActor
final class StoreNotificationCenter: NotificationCenterAdapter {
    func requestAuthorization() async -> Bool { true }
    func authorizationState() async -> ReminderAuthorization { .authorized }
    func add(_ request: ReminderRequest) async throws {}
    func pendingFeatureRequests() async -> [String] { [] }
    func deliveredFeatureRequests() async -> [String] { [] }
    func removePending(identifiers: [String]) async {}
    func removeDelivered(identifiers: [String]) async {}
}
#endif
