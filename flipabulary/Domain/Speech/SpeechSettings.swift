import Foundation

/// Who reads a word that has no recording. Others can follow.
enum SpeechEngine: String, Codable, CaseIterable, Sendable {
    case apple, off
}

enum SpeechPace: String, Codable, CaseIterable, Sendable {
    case slow, normal, fast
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
}

/// What is said, and how.
struct Speech: Equatable, Sendable {
    var text: String
    var languageCode: String
    var voiceID: String?
    var pace = SpeechPace.normal

    /// The word alone: what stands in brackets is a note, and a stroke is no word.
    static func text(of word: String) -> String? {
        var depth = 0
        let open = word.filter { letter in
            if "([{（".contains(letter) { depth += 1 }
            defer { if ")]}）".contains(letter) { depth = max(0, depth - 1) } }
            return depth == 0
        }
        let text = (open.contains(where: \.isLetter) ? open : word)
            .replacingOccurrences(of: "/", with: ", ").replacingOccurrences(of: "|", with: ", ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.contains { $0.isLetter || $0.isNumber } ? text : nil
    }
}

/// A voice that is on this phone.
struct SpeechVoice: Equatable, Identifiable, Sendable {
    enum Quality: Int, Comparable, Sendable {
        case plain, enhanced, premium
        static func < (one: Quality, other: Quality) -> Bool { one.rawValue < other.rawValue }
    }

    let id: String
    let name: String
    /// "en-GB"
    let languageCode: String
    var quality = Quality.plain

    var region: String? { Locale(identifier: languageCode).region?.identifier }

    /// "pt-BR" speaks Portuguese; Chinese keeps its two scripts apart, and Cantonese is another language.
    func speaks(_ code: String) -> Bool {
        func parts(_ code: String) -> (String, String?) {
            let language = Locale.Language(identifier: Locale.Language(identifier: code).maximalIdentifier)
            let base = language.languageCode?.identifier ?? code
            switch base {
            case "nb", "nn", "no": return ("no", nil)
            case "fil", "tl": return ("fil", nil)
            case "zh": return language.region?.identifier == "HK" && code != "zh-Hant" ? ("yue", nil) : ("zh", language.script?.identifier)
            default: return (base, nil)
            }
        }
        return parts(languageCode) == parts(code)
    }

    /// The best of a language: how well it speaks, then where the learner lives, then the main country of the language.
    static func best(of voices: [SpeechVoice], for code: String, regions: [String]) -> SpeechVoice? {
        let main = Locale.Language(identifier: Locale.Language(identifier: code).maximalIdentifier).region?.identifier
        func rank(_ voice: SpeechVoice) -> (Int, Int) {
            (voice.quality.rawValue, voice.region.map { regions.contains($0) ? 2 : $0 == main ? 1 : 0 } ?? 0)
        }
        return voices.filter { $0.speaks(code) }.sorted { rank($0) == rank($1) ? $0.name < $1.name : rank($0) > rank($1) }.first
    }
}
