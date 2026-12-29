import SwiftData
import XCTest
@testable import flipabulary

@MainActor
final class ImportUndoTests: XCTestCase {
    private func card(_ word: String, _ translation: String, tags: [String] = []) -> ImportedCard {
        ImportedCard(word: word, translation: translation, example: nil, translatedExample: nil, phonetic: "x", partOfSpeech: nil, tags: tags)
    }

    private func plan(_ cards: [ImportedCard], deck: String = "Kitchen", decks: Bool = false) -> ImportPlan {
        ImportPlan(format: .csv, sourceName: "a.csv", decks: [ImportedDeck(name: deck, cards: cards)], skippedRows: 0, usesDeckNames: decks)
    }

    func testANewStackIsGoneWithItsWordsAndTags() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let before = harness.library.stacks().map(\.id), tags = harness.library.tags().count
        let summary = try harness.library.importPlan(plan([card("cup", "чашка", tags: ["home"]), card("fork", "вилка")]), destinationStackID: nil).get()
        XCTAssertEqual(summary.cardIDs.count, 2)
        XCTAssertEqual(try harness.library.takeBack(summary, keeping: summary.newStackIDs).get(), 0)
        XCTAssertNotNil(harness.library.stack(named: "Kitchen"), "other words wait in it")
        XCTAssertEqual(try harness.library.takeBack(summary).get(), 0)
        XCTAssertEqual(harness.library.stacks().map(\.id), before)
        XCTAssertEqual(harness.library.tags().count, tags)
    }

    func testALibraryThatCannotBeReadIsNotTakenBack() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let summary = try harness.library.importPlan(plan([card("cup", "чашка")]), destinationStackID: nil).get()
        harness.maintenance.readOverride = { throw CocoaError(.fileReadUnknown) }
        guard case .failure = harness.library.takeBack(summary) else { return XCTFail("nothing was taken back") }
        harness.maintenance.readOverride = nil
        XCTAssertEqual(try harness.library.takeBack(summary).get(), 0)
        XCTAssertNil(harness.library.stack(named: "Kitchen"))
        // Nor is it an empty one to import into: "Kitchen" would be there twice.
        harness.maintenance.readOverride = { throw CocoaError(.fileReadUnknown) }
        guard case .failure = harness.library.importPlan(plan([card("cup", "чашка")]), destinationStackID: nil) else { return XCTFail("imported") }
        harness.maintenance.readOverride = nil
        XCTAssertNil(harness.library.stack(named: "Kitchen"))
    }

    func testWordsThatWereThereStay() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        _ = try harness.library.importPlan(plan([card("cup", "чашка")]), destinationStackID: nil).get()
        let stack = try XCTUnwrap(harness.library.stack(named: "Kitchen"))
        let summary = try harness.library.importPlan(plan([card("cup", "чашка"), card("fork", "вилка")]), destinationStackID: stack.id).get()
        XCTAssertEqual(summary.imported, 1)
        XCTAssertTrue(summary.newStackIDs.isEmpty)
        XCTAssertEqual(try harness.library.takeBack(summary).get(), 0)
        XCTAssertEqual(stack.cards.map(\.word), ["cup"])
    }

    func testAWordChangedMeanwhileStaysWithItsStack() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let summary = try harness.library.importPlan(plan([card("cup", "чашка"), card("fork", "вилка")]), destinationStackID: nil).get()
        let stack = try XCTUnwrap(harness.library.stack(named: "Kitchen"))
        let cup = try XCTUnwrap(stack.cards.first { $0.word == "cup" })
        cup.translation = "кружка"
        cup.updatedAt = cup.createdAt.addingTimeInterval(60)
        XCTAssertEqual(try harness.library.takeBack(summary).get(), 1)
        XCTAssertEqual(harness.library.stack(named: "Kitchen")?.cards.map(\.translation), ["кружка"])
    }

    func testAWordChosenForAWordSetStays() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let summary = try harness.library.importPlan(plan([card("cup", "чашка"), card("fork", "вилка")]), destinationStackID: nil).get()
        let cup = try XCTUnwrap(harness.library.stack(named: "Kitchen")?.cards.first { $0.word == "cup" })
        harness.preferences.preferences.widgetWordSets = [WidgetWordSet(name: "One", cardIDs: [cup.id])]
        XCTAssertEqual(try harness.library.takeBack(summary).get(), 1)
        XCTAssertEqual(harness.library.stack(named: "Kitchen")?.cards.map(\.word), ["cup"])
    }

    func testLanguagesComeWithTheWordsAndGoWithThem() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        _ = try harness.library.importPlan(plan([card("cup", "чашка")]), destinationStackID: nil).get()
        let stack = try XCTUnwrap(harness.library.stack(named: "Kitchen"))
        var second = plan([card("fork", "вилка")])
        second.wordLanguageCode = "en"
        second.translationLanguageCode = "ru"
        let summary = try harness.library.importPlan(second, destinationStackID: stack.id).get()
        XCTAssertEqual([stack.wordLanguageCode, stack.translationLanguageCode], ["en", "ru"])
        _ = try harness.library.takeBack(summary).get()
        XCTAssertNil(stack.wordLanguageCode)

        // Chosen anew after the import: that stays.
        let third = try harness.library.importPlan(second, destinationStackID: stack.id).get()
        _ = harness.library.setLanguages(of: stack, word: TopicLanguage(code: "en"), translation: TopicLanguage(code: "uk"))
        _ = try harness.library.takeBack(third).get()
        XCTAssertEqual([stack.wordLanguageCode, stack.translationLanguageCode], ["en", "uk"])

        // A stack that knows its languages keeps them.
        _ = harness.library.setLanguages(of: stack, word: TopicLanguage(code: "de"), translation: TopicLanguage(code: "ru"))
        _ = try harness.library.importPlan(second, destinationStackID: stack.id).get()
        XCTAssertEqual(stack.wordLanguageCode, "de")
    }

    func testRepeatsAreCountedAsTheImportCountsThem() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        _ = try harness.library.importPlan(plan([card("cup", "чашка")]), destinationStackID: nil).get()
        let id = harness.library.stack(named: "Kitchen")?.id
        let list = plan([card("Cup", "чашка"), card("fork", "вилка"), card("fork", "вилка"), card("cup", "кружка")])
        let byName = plan(list.decks[0].cards, decks: true)
        XCTAssertEqual(harness.library.duplicates(in: list, destinationStackID: nil), 1)
        XCTAssertEqual(harness.library.duplicates(in: list, destinationStackID: id), 2)
        XCTAssertEqual(harness.library.duplicates(in: byName, destinationStackID: nil), 2)
        XCTAssertEqual(try harness.library.importPlan(list, destinationStackID: id).get().skipped, 2)
    }

    func testAnotherWordLosesTheTranscription() {
        var draft = card("cup", "чашка").draft
        draft.translation = "кружка"
        XCTAssertEqual(card("cup", "чашка").changed(by: draft).phonetic, "x")
        draft.word = "mug"
        XCTAssertNil(card("cup", "чашка").changed(by: draft).phonetic)
    }
}
