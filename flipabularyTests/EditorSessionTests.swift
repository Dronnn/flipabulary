import XCTest
@testable import flipabulary

/// The word in an open editor: nothing typed gets lost, and nothing goes to another word.
@MainActor
final class EditorSessionTests: XCTestCase {
    private var harness: TestHarness!
    private var defaults: UserDefaults!
    private var stack: VocabularyStack!
    private let suite = "flipabulary.tests.editor"

    override func setUp() async throws {
        harness = try TestHarness()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        stack = harness.makeStack(name: "Animals")
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        harness.finish()
        harness = nil
        stack = nil
    }

    /// The app was closed and starts again.
    private var drafts: DraftStore { DraftStore(defaults: defaults) }

    private func open(_ target: EditorTarget, drafts: DraftStore) -> (EditorSession, EditorSession.Start?) {
        let session = EditorSession()
        return (session, session.load(target, selectedStackID: nil, library: harness.library, drafts: drafts))
    }

    func testTypedTextComesBackAfterTheAppWasClosed() throws {
        let card = harness.makeCard(word: "cat", translation: "кот", stack: stack)
        try harness.save()
        let store = drafts
        let (session, start) = open(.edit(card.id), drafts: store)
        XCTAssertEqual(start, .plain)
        XCTAssertFalse(session.hasTypedText)
        XCTAssertNil(session.load(.new(stackID: nil), selectedStackID: nil, library: harness.library, drafts: store), "only once")
        session.draft.sourceExample = "A cat."
        session.keepText(in: store)
        // Corrected on the watch or in another window meanwhile.
        card.translation = "кошка"
        try harness.save()

        let (again, secondStart) = open(.edit(card.id), drafts: drafts)
        XCTAssertEqual(secondStart, .textIsBack)
        XCTAssertEqual(again.draft.sourceExample, "A cat.")
        XCTAssertEqual(again.draft.translation, "кошка")
    }

    func testClosingWithoutTypedTextLeavesNothing() {
        let store = drafts
        let (session, _) = open(.new(stackID: stack.id), drafts: store)
        session.draft.word = "dog"
        session.keepText(in: store)
        session.discard()
        session.close(store)
        XCTAssertNil(drafts.latest)
        XCTAssertEqual(session.draft.stackID, stack.id)
    }

    /// Deleted in another window while text was typed: it can be saved as a new word, complete.
    func testTheTextOutlivesItsWord() throws {
        let card = harness.makeCard(word: "cat", translation: "кот", stack: stack)
        try harness.save()
        let store = drafts
        let (session, _) = open(.edit(card.id), drafts: store)
        session.draft.sourceExample = "A cat."
        XCTAssertNoThrow(try harness.library.deleteCard(card).get())
        session.forgetDeletedCard()
        XCTAssertNil(session.card)
        session.close(store)
        let left = try XCTUnwrap(drafts.latest)
        XCTAssertNil(left.cardID)
        XCTAssertEqual(left.draft.word, "cat")
        XCTAssertEqual(open(.edit(card.id), drafts: drafts).1, .wordIsGone)
    }

    func testATextOfTheAIGivesWayToOneWrittenByHandElsewhere() throws {
        let card = harness.makeCard(word: "cat", translation: "кот", stack: stack)
        try harness.save()
        let (session, _) = open(.edit(card.id), drafts: drafts)
        session.draft.sourceExample = "Written by the AI."
        session.draft.phonetic = "kæt"
        card.sourceExample = "My cat."
        try harness.save()
        session.takeChangesFromOtherWindows { $0 == .example || $0 == .phonetic }
        XCTAssertEqual(session.draft.sourceExample, "My cat.")
        XCTAssertEqual(session.draft.phonetic, "kæt")
    }

    func testATextOfTheAIDoesNotGoToAnotherWord() throws {
        let card = harness.makeCard(word: "bank", translation: "банк", stack: stack)
        try harness.save()
        let (session, _) = open(.edit(card.id), drafts: drafts)
        session.draft.sourceExample = "I went to the bank."
        session.draft.phonetic = "bæŋk"
        session.draft.tagNames = ["money"]
        (card.word, card.translation) = ("river", "река")
        try harness.save()
        session.takeChangesFromOtherWindows { $0 == .example || $0 == .phonetic }
        XCTAssertEqual(session.draft.word, "river")
        XCTAssertEqual(session.draft.sourceExample, "")
        XCTAssertEqual(session.draft.phonetic, "")
        XCTAssertEqual(session.draft.tagNames, ["money"])
    }

    /// "Add another" keeps the tags; when the next word is there already, they go to it with the rest.
    func testTwoWindowsNeverMixTwoWords() throws {
        let card = harness.makeCard(word: "cat", translation: "кот", stack: stack)
        try harness.save()
        let store = drafts, (session, _) = open(.edit(card.id), drafts: store)
        session.draft.translation = "кошка"
        session.keepText(in: store)
        card.word = "dog"
        card.translation = "собака"
        try harness.save()

        // Closed by iOS and opened again: the text waits as a new word.
        let later = drafts, (reopened, start) = open(.edit(card.id), drafts: later)
        XCTAssertEqual(start, .plain)
        XCTAssertEqual([reopened.draft.word, reopened.draft.translation], ["dog", "собака"])
        XCTAssertNil(try XCTUnwrap(later.latest).cardID)
        XCTAssertEqual(later.latest?.draft.translation, "кошка")

        // Still open: it is saved beside the other one.
        session.takeChangesFromOtherWindows { _ in false }
        XCTAssertNil(session.card)
        XCTAssertEqual([session.draft.word, session.draft.translation], ["cat", "кошка"])
        _ = try harness.library.saveCard(draft: session.draft, existing: session.card, newID: session.draftID).get()
        XCTAssertEqual(Set(stack.cards.map(\.word)), ["cat", "dog"])
    }

    /// Each window changed one half: both words stay as they were written.
    func testHalvesOfTwoWindowsAreNotPutTogether() throws {
        let card = harness.makeCard(word: "cat", translation: "кот", stack: stack)
        try harness.save()
        let (session, _) = open(.edit(card.id), drafts: drafts), (same, _) = open(.edit(card.id), drafts: drafts)
        session.draft.translation = "кошка"
        same.draft.translation = "котик"
        card.word = "dog"
        try harness.save()
        session.takeChangesFromOtherWindows { _ in false }
        XCTAssertNil(session.card)
        XCTAssertEqual([session.draft.word, session.draft.translation], ["cat", "кошка"])

        // Both made another word of it: neither replaces the other.
        let (other, _) = open(.edit(card.id), drafts: drafts)
        (other.draft.word, other.draft.translation) = ("house", "дом")
        (card.word, card.translation) = ("bird", "птица")
        other.takeChangesFromOtherWindows { _ in false }
        XCTAssertNil(other.card)
        XCTAssertEqual([other.draft.word, other.draft.translation], ["house", "дом"])

        // An accent makes another word too.
        let (accent, _) = open(.edit(card.id), drafts: drafts)
        (accent.draft.word, accent.draft.translation) = ("sí", "да")
        (card.word, card.translation) = ("si", "если")
        accent.takeChangesFromOtherWindows { _ in false }
        XCTAssertNil(accent.card)

        // The same half in both: the one saved last counts, no second card.
        card.word = "cat"
        card.translation = "кошечка"
        same.takeChangesFromOtherWindows { _ in false }
        XCTAssertNotNil(same.card)
        XCTAssertEqual(same.draft.translation, "котик")
    }

    func testAWordChangedElsewhereIsNotDeleted() throws {
        let card = harness.makeCard(word: "cat", translation: "кот", stack: stack)
        try harness.save()
        for (word, translation) in [("dog", "собака"), ("Cat", "кот"), ("cät", "кот")] {
            (card.word, card.translation) = (word, translation)
            guard case .failure = harness.library.deleteCard(card, shown: ("cat", "кот")) else { return XCTFail("another word was deleted") }
        }
        XCTAssertEqual(stack.cards.count, 1)
        XCTAssertNoThrow(try harness.library.deleteCard(card, shown: (card.word, card.translation)).get())
        XCTAssertTrue(stack.cards.isEmpty)
    }

    func testGoingOnWithTheWordThatIsThere() throws {
        let dog = harness.makeCard(word: "dog", translation: "собака", stack: stack, tags: ["pets"])
        dog.phonetic = "dɒɡ"
        try harness.save()
        let (session, _) = open(.new(stackID: stack.id), drafts: drafts)
        session.draft.tagNames = ["lesson 2"]
        session.beginNext(drafts)
        XCTAssertFalse(session.hasTypedText)
        XCTAssertEqual(session.draft.tagNames, ["lesson 2"])
        session.draft.word = "dog"
        session.draft.translation = "собака"
        session.draft.phonetic = "dog"
        session.draft.sourceExample = "A dog."
        XCTAssertEqual(session.goOn(with: dog), ["dog"], "the transcription has no place")
        XCTAssertEqual(session.draft.phonetic, "dɒɡ")
        XCTAssertEqual(session.draft.sourceExample, "A dog.")
        XCTAssertEqual(Set(session.draft.tagNames), ["pets", "lesson 2"])
    }

    /// The AI counts a card by its number: a new word is saved under the one it was filled in with.
    func testANewWordKeepsItsNumberAndTheNextOneGetsAnother() throws {
        let store = drafts, (session, _) = open(.new(stackID: stack.id), drafts: store), number = session.draftID
        session.draft.word = "dog"
        session.draft.translation = "собака"
        session.keepText(in: store)
        let card = try harness.library.saveCard(draft: session.draft, existing: nil, newID: number).get()
        XCTAssertEqual(card.id, number)
        session.wasSaved(as: card)
        session.beginNext(store)
        XCTAssertNotEqual(session.draftID, number)
        XCTAssertNil(drafts.latest, "the saved text does not come back")

        // A text that was left behind under the number of a word that is there.
        session.draft.word = "horse"
        session.draft.translation = "лошадь"
        XCTAssertNotEqual(try harness.library.saveCard(draft: session.draft, existing: nil, newID: number).get().id, number)
    }
}
