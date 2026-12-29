import XCTest
@testable import flipabulary

@MainActor
final class PhoneTranslationTests: XCTestCase {
    private let english = TopicLanguage(code: "en"), russian = TopicLanguage(code: "ru")

    private func asked(_ word: String = "", _ translation: String = "", _ example: String = "", _ translated: String = "") -> [CardTranslation.Question] {
        var draft = CardDraft()
        draft.word = word
        draft.translation = translation
        draft.sourceExample = example
        draft.translatedExample = translated
        return CardTranslation.questions(for: draft, learned: english, translation: russian)
    }

    func testOnlyTheEmptyHalfIsAsked() {
        let there = TranslationPair(english, russian), back = TranslationPair(russian, english)
        XCTAssertEqual(asked(), [])
        XCTAssertEqual(asked("ladder", "лестница"), [])
        XCTAssertEqual(asked(" ladder "), [.init(target: .translation, text: "ladder", pair: there)])
        XCTAssertEqual(asked("", "стремянка"), [.init(target: .word, text: "стремянка", pair: back)])
        XCTAssertEqual(asked("", "", "", "Поставь лестницу."), [.init(target: .example, text: "Поставь лестницу.", pair: back)])
        XCTAssertEqual(asked("ladder", "", "A ladder."), [
            .init(target: .translation, text: "ladder", pair: there), .init(target: .exampleTranslation, text: "A ladder.", pair: there)
        ])
    }

    func testAPairNeedsTwoLanguagesTheSystemKnows() {
        XCTAssertNil(TranslationPair(english, english))
        XCTAssertNil(TranslationPair(english, nil))
        XCTAssertNil(TranslationPair(TopicLanguage(typed: "Klingon"), english))
        XCTAssertEqual(TranslationPair(english, TopicLanguage(code: "pt-BR"))?.target, "pt")
    }

    func testAPhraseIsMarkedFromItsFirstToItsLastWord() {
        var marks = SentenceWords("Please, put up with it. 我喜欢猫")
        XCTAssertEqual(marks.words.prefix(5), ["Please", "put", "up", "with", "it"])
        XCTAssertGreaterThan(marks.words.count, 6, "Chinese has no spaces")
        XCTAssertNil(marks.marked)
        marks.tap(1)
        XCTAssertEqual(marks.marked, "put")
        marks.tap(3)
        XCTAssertEqual(marks.marked, "put up with")
        marks.tap(2)
        XCTAssertNil(marks.marked, "a tap on a marked word starts again")
    }

    func testAnAnswerHasTheLetterOfTheQuestion() {
        XCTAssertEqual(TranslationCase.fitted("Stepladder", to: "стремянка", language: "en"), "stepladder")
        XCTAssertEqual(TranslationCase.fitted("Stepladder", to: "Стремянка", language: "en"), "Stepladder")
        XCTAssertEqual(TranslationCase.fitted("Monday", to: "понедельник", language: "en"), "Monday")
        XCTAssertEqual(TranslationCase.fitted("Leiter", to: "ladder", language: "de"), "Leiter")
        XCTAssertEqual(TranslationCase.fitted("NATO", to: "нато", language: "en"), "NATO")
    }

    func testAnEditedImportKeepsWhatTheSmallEditorDoesNotShow() {
        let card = ImportedCard(word: "nail", translation: "гвоздь", example: nil, translatedExample: nil, phonetic: "neɪl", partOfSpeech: "noun", tags: ["tools"])
        var draft = card.draft
        draft.translation = " ноготь "
        let changed = card.changed(by: draft)
        XCTAssertEqual(changed.translation, "ноготь")
        XCTAssertNil(changed.example)
        XCTAssertEqual(changed.phonetic, "neɪl")
        XCTAssertEqual(changed.tags, ["tools"])
    }
}
