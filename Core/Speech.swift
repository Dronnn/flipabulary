import AVFoundation

enum SpeechPace: String, Codable, CaseIterable, Sendable {
    case slow, normal, fast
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

extension SpeechVoice {
    /// Takes a moment: not on the main thread.
    static func onThisDevice() -> [SpeechVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter {
            // Bells and robots, and the old machine voices.
            !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.identifier.contains("eloquence") && !$0.identifier.contains("speech.synthesis.voice")
        }.map {
            SpeechVoice(
                id: $0.identifier, name: $0.name, languageCode: $0.language,
                quality: $0.quality == .premium ? .premium : $0.quality == .enhanced ? .enhanced : .plain
            )
        }
    }
}

extension AVSpeechUtterance {
    /// With the voice that was chosen, or the one the system has for the language. Nil without any.
    static func of(_ speech: Speech) -> AVSpeechUtterance? {
        guard let voice = speech.voiceID.flatMap(AVSpeechSynthesisVoice.init(identifier:)) ?? AVSpeechSynthesisVoice(language: speech.languageCode) else { return nil }
        let utterance = AVSpeechUtterance(string: speech.text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (speech.pace == .slow ? 0.65 : speech.pace == .fast ? 1.06 : 0.88)
        return utterance
    }
}
