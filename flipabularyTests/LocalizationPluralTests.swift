import XCTest
@testable import flipabulary

/// Counted nouns follow each language's plural rules ("1 word", "3 слова", "5 słów"), including keys with
/// two numbers where the noun follows only one of them.
final class LocalizationPluralTests: XCTestCase {
    private func text(_ key: String, _ language: AppLanguage, _ arguments: CVarArg...) -> String {
        String(format: L10n.string(key, language: language), locale: language.locale, arguments: arguments)
    }

    func testSingleCountsUseThePluralFormOfEachLanguage() {
        XCTAssertEqual(text("%lld words", .english, 1), "1 word")
        XCTAssertEqual(text("%lld words", .english, 2), "2 words")
        XCTAssertEqual(text("%lld words", .german, 1), "1 Wort")
        XCTAssertEqual(text("%lld words", .russian, 1), "1 слово")
        XCTAssertEqual(text("%lld words", .russian, 3), "3 слова")
        XCTAssertEqual(text("%lld words", .russian, 5), "5 слов")
        XCTAssertEqual(text("%lld words", .russian, 11), "11 слов")
        XCTAssertEqual(text("%lld words", .russian, 21), "21 слово")
        XCTAssertEqual(text("%lld words", .ukrainian, 2), "2 слова")
        XCTAssertEqual(text("%lld words", .polish, 22), "22 słowa")
        XCTAssertEqual(text("%lld words", .polish, 5), "5 słów")
        XCTAssertEqual(text("%lld words", .japanese, 1), "単語1件")

        XCTAssertEqual(text("Use %lld fewer characters.", .polish, 1), "Usuń 1 znak.")
        XCTAssertEqual(text("%lld rows were skipped.", .english, 1), "1 row was skipped.")
    }

    func testCountWithTextFollowsTheNumber() {
        XCTAssertEqual(text("Review %lld due cards in %@", .russian, 1, "Испанский"), "Повторить 1 карточку в колоде «Испанский»")
        XCTAssertEqual(text("Review %lld due cards in %@", .english, 4, "Spanish"), "Review 4 due cards in Spanish")
    }

    func testTheNounFollowsTheRightOneOfTwoNumbers() {
        XCTAssertEqual(text("%lld of %lld words learned", .english, 1, 1), "1 of 1 word learned")
        XCTAssertEqual(text("%lld of %lld words learned", .english, 1, 5), "1 of 5 words learned")
        XCTAssertEqual(text("%lld of %lld words learned", .russian, 1, 21), "1 из 21 слова выучено")
        XCTAssertEqual(text("%lld of %lld words learned", .russian, 2, 5), "2 из 5 слов выучено")
        XCTAssertEqual(text("%lld of %lld words learned", .french, 1, 5), "1 mot appris sur 5")
        XCTAssertEqual(text("%lld of %lld words learned", .french, 3, 5), "3 mots appris sur 5")
        XCTAssertEqual(text("%lld of %lld repeats", .english, 1, 1), "1 of 1 repeat")
        XCTAssertEqual(text("%lld of %lld words at the first try", .english, 1, 1), "1 of 1 word at the first try")
        XCTAssertEqual(text("%lld of %lld words at the first try", .russian, 10, 12), "10 из 12 слов с первой попытки")
        XCTAssertEqual(text("%lld of %lld words at the first try", .russian, 20, 21), "20 из 21 слова с первой попытки")
        XCTAssertEqual(text("%lld of %lld words at the first try", .italian, 1, 5), "1 parola su 5 al primo tentativo")
        XCTAssertEqual(text("%lld letters", .ukrainian, 9), "9 букв")
        XCTAssertEqual(text("%lld of %lld letters", .russian, 1, 1), "1 из 1 буквы")
        XCTAssertEqual(text("%lld of %lld letters", .russian, 1, 4), "1 из 4 букв")
        XCTAssertEqual(text("%lld of %lld letters", .french, 1, 4), "1 lettre sur 4")
        XCTAssertEqual(text("%lld of %lld letters", .japanese, 1, 4), "1/4文字")
        XCTAssertEqual(text("%lld of %lld\ncards", .english, 1, 1), "1 of 1\ncard")
        XCTAssertEqual(text("%lld of %lld\ncards", .russian, 1, 21), "1 из 21\nкарточки")
        XCTAssertEqual(text("%lld of %lld\ncards", .russian, 1, 3), "1 из 3\nкарточек")
        XCTAssertEqual(text("%lld of %lld\nwords", .polish, 1, 22), "1 z 22\nsłów")
        XCTAssertEqual(text("%lld / %lld repeats", .russian, 2, 3), "2 / 3 повтора")
        XCTAssertEqual(text("%lld words are waiting", .english, 1), "1 word is waiting")
        XCTAssertEqual(text("%lld words are waiting", .russian, 1), "1 слово ждёт")
        XCTAssertEqual(text("%lld words are waiting", .russian, 23), "23 слова ждут")
        XCTAssertEqual(text("%lld words are waiting", .polish, 5), "5 słów czeka")
    }

    /// The counter of a review and the ring of a result put the noun under the numbers.
    func testTheCounterHasTwoLinesInEveryLanguage() {
        for language in AppLanguage.allCases {
            for key in ["%lld of %lld\ncards", "%lld of %lld\nwords"] {
                XCTAssertEqual(text(key, language, 1, 21).components(separatedBy: "\n").count, 2, "\(language): \(key)")
            }
        }
    }

    /// Words that only agree with the count in translation ("1 guardada", "5 zapisanych", "1 відповідь").
    func testParticiplesAgreeWithTheCount() {
        XCTAssertEqual(text("%lld saved · %lld due", .spanish, 1, 1), "1 guardada · 1 pendiente")
        XCTAssertEqual(text("%lld saved · %lld due", .spanish, 2, 3), "2 guardadas · 3 pendientes")
        XCTAssertEqual(text("%lld saved", .polish, 1), "1 zapisane")
        XCTAssertEqual(text("%lld saved", .polish, 5), "5 zapisanych")
        XCTAssertEqual(text("%lld answered · %lld in session", .french, 1, 4), "1 répondue · 4 dans la session")
        XCTAssertEqual(text("%lld answered · %lld in session", .ukrainian, 1, 4), "1 відповідь · 4 за сеанс")
        XCTAssertEqual(text("%lld answered · %lld in session", .ukrainian, 5, 9), "5 відповідей · 9 за сеанс")
        XCTAssertEqual(text("%@, %lld due, %lld saved", .italian, "Mazzo", 2, 1), "Mazzo, 2 in scadenza, 1 salvata")
    }
}
