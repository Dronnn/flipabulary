import XCTest
import SwiftData
@testable import flipabulary

/// Imported cards follow the editor rules (no silent truncation), and tags disappear with their last word.
@MainActor
final class ImportLimitsAndTagCleanupTests: XCTestCase {
    private var harness: TestHarness!

    override func setUp() async throws {
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func card(_ word: String, example: String? = nil, translatedExample: String? = nil) -> ImportedCard {
        ImportedCard(word: word, translation: "перевод", example: example, translatedExample: translatedExample, phonetic: nil, partOfSpeech: nil, tags: [])
    }

    func testCardLimitsMatchTheEditor() {
        let max = String(repeating: "a", count: 2_000)
        XCTAssertTrue(card("ok", example: max, translatedExample: max).fitsCardLimits)
        XCTAssertFalse(card("long", example: max + "a").fitsCardLimits)
        XCTAssertFalse(card("long", translatedExample: max + "a").fitsCardLimits)
        XCTAssertFalse(card(String(repeating: "w", count: 201)).fitsCardLimits)
        XCTAssertFalse(card("   ").fitsCardLimits)
    }

    func testCSVSkipsRowsWithTooLongExamplesInsteadOfCuttingThem() throws {
        let long = String(repeating: "x", count: 2_001)
        let exact = String(repeating: "y", count: 2_000)
        let csv = "word,translation,example\nfits,подходит,\(exact)\ntoo long,длинный,\(long)\n"
        let plan = try ImportExportService.parseCSV(data: Data(csv.utf8), fileName: "examples.csv")
        XCTAssertEqual(plan.totalCards, 1)
        XCTAssertEqual(plan.skippedRows, 1, "the preview must report the row that cannot be imported")
        XCTAssertEqual(plan.decks.first?.cards.first?.example, exact)
    }

    func testImportWriteSkipsCardsThatCouldNotBeSavedInTheEditor() throws {
        let plan = ImportPlan(
            format: .anki,
            sourceName: "deck.apkg",
            decks: [ImportedDeck(name: "Deck", cards: [
                card("fits", example: "short"),
                card("too long", example: String(repeating: "x", count: 2_001))
            ])],
            skippedRows: 0,
            usesDeckNames: true
        )
        guard case .success(let summary) = harness.library.importPlan(plan, destinationStackID: nil) else {
            return XCTFail("Expected import success")
        }
        XCTAssertEqual(summary.imported, 1)
        XCTAssertEqual(summary.skipped, 1)
        let imported = try XCTUnwrap(harness.library.cards().first { $0.word == "fits" })
        XCTAssertTrue(harness.library.validate(CardDraft(card: imported)).isValid, "every imported card can be edited and saved")
    }

    private func tagNames() -> [String] {
        harness.library.tags().map(\.name).sorted()
    }

    func testDeletingTheLastWordWithATagRemovesTheTag() throws {
        let stack = harness.makeStack()
        let first = harness.makeCard(word: "one", stack: stack, tags: ["shared"])
        let second = harness.makeCard(word: "two", stack: stack)
        second.tags = first.tags
        let only = harness.makeCard(word: "three", stack: stack, tags: ["lonely"])
        try harness.save()
        XCTAssertEqual(tagNames(), ["lonely", "shared"])

        guard case .success = harness.library.deleteCard(only) else { return XCTFail("delete") }
        XCTAssertEqual(tagNames(), ["shared"])
        guard case .success = harness.library.deleteCard(first) else { return XCTFail("delete") }
        XCTAssertEqual(tagNames(), ["shared"], "still used by another word")
        guard case .success = harness.library.deleteCard(second) else { return XCTFail("delete") }
        XCTAssertEqual(tagNames(), [])
    }

    func testRemovingATagFromItsLastWordRemovesTheTag() throws {
        let stack = harness.makeStack()
        let card = harness.makeCard(word: "one", stack: stack, tags: ["old"])
        try harness.save()

        var draft = CardDraft(card: card)
        draft.tagNames = ["new"]
        guard case .success = harness.library.saveCard(draft: draft, existing: card) else { return XCTFail("save") }
        XCTAssertEqual(tagNames(), ["new"])
    }

    func testDeletingAStackWithItsWordsRemovesTheirTagsOnly() throws {
        let doomed = harness.makeStack(name: "Doomed", isDefault: false)
        let kept = harness.makeStack(name: "Kept")
        harness.makeCard(word: "gone", stack: doomed, tags: ["gone tag"])
        harness.makeCard(word: "stays", stack: kept, tags: ["kept tag"])
        try harness.save()

        guard case .success = harness.library.deleteStack(doomed, mode: .deleteCards) else { return XCTFail("delete stack") }
        XCTAssertEqual(tagNames(), ["kept tag"])
    }
}
