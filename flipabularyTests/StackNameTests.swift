import XCTest
@testable import flipabulary

/// The starting stack is stored as "My words" but shown in the app language ("Мои слова"), so a new, renamed,
/// merged or imported stack can never end up with the name the learner already sees on it.
@MainActor
final class StackNameTests: XCTestCase {
    private var harness: TestHarness!
    private var myWords: VocabularyStack!
    private var other: VocabularyStack!

    override func setUp() async throws {
        harness = try TestHarness()
        myWords = harness.makeStack()
        other = harness.makeStack(name: "Other", isDefault: false)
        try harness.save()
        L10n.language = .russian
    }

    override func tearDown() async throws {
        L10n.language = .english
        harness.finish()
    }

    func testTheShownStartingStackNameIsTaken() {
        XCTAssertEqual(myWords.displayName, "Мои слова")
        guard case .failure = harness.library.createStack(named: " мои слова ") else {
            return XCTFail("A second «Мои слова» must not be created")
        }
        guard case .failure = harness.library.renameStack(other, to: "Мои слова") else {
            return XCTFail("A stack must not be renamed to «Мои слова»")
        }
        guard case .failure = harness.library.mergeStacks([other.id, myWords.id], named: "Мои слова", deleteOriginals: false) else {
            return XCTFail("A merge must not be named «Мои слова»")
        }
    }

    func testImportNamedLikeTheShownStartingStackGoesIntoIt() throws {
        let plan = ImportPlan(
            format: .csv,
            sourceName: "Мои слова.csv",
            decks: [ImportedDeck(name: "Мои слова", cards: [
                ImportedCard(word: "hola", translation: "привет", example: nil, translatedExample: nil, phonetic: nil, partOfSpeech: nil, tags: [])
            ])],
            skippedRows: 0,
            usesDeckNames: true
        )
        guard case .success = harness.library.importPlan(plan, destinationStackID: nil) else {
            return XCTFail("Expected import success")
        }
        XCTAssertEqual(harness.library.stacks().count, 2, "no second «Мои слова»")
        XCTAssertEqual(myWords.cards.map(\.word), ["hola"])
    }
}
