import XCTest
@testable import flipabulary

/// Lists as chats, notes and Quizlet really give them.
@MainActor
final class PastedListTests: XCTestCase {
    private func cards(_ text: String) throws -> [ImportedCard] {
        try ImportExportService.parsePasted(text, name: "Fishing").decks.flatMap { $0.cards + $0.untranslated }
    }

    private let header = "Word,Translation,Example,Translated example,Phonetic,Part of speech"

    func testAnAnswerInABlockOfCodeWithTalkAround() throws {
        let cards = try cards("""
        Sure! Here are your cards:

        ```csv
        \(header)
        "ladder","лестница","The ladder, I think, is short.","Лестница, думаю, короткая.","ˈlædər","noun"
        "hook","крючок","","","","noun"
        ```

        Good luck, and tell me if you need more!
        """)
        XCTAssertEqual(cards.map(\.word), ["ladder", "hook"])
        XCTAssertEqual(cards[0].example, "The ladder, I think, is short.")
        XCTAssertEqual(cards[0].partOfSpeech, "noun")
        XCTAssertNil(cards[1].example)
    }

    func testTalkAroundWithoutABlock() throws {
        let cards = try cards("Вот карточки, как вы просили:\n\n\(header)\n\"boat\", \"лодка\", \"We rented a boat.\", \"Мы взяли лодку.\", \"bəʊt\", \"noun\"\n\nУдачи!")
        XCTAssertEqual(cards.map(\.word), ["boat"])
        XCTAssertEqual(cards[0].translation, "лодка")
        XCTAssertEqual(cards[0].translatedExample, "Мы взяли лодку.")
    }

    func testAMarkdownTable() throws {
        let cards = try cards("""
        Here you go:
        | Word | Translation | Example |
        |:-----|:-----------:|--------:|
        | **reel** | катушка | My reel is broken, sadly. |
        | carp | карп | |
        """)
        XCTAssertEqual(cards.map(\.word), ["reel", "carp"])
        XCTAssertEqual(cards[0].example, "My reel is broken, sadly.")
    }

    func testTypographicQuotes() throws {
        let cards = try cards("“Word”,“Translation”,“Example”\n“ladder”,“лестница”,“He said “no”, and left.”\n„hook“,„крючок“,„“")
        XCTAssertEqual(cards.first?.word, "ladder")
        XCTAssertEqual(cards.first?.translation, "лестница")
        XCTAssertEqual(cards.count, 2)
    }

    func testANumberedListWithDashes() throws {
        let cards = try cards("1. ladder - лестница, стремянка\n2. well-known — известный\n3) nail\n\n- hook – крючок\n* boat - лодка")
        XCTAssertEqual(cards.map(\.word), ["ladder", "well-known", "hook", "boat", "nail"])
        XCTAssertEqual(cards[0].translation, "лестница, стремянка")
        XCTAssertEqual(cards.last?.translation, "")
    }

    func testQuizletAndPlainCSVStayAsTheyAre() throws {
        XCTAssertEqual(try cards("Hund\tdog, hound\nKatze\tcat - pet").map(\.translation), ["dog, hound", "cat - pet"])
        XCTAssertEqual(try cards("ladder,лестница\nhook,крючок").map(\.translation), ["лестница", "крючок"])
        XCTAssertEqual(try cards("nail\nwrench\npliers").map(\.word), ["nail", "wrench", "pliers"])
        XCTAssertThrowsError(try cards("  \n"))
    }

    func testTheNameAndTheLanguagesGoToTheNewStack() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        var plan = try ImportExportService.parsePasted("ladder,лестница", name: "Fishing")
        XCTAssertEqual(plan.suggestedStackName, "Fishing")
        plan.wordLanguageCode = "en"
        plan.translationLanguageCode = "ru"
        _ = try harness.library.importPlan(plan, destinationStackID: nil).get()
        let stack = try XCTUnwrap(harness.library.stack(named: "Fishing"))
        XCTAssertEqual(stack.wordLanguageCode, "en")
        XCTAssertEqual(stack.translationLanguageCode, "ru")
    }

    // MARK: The request

    func testTheRequestHoldsOurHeaderAndWhatWasChosen() {
        var request = OwnAIRequest()
        XCTAssertTrue(request.text.contains("[your topic]"))
        request.topic = " fishing "
        request.learned = TopicLanguage(code: "de")
        request.translation = TopicLanguage(code: "fr")
        request.count = 50
        request.level = .middle
        for part in [header, "Make 50 cards", "Topic: fishing\n", "German", "French", "B1-B2", "ladder"] {
            XCTAssertTrue(request.text.contains(part), part)
        }
    }

    func testAnExampleLineOfTheRequestIsReadBack() throws {
        let line = OwnAIRequest().text.components(separatedBy: "\n").first { $0.hasPrefix("\"ladder\"") }
        let card = try XCTUnwrap(try cards(header + "\n" + XCTUnwrap(line)).first)
        XCTAssertEqual(card.word, "ladder")
        XCTAssertEqual(card.phonetic, "ˈlædər")
        XCTAssertEqual(card.partOfSpeech, "noun")
    }
}
