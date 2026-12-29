import SQLite3
import XCTest
@testable import flipabulary

/// Real Anki packages: a ZIP file with an SQLite collection inside.
final class AnkiImportTests: XCTestCase {
    private struct Note {
        var fields: [String]
        var cards: [(deck: Int, homeDeck: Int)]
    }

    func testFieldsAreFoundByNameAndNeverUsedTwice() throws {
        let plan = try parse(
            fieldNames: ["Translation", "Word", "Example Translation", "Example"],
            notes: [Note(fields: ["дом", "house", "Большой дом.", "A big house."], cards: [(1, 0)])],
            decks: [1: "Nouns"]
        )
        let card = try XCTUnwrap(plan.decks.first?.cards.first)
        XCTAssertEqual(card.word, "house")
        XCTAssertEqual(card.translation, "дом")
        XCTAssertEqual(card.example, "A big house.")
        XCTAssertEqual(card.translatedExample, "Большой дом.")
    }

    func testAFieldWithoutATellingNameTakesTheFreePlace() throws {
        let plan = try parse(
            fieldNames: ["Meaning", "Kanji"],
            notes: [Note(fields: ["tree", "木"], cards: [(1, 0)])],
            decks: [1: "Kanji"]
        )
        XCTAssertEqual(plan.decks[0].cards[0].word, "木")
        XCTAssertEqual(plan.decks[0].cards[0].translation, "tree")

        let plain = try parse(
            fieldNames: ["Feld 1", "Feld 2"],
            notes: [Note(fields: ["Baum", "tree"], cards: [(1, 0)])],
            decks: [1: "Deck"]
        )
        XCTAssertEqual(plain.decks[0].cards[0].word, "Baum")
        XCTAssertEqual(plain.decks[0].cards[0].translation, "tree")
    }

    func testAnExampleIsNeverTakenForTheTranslation() throws {
        let plan = try parse(
            fieldNames: ["Word", "Example"],
            notes: [Note(fields: ["house", "A big house."], cards: [(1, 0)])],
            decks: [1: "Nouns"]
        )
        XCTAssertEqual(plan.totalCards, 0)
        let word = try XCTUnwrap(plan.decks.first?.untranslated.first)
        XCTAssertEqual(word.word, "house")
        XCTAssertEqual(word.example, "A big house.")
    }

    func testEveryDeckKeepsItsWords() throws {
        let long = "Spanish::" + String(repeating: "x", count: 70)
        let plan = try parse(
            fieldNames: ["Front", "Back"],
            notes: [
                Note(fields: ["uno", "one"], cards: [(1, 0), (2, 0)]),
                Note(fields: ["dos", "two"], cards: [(9, 2)]),
                Note(fields: ["tres", "three"], cards: [(3, 0)]),
                Note(fields: ["cuatro", "four"], cards: [(4, 0)]),
                Note(fields: ["cinco", "five"], cards: [(5, 0)])
            ],
            decks: [1: "A::B", 2: "A · B", 3: long + "::Lesson 1", 4: long + "::Lesson 2", 5: "Other", 9: "Custom study"]
        )
        XCTAssertEqual(plan.decks.map { $0.cards.map(\.word) }, [["uno"], ["uno", "dos"], ["tres"], ["cuatro"], ["cinco"]])
        XCTAssertEqual(Set(plan.decks.map(\.name)).count, 5)
        XCTAssertTrue(plan.decks.allSatisfy { $0.name.count <= 60 })
        XCTAssertTrue(plan.decks[2].name.hasSuffix("Lesson 1"))
    }

    func testFormattingInsideAWordDoesNotSplitIt() {
        XCTAssertEqual(HTMLText.clean("un<b>believ</b>able <span style=\"color:red\">x</span>"), "unbelievable x")
        XCTAssertEqual(HTMLText.clean("one<div>two</div>"), "one two")
        XCTAssertEqual(HTMLText.clean("&amp;lt;"), "&lt;")
    }

    func testCSVHeaderWorksInAnyOrder() throws {
        let csv = "Example translation,Example,Translation,Word\nБольшой дом.,A big house.,дом,house\n"
        let card = try XCTUnwrap(ImportExportService.parseCSV(data: Data(csv.utf8), fileName: "a.csv").decks.first?.cards.first)
        XCTAssertEqual([card.word, card.translation, card.example, card.translatedExample], ["house", "дом", "A big house.", "Большой дом."])
    }

    func testLongCSVStackNamesDoNotMerge() throws {
        let long = String(repeating: "x", count: 70)
        let csv = "Word,Translation,Stack\na,b,\(long) 1\na,b,\(long) 2\nc,d,Short\n"
        let plan = try ImportExportService.parseCSV(data: Data(csv.utf8), fileName: "a.csv")
        XCTAssertEqual(plan.decks.count, 3)
        XCTAssertEqual(Set(plan.decks.map(\.name)).count, 3)
        XCTAssertTrue(plan.decks.allSatisfy { $0.name.count <= 60 })
        XCTAssertEqual(plan.decks.last?.name, "Short")
    }

    @MainActor
    func testNewStackNamesAndOwnTags() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack(name: "Spanish")
        let card = harness.makeCard(word: "a", translation: "b", stack: stack)
        card.tags = harness.library.resolveTags(["grammar|verbs", "one, two"])
        try harness.save()
        XCTAssertEqual(harness.library.unusedStackName("spanish"), "spanish 2")
        XCTAssertEqual(harness.library.stack(named: "SPANISH")?.id, stack.id)

        let data = ImportExportService.exportCSV(stack: stack)
        let back = try ImportExportService.parseCSV(data: data, fileName: "Spanish.csv")
        XCTAssertEqual(Set(back.decks[0].cards[0].tags), ["grammar|verbs", "one, two"])
    }

    // MARK: Package builder

    private func parse(fieldNames: [String], notes: [Note], decks: [Int: String]) throws -> ImportPlan {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).anki2")
        defer { try? FileManager.default.removeItem(at: url) }
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &handle), SQLITE_OK)
        func run(_ sql: String) { XCTAssertEqual(sqlite3_exec(handle, sql, nil, nil, nil), SQLITE_OK, sql) }
        func json(_ value: Any) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: value), as: UTF8.self).replacingOccurrences(of: "'", with: "''")
        }
        run("CREATE TABLE col (decks TEXT, models TEXT)")
        run("CREATE TABLE notes (id INTEGER, mid INTEGER, flds TEXT, tags TEXT)")
        run("CREATE TABLE cards (id INTEGER, nid INTEGER, did INTEGER, odid INTEGER)")
        let decksJSON = try json(Dictionary(uniqueKeysWithValues: decks.map { (String($0.key), ["name": $0.value]) }))
        let modelsJSON = try json(["7": ["flds": fieldNames.map { ["name": $0] }]])
        run("INSERT INTO col VALUES ('\(decksJSON)', '\(modelsJSON)')")
        for (index, note) in notes.enumerated() {
            run("INSERT INTO notes VALUES (\(index), 7, '\(note.fields.joined(separator: "\u{1f}"))', '')")
            for card in note.cards {
                run("INSERT INTO cards VALUES (\(index), \(index), \(card.deck), \(card.homeDeck))")
            }
        }
        sqlite3_close(handle)
        return try ImportExportService.parseAnki(data: zip("collection.anki2", try Data(contentsOf: url)), fileName: "test.apkg")
    }

    /// One stored (uncompressed) file.
    private func zip(_ name: String, _ content: Data) -> Data {
        func bytes(_ values: [(value: Int, size: Int)]) -> Data {
            var data = Data()
            for item in values {
                for index in 0..<item.size { data.append(UInt8((item.value >> (8 * index)) & 0xff)) }
            }
            return data
        }
        let size = content.count
        let length = name.utf8.count
        var local = bytes([(0x0403_4b50, 4), (20, 2), (0, 2), (0, 2), (0, 4), (0, 4), (size, 4), (size, 4), (length, 2), (0, 2)])
        local.append(Data(name.utf8))
        local.append(content)
        var central = bytes([(0x0201_4b50, 4), (20, 2), (20, 2), (0, 2), (0, 2), (0, 4), (Int(checksum(of: content)), 4), (size, 4), (size, 4), (length, 2), (0, 2)])
        central.append(bytes([(0, 2), (0, 2), (0, 2), (0, 4), (0, 4)]))
        central.append(Data(name.utf8))
        let end = bytes([(0x0605_4b50, 4), (0, 2), (0, 2), (1, 2), (1, 2), (central.count, 4), (local.count, 4), (0, 2)])
        return local + central + end
    }
}
