import XCTest
@testable import flipabulary

/// Files made by other apps and by hand: no row may be lost or changed silently.
final class ImportFileSafetyTests: XCTestCase {
    private func cards(_ text: String, encoding: String.Encoding = .utf8) throws -> [ImportedCard] {
        let data = try XCTUnwrap(text.data(using: encoding))
        return try ImportExportService.parseCSV(data: data, fileName: "file.csv").decks.flatMap(\.cards)
    }

    func testAQuoteThatNeverClosesDoesNotSwallowTheRowsAfterIt() throws {
        let cards = try cards("Haus,house\nZoll,\"5 inch\nHund,dog\nKatze,cat\n")
        XCTAssertEqual(cards.map(\.word), ["Haus", "Zoll", "Hund", "Katze"])
        XCTAssertEqual(cards[1].translation, "\"5 inch")
    }

    func testTwoBrokenQuotesInARowKeepBothRows() throws {
        let cards = try cards("\"apple,pomme\n\"pear\",poire\n\"a, b\" ,c\n")
        XCTAssertEqual(cards.map(\.word), ["\"apple", "pear", "a, b"])
        XCTAssertEqual(cards.map(\.translation), ["pomme", "poire", "c"])
    }

    func testWordsThatContainColumnNamesAreNotAHeader() throws {
        XCTAssertEqual(try cards("password,backpack\nHund,dog\n").map(\.word), ["password", "Hund"])
    }

    func testCommonHeadersAreStillRecognised() throws {
        for header in ["Word,Translation", "Front,Back", "Words;Translations", "English word,Russian translation", "Term (EN),Definition", "source_text,target-text"] {
            XCTAssertEqual(try cards("\(header)\nHund,dog\n".replacingOccurrences(of: ",dog", with: header.contains(";") ? ";dog" : ",dog")).map(\.word), ["Hund"], header)
        }
    }

    func testFilesSavedByExcelInARegionalEncodingAreReadable() throws {
        XCTAssertEqual(try cards("собака;Hund\nкошка;Katze\n", encoding: .windowsCP1251).map(\.word), ["собака", "кошка"])
        XCTAssertEqual(try cards("schön;beautiful\nStraße;street\n", encoding: .windowsCP1252).map(\.word), ["schön", "Straße"])
        XCTAssertEqual(try cards("książka;book\nżółty;yellow\n", encoding: .windowsCP1250).map(\.word), ["książka", "żółty"])
    }

    @MainActor
    func testOwnExportComesBackUnchanged() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack()
        for (word, translation, tag) in [("<div>", "a block", "phrasal verb"), ("&amp;", "Array<String>", "b"), ("say \"hi\"", "line one\nline two", "c, d")] {
            harness.makeCard(word: word, translation: translation, stack: stack, tags: [tag])
        }
        try harness.save()
        let plan = try ImportExportService.parseCSV(data: ImportExportService.exportCSV(stack: stack), fileName: "own.csv")
        let cards = plan.decks.flatMap(\.cards)
        XCTAssertEqual(Set(cards.map(\.word)), ["<div>", "&amp;", "say \"hi\""])
        XCTAssertEqual(Set(cards.map(\.translation)), ["a block", "Array<String>", "line one\nline two"])
        XCTAssertEqual(cards.first { $0.word == "<div>" }?.tags, ["phrasal verb"])
        XCTAssertEqual(plan.skippedRows, 0)
    }
}
