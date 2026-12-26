import Foundation

/// A word with a third of its letters hidden, never the first one.
struct MissingLetters: Equatable {
    let letters: [Character]
    /// Hidden places in the order of the word.
    let hidden: [Int]

    /// The places are filled one after another by what is typed.
    func letter(at place: Int, typed: String) -> Character? {
        guard let order = hidden.firstIndex(of: place) else { return letters[place] }
        let entered = Self.entered(typed)
        // The whole word was typed, with or without its spaces.
        if entered.count == Self.entered(String(letters)).count { return entered[letters[..<place].filter { !$0.isWhitespace }.count] }
        return entered.dropFirst(order).first
    }

    /// The whole word may be typed as well.
    func canBeChecked(_ typed: String) -> Bool { Self.entered(typed).count >= hidden.count }

    func text(typed: String) -> String {
        let entered = Self.entered(typed)
        guard entered.count == hidden.count else { return typed }
        var result = letters
        for (place, letter) in zip(hidden, entered) { result[place] = letter }
        return String(result)
    }

    /// There are too few letters to forgive a typo; only accents are, as in Typing.
    /// - Parameter others: other words of the stack. One of them is another word, not a missing accent.
    func verdict(typed: String, language: String?, others: [String] = []) -> AnswerCheck.Verdict {
        // The spaces are shown and need not be typed.
        let answer = AnswerText.key(String(Self.entered(String(letters))), language: language)
        let given = AnswerText.key(String(Self.entered(text(typed: typed))), language: language)
        if given == answer { return .right }
        guard AnswerText.withoutAccents(given) == AnswerText.withoutAccents(answer) else { return .wrong }
        return others.contains { AnswerText.key(String(Self.entered($0)), language: language) == given } ? .wrong : .almost
    }

    func isRight(at place: Int, typed: String, language: String?) -> Bool {
        letter(at: place, typed: typed).map {
            AnswerText.key(String($0), language: language) == AnswerText.key(String(letters[place]), language: language)
        } ?? false
    }

    /// Keeps the right beginning and adds one letter.
    func hint(typed: String, language: String?) -> String {
        let right = hidden.prefix { isRight(at: $0, typed: typed, language: language) }.count
        return String(hidden.prefix(right + 1).map { letters[$0] })
    }

    private static func entered(_ typed: String) -> [Character] { typed.filter { !$0.isWhitespace } }
}
