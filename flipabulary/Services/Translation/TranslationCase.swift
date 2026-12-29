import UIKit

/// The system answers "Лестница" to "ladder". A card has the small letter that was typed.
@MainActor
enum TranslationCase {
    /// One for all: a long list asks it thousands of times.
    private static let checker = UITextChecker()
    private static let languages = UITextChecker.availableLanguages

    static func fitted(_ answer: String, to question: String, language: String) -> String {
        guard let first = answer.first, first.isUppercase, question.first?.isUppercase != true else { return answer }
        // German nouns are written like that; "NATO" and "I" too.
        guard language != "de", !answer.dropFirst().contains(where: \.isUppercase), answer.count > 1 else { return answer }
        let small = first.lowercased() + answer.dropFirst()
        // "monday" is a mistake, "stepladder" is not.
        guard let known = languages.first(where: { $0 == language || $0.hasPrefix(language + "_") }) else { return answer }
        let mistake = checker.rangeOfMisspelledWord(
            in: small, range: NSRange(small.startIndex..., in: small), startingAt: 0, wrap: false, language: known
        )
        return mistake.location == 0 ? answer : small
    }
}
