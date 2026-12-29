import XCTest
@testable import flipabulary

/// What the learner decides in the preview, and that the numbers there are those of the import.
@MainActor
final class ImportSelectionTests: XCTestCase {
    private typealias Row = ImportSelection.Row
    private var harness: TestHarness!

    override func setUp() async throws { harness = try TestHarness() }
    override func tearDown() async throws {
        harness.finish()
        harness = nil
    }

    private func selection(_ csv: String) throws -> ImportSelection {
        ImportSelection(plan: try ImportExportService.parseCSV(data: Data(csv.utf8), fileName: "Tools.csv"))
    }

    private func translated(_ word: String, _ translation: String) -> ImportedCard {
        ImportedCard(word: word, translation: translation, example: nil, translatedExample: nil, phonetic: nil, partOfSpeech: nil, tags: [])
    }

    /// Checked by the phone first, then left to the AI: the corrections and the words taken out stay as they are.
    func testCorrectionsOutliveTheChangeFromThePhoneToTheAI() throws {
        var selection = try selection("word,translation\nladder,лестница\nsaw,пила\nnail,\nbank,\nhook,\n")
        let nail = Row(deck: 0, card: 0, isAlone: true), bank = Row(deck: 0, card: 1, isAlone: true), hook = Row(deck: 0, card: 2, isAlone: true)
        selection.way = .phone
        selection.add([nail: translated("nail", "ноготь"), bank: translated("bank", "банк"), hook: translated("hook", "крюк")])
        selection.correct(nail, to: translated("nail", "гвоздь"))
        selection.leaveOut(bank)
        selection.leaveOut(Row(deck: 0, card: 1))
        XCTAssertEqual(selection.counts, [3])
        XCTAssertEqual(selection.chosen.decks[0].cards.map(\.translation), ["лестница", "гвоздь", "крюк"])
        XCTAssertEqual(selection.chosen.skippedRows, 0)

        selection.way = .ai
        XCTAssertEqual(selection.counts, [3])
        XCTAssertEqual(selection.askedOfAI, 1)
        let plan = selection.chosen
        XCTAssertTrue(plan.keepsUntranslated)
        XCTAssertEqual(plan.decks[0].cards.map(\.translation), ["лестница", "гвоздь"])
        XCTAssertEqual(plan.decks[0].untranslated.map(\.word), ["hook"], "neither the corrected word nor the one taken out")
        let summary = try harness.library.importPlan(plan, destinationStackID: nil).get()
        XCTAssertEqual(summary.imported, 2)
        XCTAssertEqual(summary.skipped, 0)
        XCTAssertEqual(summary.waiting.values.first?.map(\.line.word), ["hook"])

        selection.way = .skip
        XCTAssertEqual(selection.chosen.decks[0].cards.map(\.word), ["ladder"])
        selection.putBack(Row(deck: 0, card: 1))
        XCTAssertEqual(selection.counts, [2])
    }

    func testOtherLanguagesTakeOnlyWhatThePhoneWrote() throws {
        var selection = try selection("nail\nbank\n")
        let nail = Row(deck: 0, card: 0, isAlone: true), bank = Row(deck: 0, card: 1, isAlone: true)
        selection.way = .phone
        selection.add([nail: translated("nail", "ноготь"), bank: translated("bank", "банк")])
        selection.correct(nail, to: translated("nail", "гвоздь"))
        selection.leaveOut(bank)
        selection.forgetTranslations()
        XCTAssertEqual(selection.missing(in: 0), [bank])
        selection.add([nail: translated("nail", "Nagel"), bank: translated("bank", "Bank")])
        XCTAssertEqual(selection.card(for: nail)?.translation, "гвоздь")
        XCTAssertEqual(selection.counts, [1], "still taken out")
    }

    /// Words alone that come twice, wait already or are in the stack are counted before as they are left out after.
    func testThePreviewCountsWhatTheImportWrites() throws {
        let stack = harness.makeStack(name: "Garage")
        harness.makeCard(word: "ladder", translation: "лестница", stack: stack)
        try harness.save()
        let waiting = [WaitingWord(line: TopicSetLine(word: "hook", translation: ""))]
        var selection = try selection("word,translation\nLadder,лестница\nsaw,пила\nsaw,Пила\nnail,\nNail,\nhook,\nladder,\nsaw,\nwrench,\n")
        selection.way = .ai
        let total = selection.counts.reduce(0, +)
        let repeats = harness.library.duplicates(in: selection.chosen, destinationStackID: stack.id) { _ in waiting }
        let summary = try harness.library.importPlan(selection.chosen, destinationStackID: stack.id) { _ in waiting }.get()
        XCTAssertEqual(summary.imported, 1)
        XCTAssertEqual(summary.waiting[stack.id]?.map(\.line.word), ["nail", "wrench"])
        XCTAssertEqual(total - repeats, 3)
        XCTAssertEqual(summary.skipped, repeats)
    }

    /// Another window made a stack of that name after the preview had opened.
    func testANewStackIsNeverAnOldOne() throws {
        var plan = try selection("saw,пила\n").chosen
        plan.newStackName = "Tools"
        let old = harness.makeStack(name: "Tools")
        try harness.save()
        let summary = try harness.library.importPlan(plan, destinationStackID: nil).get()
        XCTAssertEqual(summary.stacks, ["Tools 2"])
        XCTAssertTrue(old.cards.isEmpty)
    }

    // MARK: Files

    func testASignInTheFirstRowDoesNotHideTheDelimiter() {
        XCTAssertEqual(CSVParser.parse("5\" long;length").rows, [["5\" long", "length"]])
        XCTAssertEqual(CSVParser.detectDelimiter(in: "\"a;b;c\",d\n"), .comma)
        XCTAssertEqual(CSVParser.detectDelimiter(in: "\"big, red, round\" ; x\n"), .semicolon)
        XCTAssertEqual(CSVParser.detectDelimiter(in: "Hund\tdog, hound, pooch\n\nKatze\tcat\n"), .tab)
    }

    func testAnOrdinaryFileKeepsWhatOnlyLooksLikeHTML() throws {
        let cards = try selection("word,translation\nArray<String>,a type\n<div>,a block\n<b>bold</b>&nbsp;word,x < y\n").plan.decks[0].cards
        XCTAssertEqual(cards.map(\.word), ["Array<String>", "<div>", "bold word"])
        XCTAssertEqual(cards.map(\.translation), ["a type", "a block", "x < y"])
    }

    func testAFileWithTheHeaderOfAnki() throws {
        let text = "#separator:Semicolon\n#html:true\n#guid column:1\n#notetype column:2\n#deck column:3\n#tags column:6\n"
            + "x1;Basic;Tiere;<i>Hund</i>;dog;pets a1\nx2;Basic;Haus;Tisch;table;\n"
        let plan = try ImportExportService.parseCSV(data: Data(text.utf8), fileName: "notes.txt")
        XCTAssertEqual(plan.decks.map(\.name), ["Tiere", "Haus"])
        XCTAssertEqual(plan.decks.flatMap(\.cards).map(\.word), ["Hund", "Tisch"])
        XCTAssertEqual(plan.decks[0].cards[0].tags, ["pets", "a1"])
        XCTAssertEqual(plan.skippedRows, 0)
        let named = try ImportExportService.parseCSV(data: Data("#separator:tab\n#columns:Back\tFront\ndog\tHund\n".utf8), fileName: "n.txt")
        XCTAssertEqual(named.decks[0].cards.first?.word, "Hund")
    }

    /// Our own list for Anki comes back as it went; Anki has no spaces in a tag.
    func testTheListForAnkiComesBack() throws {
        let stack = harness.makeStack(name: "Tools")
        harness.makeCard(word: "<div>", translation: "a block", stack: stack, tags: ["phrasal verbs", "a\tb"])
        try harness.save()
        let plan = try ImportExportService.parseCSV(data: ImportExportService.exportAnkiText(stack: stack), fileName: "Tools.txt")
        XCTAssertEqual(plan.totalCards, 1)
        XCTAssertEqual(plan.skippedRows, 0)
        XCTAssertEqual(plan.decks[0].cards[0].word, "<div>")
        XCTAssertEqual(plan.decks[0].cards[0].tags, ["a_b", "phrasal_verbs"])
    }
}
