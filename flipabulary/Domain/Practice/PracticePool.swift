import Foundation

/// What Practice needs to know about a word.
struct PracticeWord: Identifiable, Equatable, Sendable {
    let id: UUID
    let stackID: UUID
    let word: String
    let translation: String
    var sourceExample: String?
    var translatedExample: String?
    var partOfSpeech: String?
    var lifecycle: CardLifecycle = .new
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
            let articles = AnswerText.articles(of: language)
            return Set(AnswerText.variants(of: text).map {
                AnswerText.splitArticle(AnswerText.key($0, language: language), articles: articles).rest
            })
        }
    }

    /// Chosen by the learner, in their order.
    let words: [PracticeWord]
    private let byID: [UUID: PracticeWord]
    private let keys: [UUID: Keys]
    /// Words of the practice first, then the rest of the stack.
    private let stacks: [UUID: [PracticeWord]]
    private let chosenIDs: Set<UUID>
    /// Words of a stack by their forms, so that words with the same meaning are found without comparing all of them.
    private struct Form: Hashable {
        let stackID: UUID
        let side: PracticeSide
        let key: String
    }
    private let index: [Form: [UUID]]
    /// Chosen words that share a text with another chosen word, in any stack.
    private let twins: Set<UUID>

    /// - Parameter others: the remaining words of the same stacks. Words of other stacks are never used.
    init(words: [PracticeWord], others: [PracticeWord] = []) {
        self.words = words
        let chosen = Set(words.map(\.id))
        let all = words + others.filter { !chosen.contains($0.id) }
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let keys = Dictionary(all.map { ($0.id, Keys($0)) }, uniquingKeysWith: { first, _ in first })
        self.keys = keys
        stacks = Dictionary(grouping: all, by: \.stackID)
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

    func hasTwin(_ word: PracticeWord) -> Bool { twins.contains(word.id) }

    func word(_ id: UUID) -> PracticeWord? { byID[id] }

    // MARK: Which words fit a mode

    /// Pairs need a set of words and are checked by `PracticePlan`; here only that the word has two sides.
    func fits(_ word: PracticeWord, _ mode: PracticeMode) -> Bool {
        guard !word.word.isBlank, !word.translation.isBlank else { return false }
        switch mode {
        case .quiz: return hasWrongOptions(for: word, side: .translation, count: 3)
        case .reverseQuiz: return hasWrongOptions(for: word, side: .word, count: 3)
        case .pairs: return true
        case .trueFalse: return hasWrongOptions(for: word, side: .translation, count: 1)
        case .letters: return (3...12).contains(Self.letters(of: word)?.count ?? 0)
        case .typing: return word.word.count <= 60 && word.translation.count <= 60
        case .missingLetters: return (Self.letters(of: word)?.count ?? 0) >= 4
        case .mixedLetters:
            guard let letters = Self.letters(of: word) else { return false }
            return (4...10).contains(letters.count) && Set(letters.map { AnswerText.key(String($0), language: nil) }).count > 1
        case .gap: return Self.gap(in: word) != nil && hasWrongOptions(for: word, side: .word, count: 3)
        case .sentence: return Self.sentence(of: word) != nil
        case .listening: return word.canBeHeard && hasWrongOptions(for: word, side: .translation, count: 3)
        case .dictation: return word.canBeHeard && word.word.count <= 60
        case .pronunciation: return word.canBeRecognised
        }
    }

    /// The letters of a single word. Nil for phrases, lists of variants and text in brackets.
    static func letters(of word: PracticeWord) -> [Character]? {
        let text = Array(word.word.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping)
        guard text.contains(where: \.isLetter), text.allSatisfy({ $0.isLetter || "'’-".contains($0) }) else { return nil }
        return text
    }

    /// The first line of the example that contains the word exactly as saved, as a word of its own.
    /// All places are cut out: a second one would show the answer.
    static func gap(in word: PracticeWord) -> (line: String, ranges: [Range<String.Index>])? {
        let text = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        for line in (word.sourceExample ?? "").split(whereSeparator: \.isNewline).map(String.init) {
            var ranges: [Range<String.Index>] = []
            var start = line.startIndex
            while let range = line.range(of: text, range: start..<line.endIndex) {
                let before = range.lowerBound > line.startIndex ? line[line.index(before: range.lowerBound)] : " "
                let after = range.upperBound < line.endIndex ? line[range.upperBound] : " "
                if hasNoSpaces(line) || !(before.isLetter || before.isNumber || after.isLetter || after.isNumber) {
                    ranges.append(range)
                    start = range.upperBound
                } else {
                    start = line.index(after: range.lowerBound)
                }
            }
            // An example that is only the word asks nothing.
            var rest = line
            for range in ranges.reversed() { rest.removeSubrange(range) }
            if !ranges.isEmpty, rest.contains(where: \.isLetter) { return (line, ranges) }
        }
        return nil
    }

    /// The first pair of example lines that can be put together from 3-12 words.
    static func sentence(of word: PracticeWord) -> (tiles: [String], translation: String)? {
        func lines(_ text: String?) -> [String] {
            (text ?? "").split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        let source = lines(word.sourceExample)
        let translated = lines(word.translatedExample)
        guard source.count == translated.count else { return nil }
        for (line, translation) in zip(source, translated) where !hasNoSpaces(line) {
            let tiles = line.split(whereSeparator: \.isWhitespace).map(String.init)
            // The same word everywhere has no order to find.
            if (3...12).contains(tiles.count), Set(tiles).count > 1 { return (tiles, translation) }
        }
        return nil
    }

    /// Chinese, Japanese, Thai, Lao, Khmer and Burmese are written without spaces between words.
    private static func hasNoSpaces(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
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

    /// Words of the same stack with the same text on this side, the word itself included.
    private func sharing(_ side: PracticeSide, with word: PracticeWord) -> Set<UUID> {
        keys(word, side).reduce(into: [word.id]) { result, key in
            result.formUnion(index[Form(stackID: word.stackID, side: side, key: key)] ?? [])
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
        let ranked = (stacks[word.stackID] ?? []).shuffled(using: &generator)
            .map { (word: $0, score: score($0)) }
            .enumerated()
            .sorted { ($0.element.score, $1.offset) > ($1.element.score, $0.offset) }
            .map(\.element.word)
        return distinctWrongOptions(for: word, side: side, from: ranked, count: count)
    }

    private func hasWrongOptions(for word: PracticeWord, side: PracticeSide, count: Int) -> Bool {
        distinctWrongOptions(for: word, side: side, from: stacks[word.stackID] ?? [], count: count).count == count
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
        for candidate in candidates where result.count < count {
            let answer = keys(candidate, side)
            guard !same.contains(candidate.id), !answer.isEmpty, answer.isDisjoint(with: taken) else { continue }
            taken.formUnion(answer)
            result.append(candidate)
        }
        return result
    }

    /// Two words that must not meet in one round of Pairs: one of them would fit both places.
    func collide(_ first: PracticeWord, _ second: PracticeWord) -> Bool {
        !keys(first, .word).isDisjoint(with: keys(second, .word))
            || !keys(first, .translation).isDisjoint(with: keys(second, .translation))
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
}

private extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}
