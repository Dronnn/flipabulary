import SwiftUI

/// Words that are heard: recordings and the voice of the system.
extension AppEnvironment {
    /// What the learner's stacks teach, the largest first.
    var learnedLanguages: [TopicLanguage] {
        var counts: [TopicLanguage: Int] = [:]
        for stack in library.stacks() {
            if let code = stack.wordLanguageCode { counts[TopicLanguage(code: code), default: 0] += stack.cards.count }
        }
        return counts.keys.sorted { (one: TopicLanguage, other: TopicLanguage) -> Bool in
            let first = counts[one] ?? 0, second = counts[other] ?? 0
            return first == second ? one.name() < other.name() : first > second
        }
    }

    func heard(_ card: VocabularyCard) -> HeardWord {
        HeardWord(
            id: card.id, word: card.word, stackID: card.stack?.id, languageCode: card.stack?.wordLanguageCode, recording: card.recording,
            choice: preferences.preferences.speech.words[card.id]
        )
    }

    /// A tap on the speaker. What stands in the way is asked where the speaker is.
    func toggleVoice(_ word: HeardWord, slowly: Bool = false, problem: Binding<SpeechProblem?>) {
        Task { problem.wrappedValue = await voice.toggle(word, slowly: slowly) ?? problem.wrappedValue }
    }

    func toggleSound(_ recording: Data, owner: UUID) {
        guard !sound.isPlaying(owner) else { return sound.stop() }
        Task {
            if await !sound.play(recording, owner: owner) { router.showToast("The recording can't be played.") }
        }
    }
}
