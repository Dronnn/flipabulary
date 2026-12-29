import Foundation

/// What the learner asks an AI of their own for. The answer comes back as text or as a file.
struct OwnAIRequest: Codable, Equatable, Sendable {
    static let counts = [10, 20, 30, 50]

    var topic = ""
    var learned: TopicLanguage?
    var translation: TopicLanguage?
    var level = TopicSetLevel.easy
    var count = 30

    var trimmedTopic: String { topic.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Describes our format so that a model understands it. The header stays English in every language: the import knows it.
    var text: String {
        L10n.format(
            """
            Make %1$lld cards for learning a language.
            Topic: %2$@
            I learn: %3$@. Translation: %4$@. Level: %5$@.

            I need the answer as CSV for an import into an app:
            - the first line is exactly this header:
            Word,Translation,Example,Translated example,Phonetic,Part of speech
            - then one card in a line, always 6 values separated by commas
            - every value in straight double quotes; write quotes inside a text twice ("")
            - Word and Translation are never empty; for another missing value write empty quotes ""

            What the columns hold:
            1. Word - a word or phrase in the language I learn, in its dictionary form
            2. Translation - the most usual translation, one or two variants
            3. Example - a short sentence with this word, up to 10 words
            4. Translated example - the translation of this sentence
            5. Phonetic - IPA transcription without brackets; hiragana for Japanese, pinyin for Chinese
            6. Part of speech - one of: noun, verb, adjective, adverb, phrase, other

            A line as an example, for English with Spanish translations:
            "ladder","escalera","The ladder is too short.","La escalera es demasiado corta.","ˈlædər","noun"

            No repeats, no names. Give me a finished .csv file, or, if you cannot, one block of code without explanations.
            """,
            count, trimmedTopic.isEmpty ? L10n.text("[your topic]") : trimmedTopic,
            learned?.nameInLine() ?? L10n.text("[language]"), translation?.nameInLine() ?? L10n.text("[language]"), level.scale
        )
    }
}

extension TopicSetLevel {
    /// Every model knows these.
    var scale: String {
        switch self {
        case .easy: "A1-A2"
        case .middle: "B1-B2"
        case .hard: "C1-C2"
        }
    }
}
