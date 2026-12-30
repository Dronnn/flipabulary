import Foundation
import NaturalLanguage

/// What Practice needs to know about a word.
struct PracticeWord: Identifiable, Equatable, Sendable {
    let id: UUID
    let stackID: UUID
    let word: String
    let translation: String
    var sourceExample: String?
    var translatedExample: String?
    var partOfSpeech: String?
    var phonetic: String?
    var wordLanguage: String?
    var translationLanguage: String?
    /// A recording, or a system voice for the language of the word.
    var canBeHeard = false
    var canBeRecognised = false
}

/// The side of a word that is asked for.
enum PracticeSide: Sendable {
    case word
    case translation
}

/// The words of a practice together with the rest of their stacks, which lend wrong options.
struct PracticePool: Sendable {
    /// Forms two texts are compared in. Texts that share one of them mean the same.
    private struct Keys: Sendable {
        let word: Set<String>
        let translation: Set<String>

        init(_ word: PracticeWord) {
            self.word = Self.keys(of: word.word, language: word.wordLanguage)
            translation = Self.keys(of: word.translation, language: word.translationLanguage)
        }

        func of(_ side: PracticeSide) -> Set<String> { side == .word ? word : translation }

        private static func keys(of text: String, language: String?) -> Set<String> {
            // With their articles: "der See" and "die See" are two words. The whole text too: Typing takes it as well.
            Set((AnswerText.variants(of: text) + [text]).map { AnswerText.key($0, language: language) }).subtracting([""])
        }
    }

    /// Chosen by the learner, in their order.
    let words: [PracticeWord]
    private let byID: [UUID: PracticeWord]
    private let keys: [UUID: Keys]
    /// Words of the practice first, then the rest of the stack.
    private let stacks: [UUID: [PracticeWord]]
    /// The same words, texts with the fewest variants first: these leave the most room for other options.
    private let simplest: [Side: [PracticeWord]]
    private struct Side: Hashable {
        let stackID: UUID
        let side: PracticeSide
    }
    private let chosenIDs: Set<UUID>
    /// Words of a stack by their forms, so that words with the same meaning are found without comparing all of them.
    private struct Form: Hashable {
        let stackID: UUID
        let side: PracticeSide
        let key: String
    }
    private let index: [Form: [UUID]]
    /// Chosen words that share a text with another chosen word, in any stack.
    let twins: Set<UUID>

    /// - Parameter others: the remaining words of the same stacks. Words of other stacks are never used.
    init(words: [PracticeWord], others: [PracticeWord] = []) {
        self.words = words
        let chosen = Set(words.map(\.id))
        let all = words + others.filter { !chosen.contains($0.id) }
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let keys = Dictionary(all.map { ($0.id, Keys($0)) }, uniquingKeysWith: { first, _ in first })
        self.keys = keys
        let stacks = Dictionary(grouping: all, by: \.stackID)
        self.stacks = stacks
        var simplest: [Side: [PracticeWord]] = [:]
        for (stackID, words) in stacks {
            for side in [PracticeSide.word, .translation] {
                let bySize = Dictionary(grouping: words) { keys[$0.id]?.of(side).count ?? 0 }
                simplest[Side(stackID: stackID, side: side)] = bySize.keys.sorted().flatMap { bySize[$0] ?? [] }
            }
        }
        self.simplest = simplest
        chosenIDs = chosen
        var index: [Form: [UUID]] = [:]
        for word in all {
            for side in [PracticeSide.word, .translation] {
                for key in keys[word.id]?.of(side) ?? [] {
                    index[Form(stackID: word.stackID, side: side, key: key), default: []].append(word.id)
                }
            }
        }
        self.index = index
        twins = [PracticeSide.word, .translation].reduce(into: []) { twins, side in
            var owners: [String: UUID] = [:]
            for word in words {
                for key in keys[word.id]?.of(side) ?? [] {
                    if let owner = owners.updateValue(word.id, forKey: key), owner != word.id { twins.formUnion([owner, word.id]) }
                }
            }
        }
    }

    func word(_ id: UUID) -> PracticeWord? { byID[id] }

    // MARK: Which words fit a mode

    /// Words are taken as the learner wrote them: phrases, brackets, numbers, any length. A word is left out only
    /// where there is nothing to ask.
    func fits(_ word: PracticeWord, _ mode: PracticeMode) -> Bool {
        guard !word.word.isBlank, !word.translation.isBlank else { return false }
        switch mode {
        // Four options where the stack has them; two are enough to ask.
        case .quiz, .trueFalse: return hasWrongOption(for: word, side: .translation)
        case .reverseQuiz: return hasWrongOption(for: word, side: .word)
        case .pairs: return words.count > 1
        case .letters, .typing: return true
        case .missingLetters: return Self.letters(of: word).filter { !$0.isWhitespace }.count > 1
        case .mixedLetters:
            let letters = Self.letters(of: word).lazy.map { AnswerText.key(String($0), language: word.wordLanguage) }
            return letters.first.map { first in letters.contains { $0 != first } } ?? false
        case .gap: return Self.gap(in: word) != nil && hasWrongOption(for: word, side: .word)
        case .sentence: return Self.sentence(of: word) != nil
        case .listening: return word.canBeHeard && hasWrongOption(for: word, side: .translation)
        case .dictation: return word.canBeHeard
        case .pronunciation: return word.canBeRecognised
        }
    }

    /// Everything the learner wrote, spaces and signs included. Several spaces in a row are one.
    static func letters(of word: PracticeWord) -> [Character] {
        Array(word.word.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }

    /// Small letters by the rules of the language; without it, or when lowering adds characters, as saved.
    private static func tiles(of word: PracticeWord) -> [Character] {
        let letters = letters(of: word)
        guard let language = word.wordLanguage else { return letters }
        let lower = Array(String(letters).lowercased(with: Locale(identifier: language)))
        return lower.count == letters.count ? lower : letters
    }

    /// The word cut into letters, and the same letters shuffled together with a few of other words.
    func letterTiles(
        for word: PracticeWord,
        using generator: inout some RandomNumberGenerator
    ) -> PracticeLetters? {
        let answer = Self.tiles(of: word)
        guard !answer.isEmpty else { return nil }
        let scripts = Set(answer.filter(Self.isLetterOrNumber).map(Self.script))
        let foreign = (stacks[word.stackID] ?? []).shuffled(using: &generator).lazy
            .filter { $0.id != word.id }
            .prefix(20)
            .flatMap(Self.tiles)
            .filter { Self.isLetterOrNumber($0) && scripts.contains(Self.script($0)) }
        let extra = Array(foreign).shuffled(using: &generator).prefix(min(4, max(2, answer.count / 3)))
        return PracticeLetters(answer: answer, tiles: (answer + extra).shuffled(using: &generator))
    }

    /// The letters of the word in another order. Every tile has its place, there are no others.
    func mixedLetters(for word: PracticeWord, using generator: inout some RandomNumberGenerator) -> PracticeLetters? {
        let answer = Self.tiles(of: word)
        guard let tiles = Self.shuffled(answer, using: &generator) else { return nil }
        return PracticeLetters(answer: answer, tiles: tiles)
    }

    static func missingLetters(of word: PracticeWord, using generator: inout some RandomNumberGenerator) -> MissingLetters? {
        let letters = letters(of: word)
        // Signs are hidden only where there is nothing else.
        var places = letters.indices.filter { isLetterOrNumber(letters[$0]) }
        if places.count < 2 { places = letters.indices.filter { !letters[$0].isWhitespace } }
        guard places.count > 1 else { return nil }
        let hidden = places.dropFirst().shuffled(using: &generator).prefix(max(1, places.count / 3))
        return MissingLetters(letters: letters, hidden: hidden.sorted())
    }

    static func sentenceTiles(of word: PracticeWord, using generator: inout some RandomNumberGenerator) -> PracticeSentence? {
        guard let (words, translation) = sentence(of: word), let tiles = shuffled(words, using: &generator) else { return nil }
        return PracticeSentence(answer: words, tiles: tiles, translation: translation)
    }

    /// Never the order it came in. Nil when all elements are equal.
    private static func shuffled<T: Hashable>(_ items: [T], using generator: inout some RandomNumberGenerator) -> [T]? {
        guard Set(items).count > 1 else { return nil }
        var result = items
        while result == items { result.shuffle(using: &generator) }
        return result
    }

    private static func isLetterOrNumber(_ character: Character) -> Bool { character.isLetter || character.isNumber }

    /// A rough writing system: enough not to offer a Cyrillic letter for an English word.
    private static func script(_ character: Character) -> Int {
        if character.isNumber { return -1 }
        return switch character.unicodeScalars.first?.value ?? 0 {
        case ..<0x250, 0x1E00...0x1EFF: 0
        case 0x370...0x3FF, 0x1F00...0x1FFF: 1
        case 0x400...0x52F: 2
        case 0x3040...0x309F: 3
        case 0x30A0...0x30FF: 4
        case 0x3400...0x9FFF, 0x20000...0x3FFFF: 5
        case 0x1100...0x11FF, 0xAC00...0xD7AF: 6
        case let value: 100 + Int(value / 0x80)
        }
    }

    /// The first line of the example that contains the word exactly as saved, as a word of its own.
    /// All places are cut out: a second one would show the answer.
    static func gap(in word: PracticeWord) -> (line: String, ranges: [Range<String.Index>])? {
        let text = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        for line in (word.sourceExample ?? "").split(whereSeparator: \.isNewline).map(String.init) {
            guard !places(of: text, in: line, options: []).isEmpty else { continue }
            // "Cat after cat": the other one would show the answer.
            let ranges = places(of: text, in: line, options: .caseInsensitive)
            // An example that is only the word asks nothing.
            var rest = line
            for range in ranges.reversed() { rest.removeSubrange(range) }
            if rest.contains(where: \.isLetter) { return (line, ranges) }
        }
        return nil
    }

    private static func places(of text: String, in line: String, options: String.CompareOptions) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var start = line.startIndex
        while let range = line.range(of: text, options: options, range: start..<line.endIndex) {
            if isWord(range, in: line) {
                ranges.append(range)
                start = range.upperBound
            } else {
                start = line.index(after: range.lowerBound)
            }
        }
        return ranges
    }

    /// Whether the text stands there as a word of its own.
    private static func isWord(_ range: Range<String.Index>, in line: String) -> Bool {
        let before = range.lowerBound > line.startIndex ? line[line.index(before: range.lowerBound)] : " "
        let after = range.upperBound < line.endIndex ? line[range.upperBound] : " "
        guard isBoundary(before, line[range].first ?? " "), isBoundary(after, line[range].last ?? " ") else { return false }
        guard needsNoSpaces(before) || needsNoSpaces(after) else { return true }
        // Without spaces only a dictionary knows where words end: "人" is no word in "人民币".
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = line
        var starts: Set<String.Index> = [], ends: Set<String.Index> = []
        tokenizer.enumerateTokens(in: line.startIndex..<line.endIndex) { token, _ in
            starts.insert(token.lowerBound)
            ends.insert(token.upperBound)
            return true
        }
        return starts.contains(range.lowerBound) && ends.contains(range.upperBound)
    }

    /// The translation of that line, or all of them when the lines do not match.
    static func gapTranslation(of word: PracticeWord, line: String) -> String? {
        let source = lines(word.sourceExample)
        let translated = lines(word.translatedExample)
        if source.count == translated.count, let index = source.firstIndex(of: line.trimmingCharacters(in: .whitespaces)) {
            return translated[index]
        }
        return translated.isEmpty ? nil : translated.joined(separator: "\n")
    }

    private static func lines(_ text: String?) -> [String] {
        (text ?? "").split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The first line of the example that is made of several words.
    static func sentence(of word: PracticeWord) -> (tiles: [String], translation: String)? {
        let source = lines(word.sourceExample)
        let translated = lines(word.translatedExample)
        // Without a translation of its own the line is asked with that of the word.
        let translations = source.count == translated.count ? translated : source.map { _ in word.translation }
        for (line, translation) in zip(source, translations) where !isWrittenWithoutSpaces(line) {
            let tiles = line.split(whereSeparator: \.isWhitespace).map(String.init)
            // The same word everywhere has no order to find.
            if Set(tiles).count > 1 { return (tiles, translation) }
        }
        return nil
    }

    /// Chinese, Japanese, Thai, Lao, Khmer and Burmese are written without spaces between words.
    private static func isWrittenWithoutSpaces(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return letters.filter(needsNoSpaces).count * 2 > letters.count
    }

    /// Whether a word can end between these two characters.
    private static func isBoundary(_ outside: Character, _ inside: Character) -> Bool {
        !(outside.isLetter || outside.isNumber) || needsNoSpaces(outside) || needsNoSpaces(inside)
    }

    private static func needsNoSpaces(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
                 0x20000...0x3FFFF: true
            default: false
            }
        }
    }

    // MARK: Right and wrong options

    /// Texts of all words of the stack that are saved for the same question, the asked word first.
    func rightAnswers(for word: PracticeWord, side: PracticeSide) -> [String] {
        let same = sharing(side.other, with: word).subtracting([word.id])
        let others = same.isEmpty ? [] : (stacks[word.stackID] ?? []).filter { same.contains($0.id) }
        return ([word] + others).map { $0.text(side) }
    }

    /// Texts of the other words of the stack: one of them typed by mistake is no typo.
    func otherAnswers(than word: PracticeWord, side: PracticeSide) -> [String] {
        (stacks[word.stackID] ?? []).filter { $0.id != word.id }.map { $0.text(side) }
    }

    /// Words of the same stack with the same text on this side, the word itself included.
    private func sharing(_ side: PracticeSide, with word: PracticeWord) -> Set<UUID> {
        let qualifier = AnswerText.key(AnswerText.inBrackets(word.text(side)), language: nil)
        let same = keys(word, side).reduce(into: Set([word.id])) { result, key in
            result.formUnion(index[Form(stackID: word.stackID, side: side, key: key)] ?? [])
        }
        return same.filter { id in
            // "bank (river)" and "bank (money)" ask for different words, "bank" alone for both.
            guard !qualifier.isEmpty, id != word.id, let other = byID[id] else { return true }
            let its = AnswerText.key(AnswerText.inBrackets(other.text(side)), language: nil)
            return its.isEmpty || its == qualifier
        }
    }

    /// Wrong answers from the stack of the word, the most plausible first. Can be fewer than `count`.
    func wrongOptions(
        for word: PracticeWord,
        side: PracticeSide,
        count: Int,
        using generator: inout some RandomNumberGenerator
    ) -> [PracticeWord] {
        let answer = word.text(side)
        let firstLetter = answer.first.map { AnswerText.key(String($0), language: nil) }
        let partOfSpeech = word.partOfSpeech.map { AnswerText.key($0, language: nil) }
        func score(_ other: PracticeWord) -> Int {
            let text = other.text(side)
            var score = chosenIDs.contains(other.id) ? 8 : 0
            if let partOfSpeech, other.partOfSpeech.map({ AnswerText.key($0, language: nil) }) == partOfSpeech { score += 4 }
            if abs(text.count - answer.count) <= 2 { score += 2 }
            if let first = text.first, AnswerText.key(String(first), language: nil) == firstLetter { score += 1 }
            return score
        }
        // Shuffled first: equally good options change from time to time.
        var byScore = [[PracticeWord]](repeating: [], count: 16)
        for other in (stacks[word.stackID] ?? []).shuffled(using: &generator) { byScore[score(other)].append(other) }
        let best = distinctWrongOptions(for: word, side: side, from: byScore.reversed().flatMap(\.self), count: count)
        if best.count == count { return best }
        // "cat, cow" may have taken the place of both "cat" and "cow".
        let simple = distinctWrongOptions(for: word, side: side, from: simplest(word, side), count: count)
        return simple.count > best.count ? simple : best
    }

    private func simplest(_ word: PracticeWord, _ side: PracticeSide) -> [PracticeWord] {
        simplest[Side(stackID: word.stackID, side: side)] ?? []
    }

    private func hasWrongOption(for word: PracticeWord, side: PracticeSide) -> Bool {
        !distinctWrongOptions(for: word, side: side, from: simplest(word, side), count: 1).isEmpty
    }

    private func distinctWrongOptions(
        for word: PracticeWord,
        side: PracticeSide,
        from candidates: [PracticeWord],
        count: Int
    ) -> [PracticeWord] {
        let same = sharing(side.other, with: word)
        var taken = same.reduce(into: Set<String>()) { $0.formUnion(keys[$1]?.of(side) ?? []) }
        var result: [PracticeWord] = []
        for candidate in candidates {
            if result.count == count { break }
            let answer = keys(candidate, side)
            guard !same.contains(candidate.id), !answer.isEmpty, answer.isDisjoint(with: taken) else { continue }
            taken.formUnion(answer)
            result.append(candidate)
        }
        return result
    }

    /// Two words that are kept apart in Pairs where possible: one of them fits both places.
    /// Also when a third word says so: "dog" is saved with "собака" and, as another word, with "гончая".
    func collide(_ first: PracticeWord, _ second: PracticeWord) -> Bool {
        !keys(first, .word).isDisjoint(with: keys(second, .word))
            || !translations(of: first).isDisjoint(with: keys(second, .translation))
            || !translations(of: second).isDisjoint(with: keys(first, .translation))
    }

    /// The translation of `other` is right for `word` as well. Not always the other way round.
    func accepts(_ word: PracticeWord, translationOf other: PracticeWord) -> Bool {
        !translations(of: word).isDisjoint(with: keys(other, .translation))
    }

    private func translations(of word: PracticeWord) -> Set<String> {
        sharing(.word, with: word).reduce(into: Set<String>()) { $0.formUnion(keys[$1]?.translation ?? []) }
    }

    private func keys(_ word: PracticeWord, _ side: PracticeSide) -> Set<String> {
        keys[word.id]?.of(side) ?? []
    }
}

extension PracticeSide {
    var other: PracticeSide { self == .word ? .translation : .word }
}

extension PracticeWord {
    func text(_ side: PracticeSide) -> String { side == .word ? word : translation }
    func language(_ side: PracticeSide) -> String? { side == .word ? wordLanguage : translationLanguage }
}

private extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
