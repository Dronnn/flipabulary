import Foundation

/// Who reads a word that has no recording. Others can follow.
enum SpeechEngine: String, Codable, CaseIterable, Sendable {
    case apple, off
}

/// What is heard for one word. Without a choice: the recording, otherwise the engine of the settings.
enum WordVoiceChoice: String, Codable, Sendable {
    case recording, apple, silent
}

struct SpeechSettings: Codable, Equatable, Sendable {
    var engine = SpeechEngine.apple
    var pace = SpeechPace.normal
    /// The voice for a language, by its code. Kept when the voice is gone: it can come back.
    var voices: [String: String] = [:]
    /// The voice speaks by itself, as recordings do.
    var playsUnasked = false
    /// Only the words that differ from the settings.
    var words: [UUID: WordVoiceChoice] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        saved.read(.engine, into: &engine)
        saved.read(.pace, into: &pace)
        saved.read(.voices, into: &voices)
        saved.read(.playsUnasked, into: &playsUnasked)
        // A choice this version does not know leaves the others alone.
        var texts: [UUID: String] = [:]
        saved.read(.words, into: &texts)
        words = texts.compactMapValues(WordVoiceChoice.init)
    }

    /// What is heard for the first word is heard for the second as well.
    mutating func copyVoice(from old: UUID, to new: UUID) {
        guard let choice = words[old], words[new] == nil else { return }
        words[new] = choice
    }
}
