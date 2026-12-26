import XCTest
@testable import flipabulary

final class AnswerCheckTests: XCTestCase {
    private func verdict(_ typed: String, _ saved: String, others: [String] = [], language: String? = nil) -> AnswerCheck.Verdict {
        AnswerCheck(typed: typed, accepted: [saved], otherAnswers: others, language: language).verdict
    }

    func testTheSavedTextIsRightHoweverItsLinesAreTyped() {
        for typed in ["red\nblue", "red blue", "red", "blue"] {
            XCTAssertEqual(AnswerCheck(typed: typed, accepted: ["red\nblue"]).verdict, .right, typed)
        }
    }

    func testSharpSAndNumbers() {
        XCTAssertEqual(verdict("Masse", "Maße", others: ["Masse"], language: "de"), .wrong)
        XCTAssertEqual(verdict("MAẞE", "Maße", language: "de"), .right)
        XCTAssertEqual(verdict("Strasse", "Straße", language: "de"), .almost)
        XCTAssertEqual(verdict("10001", "10000"), .wrong)
        XCTAssertEqual(verdict("2+2=5", "2+2=4"), .wrong)
        XCTAssertEqual(verdict("2-2=4", "2+2=4"), .wrong)
        XCTAssertEqual(verdict("vitamim B12", "vitamin B12"), .almost)
    }

    func testMeaningsOfTwoCardsTypedTogether() {
        XCTAssertEqual(AnswerCheck(typed: "собака, пёс", accepted: ["собака", "пёс"]).verdict, .right)
        XCTAssertEqual(AnswerCheck(typed: "собака, кот", accepted: ["собака", "пёс"]).verdict, .wrong)
    }

    func testAnotherWordIsNoMissingAccent() {
        let letters = MissingLetters(letters: Array("má"), hidden: [1])
        XCTAssertEqual(letters.verdict(typed: "a", language: "vi", others: ["mà"]), .almost)
        XCTAssertEqual(letters.verdict(typed: "à", language: "vi", others: ["mà"]), .wrong)
    }

    func testRight() {
        let table: [(typed: String, saved: String, language: String?)] = [
            ("dog", "dog", nil),
            ("  Dog ", "dog", nil),
            ("ice   cream", "ice cream", nil),
            ("Really?", "really", nil),
            ("don't", "don’t", nil),
            ("well‑known", "well-known", nil),
            ("ежик", "ёжик", nil),
            ("cafe\u{301}", "café", nil),
            ("собака", "собака, пёс", nil),
            ("пес", "собака, пёс", nil),
            ("собака, пёс", "собака, пёс", nil),
            ("пёс; собака", "собака, пёс", nil),
            ("color", "colour / color", nil),
            ("wrist", "wrist (doll)", nil),
            ("wrist doll", "wrist (doll)", nil),
            ("wrist (doll)", "wrist (doll)", nil),
            ("color", "colo(u)r", nil),
            ("colour", "colo(u)r", nil),
            ("joint", "wrist (doll, toy), joint", nil),
            ("Hund", "der Hund", "de"),
            ("der Hund", "der Hund", "de"),
            ("acqua", "l’acqua", "it"),
            ("house", "the house", "en-GB"),
            ("犬", "犬、いぬ", nil),
            ("ISTANBUL", "istanbul", nil),
            ("...", "...", nil),
            ("نعم؟", "نعم", nil),
            ("кіт:", "кіт", nil),
            ("犬", "犬／いぬ", nil),
            ("так", "та\u{301}к", nil),
            ("мама", "ма\u{301}ма", nil),
            ("ինչու", "ինչո՞ւ", nil),
            ("IŞIK", "ışık", "tr")
        ]
        for row in table {
            XCTAssertEqual(verdict(row.typed, row.saved, language: row.language), .right, "\(row)")
        }
    }

    func testAlmost() {
        let table: [(typed: String, saved: String, language: String?)] = [
            ("cafe", "café", nil),
            ("schon", "schön", nil),
            ("ephmeral", "ephemeral", nil),
            ("ephemmeral", "ephemeral", nil),
            ("ephemerel", "ephemeral", nil),
            ("ehpemeral", "ephemeral", nil),
            ("ephemeralx", "ephemeral", nil),
            ("phemeral", "ephemeral", nil),
            ("the huose", "the house", nil),
            ("Kaze", "die Katze", "de"),
            ("die Kaze", "die Katze", "de"),
            ("email", "e-mail", nil)
        ]
        for row in table {
            XCTAssertEqual(verdict(row.typed, row.saved, language: row.language), .almost, "\(row)")
        }
    }

    func testWrong() {
        let table: [(typed: String, saved: String, language: String?)] = [
            ("", "dog", nil),
            ("  ", "dog", nil),
            ("cat", "dog", nil),
            ("dig", "dog", nil),
            ("ephmerel", "ephemeral", nil),
            ("Hund", "der Hund", nil),
            ("die Hund", "der Hund", "de"),
            ("der", "der Hund", "de"),
            ("einen Hammer", "einem Hammer", "de"),
            ("le mesa", "la mesa", nil),
            ("мои", "мой", nil),
            ("かき", "かぎ", nil),
            ("собака, кот", "собака, пёс", nil),
            ("doll", "wrist (doll)", nil),
            ("houze gardem", "house garden", nil),
            ("icecream", "ice cream", nil)
        ]
        for row in table {
            XCTAssertEqual(verdict(row.typed, row.saved, language: row.language), .wrong, "\(row)")
        }
    }

    func testAnotherWordOfTheLibraryIsNoTypo() {
        XCTAssertEqual(verdict("house", "horse"), .almost)
        XCTAssertEqual(verdict("house", "horse", others: ["home, house"]), .wrong)
        XCTAssertEqual(verdict("house", "horse", others: ["the house"], language: "en"), .wrong)
        XCTAssertEqual(verdict("schon", "schön", others: ["schon"]), .wrong)
        XCTAssertEqual(verdict("horse", "horse", others: ["horse"]), .right)
    }

    func testAnyWordSavedForTheQuestionIsRight() {
        let check = AnswerCheck(typed: "hound", accepted: ["dog", "hound"])
        XCTAssertEqual(check, AnswerCheck(typed: "hound", accepted: ["hound"]))
        XCTAssertEqual(check.verdict, .right)
    }

    func testTheFullFormIsShown() {
        XCTAssertEqual(AnswerCheck(typed: "hund", accepted: ["der Hund, der Köter"], language: "de").match, "der Hund")
        XCTAssertEqual(AnswerCheck(typed: "x", accepted: ["dog", "hound"]).match, "dog")
    }

    func testDifferences() {
        func marks(_ typed: String, _ saved: String) -> [[Int]] {
            let result = AnswerCheck.differences(typed: typed, saved: saved)
            return [result.typed.sorted(), result.saved.sorted()]
        }
        XCTAssertEqual(marks("Cafe", "café"), [[3], [3]])
        XCTAssertEqual(marks("ephmeral", "ephemeral"), [[], [3]])
        XCTAssertEqual(marks("dogg", "dog").map(\.count), [1, 0])
        XCTAssertEqual(marks("Dog", "dog"), [[], []])
        XCTAssertTrue(AnswerCheck.differences(typed: "IŞIK", saved: "ışık", language: "tr").typed.isEmpty)
    }
}
