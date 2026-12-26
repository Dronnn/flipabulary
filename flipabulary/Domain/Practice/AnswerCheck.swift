import Foundation

/// Compares a typed answer with the saved text. Knows nothing about cards or screens.
struct AnswerCheck: Equatable {
    enum Verdict: Equatable {
        case right
        /// A typo or a missing accent. Counts as right, the difference is shown.
        case almost
        case wrong
    }

    let verdict: Verdict
    /// The saved text the answer was closest to, as the learner wrote it, for example "der Hund" for a typed "Hund".
    let match: String

    /// - Parameters:
    ///   - accepted: the saved text of the asked word first, then the texts of other words with the same question.
    ///   - otherAnswers: texts of the library that mean something else. One of them is never a typo.
    ///   - language: the language of the answer, if the learner has set it. Articles are only known with it.
    init(typed: String, accepted: [String], otherAnswers: [String] = [], language: String? = nil) {
        let articles = AnswerText.articles(of: language)
        let key = AnswerText.key(typed, language: language)
        let parts = AnswerText.variants(of: typed).map { AnswerText.key($0, language: language) }
        let first = accepted.first ?? ""
        guard !key.isEmpty else {
            self.init(verdict: .wrong, match: first)
            return
        }

        struct Candidate {
            let text: String
            /// The full form, then the form without its article.
            let keys: [String]
        }
        let candidates = accepted.map { text in
            (text: text, variants: AnswerText.variants(of: text).map {
                Candidate(text: $0, keys: AnswerText.keys(ofVariant: $0, articles: articles, language: language))
            })
        }

        for (text, variants) in candidates {
            if AnswerText.key(text, language: language) == key {
                self.init(verdict: .right, match: text)
                return
            }
            if let variant = variants.first(where: { $0.keys.contains(key) }) {
                self.init(verdict: .right, match: variant.text)
                return
            }
        }
        // Several meanings typed at once, in any order, also those of another word with the same question.
        if parts.count > 1, parts.allSatisfy({ part in
            candidates.contains { $0.variants.contains { $0.keys.contains(part) } }
        }) {
            self.init(verdict: .right, match: first)
            return
        }

        let typedArticle = AnswerText.splitArticle(key, articles: articles).article
        let close = candidates.lazy.flatMap(\.variants).first { variant in
            let article = AnswerText.splitArticle(variant.keys[0], articles: articles).article
            // The article is part of what is learned: a wrong one is no typo.
            if let typedArticle, let article, typedArticle != article { return false }
            return variant.keys.contains { AnswerText.isAlmost(key, $0) }
        }
        if let close, !otherAnswers.contains(where: { other in
            AnswerText.variants(of: other).contains {
                AnswerText.keys(ofVariant: $0, articles: articles, language: language).contains(key)
            }
        }) {
            self.init(verdict: .almost, match: close.text)
        } else {
            self.init(verdict: .wrong, match: first)
        }
    }

    private init(verdict: Verdict, match: String) {
        self.verdict = verdict
        self.match = match
    }

    /// Positions of the characters that differ: in the typed text and in the saved one.
    static func differences(typed: String, saved: String, language: String? = nil) -> (typed: Set<Int>, saved: Set<Int>) {
        let from = typed.map { AnswerText.key(String($0), language: language) }
        let to = saved.map { AnswerText.key(String($0), language: language) }
        var result = (typed: Set<Int>(), saved: Set<Int>())
        for change in to.difference(from: from) {
            switch change {
            case let .remove(offset, _, _): result.typed.insert(offset)
            case let .insert(offset, _, _): result.saved.insert(offset)
            }
        }
        return result
    }
}

/// Text rules shared by typed answers and wrong options.
enum AnswerText {
    /// The form two texts are compared in. Accents stay: "schon" is not "schön".
    static func key(_ text: String, language: String?) -> String {
        var result = ""
        for character in text.precomposedStringWithCanonicalMapping {
            switch character {
            case "’", "‘", "ʼ", "`", "´", "＇": result.append("'")
            case "‐", "‑", "‒", "–", "—", "−", "－": result.append("-")
            // Armenian question, exclamation and stress marks stand inside the word.
            case "՞", "՜", "՛": break
            // Without this both become "ss", and "Maße" is not "Masse".
            case "ß", "ẞ": result.append(sharpS)
            default: result.append(character.isWhitespace ? " " : withoutStress(character))
            }
        }
        result = result
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: language.map(Locale.init(identifier:)))
            .precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: sharpS, with: "ß")
            .split(separator: " ")
            .joined(separator: " ")
        let edges = CharacterSet(charactersIn: ".!?…。｡¡¿:;,؟؛،۔։।、 ")
        let trimmed = result.trimmingCharacters(in: edges)
        // "?" or "..." saved as a word stays what it is.
        return trimmed.isEmpty ? result.trimmingCharacters(in: .whitespaces) : trimmed
    }

    /// Stands for "ß" while the case is folded.
    private static let sharpS = "\u{E0DF}"

    /// The full form, then the form without its article.
    static func keys(ofVariant variant: String, articles: [String], language: String?) -> [String] {
        let full = key(variant, language: language)
        let bare = splitArticle(full, articles: articles).rest
        return bare == full ? [full] : [full, bare]
    }

    /// "та́к" is "так": a stress mark is a reading aid. Marks that make a letter ("й", "ї", "ќ") are part of the
    /// composed character and stay.
    private static func withoutStress(_ character: Character) -> Character {
        let scalars = character.unicodeScalars
        guard scalars.count > 1, let base = scalars.first, (0x400..<0x530).contains(base.value) else { return character }
        var result = String.UnicodeScalarView()
        result.append(contentsOf: scalars.filter { $0.value != 0x301 && $0.value != 0x300 })
        return String(result).first ?? character
    }

    /// "wrist (doll), joint" is "wrist", "wrist doll" and "joint". Separators inside brackets do not split.
    static func variants(of text: String) -> [String] {
        var parts = [""]
        var depth = 0
        for character in text {
            if "(（[".contains(character) { depth += 1 }
            if ")）]".contains(character) { depth = max(0, depth - 1) }
            if depth == 0, ",;/，；／、،؛".contains(character) || character.isNewline {
                parts.append("")
            } else {
                parts[parts.count - 1].append(character)
            }
        }
        var result: [String] = []
        for part in parts {
            for form in [withoutBrackets(part), part.filter { !"()（）[]".contains($0) }] {
                let words = form.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if !words.isEmpty, !result.contains(words) { result.append(words) }
            }
        }
        return result
    }

    static func inBrackets(_ text: String) -> String {
        var result = ""
        var depth = 0
        for character in text {
            if ")）]".contains(character) { depth = max(0, depth - 1) }
            if depth > 0 { result.append(character) }
            if "(（[".contains(character) { depth += 1 }
        }
        return result
    }

    private static func withoutBrackets(_ text: String) -> String {
        var result = ""
        var depth = 0
        for character in text {
            if "(（[".contains(character) {
                depth += 1
            } else if ")）]".contains(character) {
                depth = max(0, depth - 1)
            } else if depth == 0 {
                result.append(character)
            }
        }
        return result
    }

    static func articles(of language: String?) -> [String] {
        switch language.map({ Locale(identifier: $0).language.languageCode?.identifier ?? $0 }) {
        case "en": ["the", "a", "an"]
        case "de": ["der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "eines"]
        case "fr": ["le", "la", "les", "l'", "un", "une", "des"]
        case "es": ["el", "la", "los", "las", "un", "una", "unos", "unas"]
        case "it": ["il", "lo", "la", "i", "gli", "le", "l'", "un", "uno", "una", "un'"]
        case "pt": ["o", "a", "os", "as", "um", "uma", "uns", "umas"]
        case "nl": ["de", "het", "een", "'t"]
        default: []
        }
    }

    static func splitArticle(_ key: String, articles: [String]) -> (article: String?, rest: String) {
        for article in articles {
            let start = article.hasSuffix("'") ? article : article + " "
            if key.hasPrefix(start), key.count > start.count {
                return (article, String(key.dropFirst(start.count)))
            }
        }
        return (nil, key)
    }

    /// Only accents differ, or there is one typo in a word of 5 letters or more.
    static func isAlmost(_ typed: String, _ saved: String) -> Bool {
        func loose(_ text: String) -> String { withoutAccents(text).replacingOccurrences(of: "ß", with: "ss") }
        if loose(typed) == loose(saved) { return true }
        let typedWords = typed.split(separator: " ")
        let savedWords = saved.split(separator: " ")
        guard typedWords.count == savedWords.count else { return false }
        let different = zip(typedWords, savedWords).filter { $0 != $1 }
        guard different.count == 1, let (typedWord, savedWord) = different.first else { return false }
        // Another digit is another number, and a formula has no typos.
        return savedWord.count >= 5 && savedWord.contains(where: \.isLetter)
            && typedWord.filter(\.isNumber) == savedWord.filter(\.isNumber)
            && isOneTypo(Array(typedWord), Array(savedWord))
    }

    /// Latin and Greek accents only. In other scripts such marks make another letter: "и" and "й", "か" and "が".
    static func withoutAccents(_ text: String) -> String {
        String(text.map { character in
            let base = String(character).folding(options: .diacriticInsensitive, locale: nil)
            guard let scalar = base.unicodeScalars.first?.value, scalar < 0x250 || (0x370..<0x400).contains(scalar),
                  let first = base.first else { return character }
            return first
        })
    }

    /// One letter missing, extra or wrong, or two neighbours swapped.
    private static func isOneTypo(_ typed: [Character], _ saved: [Character]) -> Bool {
        let start = zip(typed, saved).prefix { $0 == $1 }.count
        let typedRest = typed[start...]
        let savedRest = saved[start...]
        switch typed.count - saved.count {
        case 1: return typedRest.dropFirst().elementsEqual(savedRest)
        case -1: return typedRest.elementsEqual(savedRest.dropFirst())
        case 0:
            if typedRest.dropFirst().elementsEqual(savedRest.dropFirst()) { return true }
            return typedRest.count >= 2
                && typedRest.prefix(2).elementsEqual(savedRest.prefix(2).reversed())
                && typedRest.dropFirst(2).elementsEqual(savedRest.dropFirst(2))
        default: return false
        }
    }
}
