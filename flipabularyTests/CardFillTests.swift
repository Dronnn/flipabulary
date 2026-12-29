import XCTest
@testable import flipabulary

/// The AI fills in what is empty in one card.
@MainActor
final class CardFillTests: XCTestCase {
    private let suite = "CardFillTests"
    private var defaults: UserDefaults!
    private let store = PreviewTopicStore()
    private let service = PreviewTopicSetService()

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        // The App Store has told the country before.
        defaults.set(true, forKey: "flipabulary.sets.offered.v1")
    }

    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func sets(open: Bool = true) -> TopicSets {
        let sets = TopicSets(store: store, service: service, parent: PreviewParent(), defaults: defaults)
        if open {
            sets.answer(.adult)
            sets.agree()
        }
        return sets
    }

    private func draft(_ word: String, _ change: (inout CardDraft) -> Void = { _ in }) -> CardDraft {
        var draft = CardDraft()
        draft.word = word
        change(&draft)
        return draft
    }

    private let line = TopicSetLine(word: "", translation: "маяк", example: "A lighthouse.", exampleTranslation: "Маяк.", phonetic: "x", partOfSpeech: "noun")
    private let languages = (learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"))

    private func run(_ fill: CardFill, _ draft: CardDraft, _ sets: TopicSets, cardID: UUID = UUID()) async throws -> (filled: CardFilling?, isUsedUp: Bool) {
        var result: (CardFilling?, Bool) = (nil, false)
        fill.start(draft, cardID: cardID, languages: languages, sets: sets) { filling in
            result.0 = filling
            fill.show(filling)
        } onUsedUp: { result.1 = true }
        try await wait("an answer") { fill.state != .working }
        return result
    }

    private func wait(_ what: String, until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            guard ContinuousClock.now < end else { return XCTFail(what) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: What is written

    /// Under another word the meanings of the old one are not offered; with the old word they are back.
    func testAnAnswerBelongsToItsWord() {
        var draft = CardDraft()
        draft.word = "bank"
        var filling = CardFilling(asked: draft, meanings: [TopicSetLine(word: "", translation: "банк"), TopicSetLine(word: "", translation: "берег")])
        filling.choose(0, in: &draft)
        let fill = CardFill()
        fill.show(filling)
        XCTAssertNotNil(fill.filling(of: draft))
        draft.word = "bench"
        XCTAssertNil(fill.filling(of: draft))
        XCTAssertEqual(fill.state(for: draft), .idle)
        draft.word = "bank "
        XCTAssertNotNil(fill.filling(of: draft))
    }

    func testOnlyEmptyTextsAreWrittenAndUndoTakesOnlyThem() {
        var card = draft("lighthouse") { $0.phonetic = "mine" }
        var filling = CardFilling(asked: card, meanings: [line])
        filling.choose(0, in: &card)
        XCTAssertEqual(card.word, "lighthouse")
        XCTAssertEqual([card.translation, card.sourceExample, card.translatedExample, card.phonetic], ["маяк", "A lighthouse.", "Маяк.", "mine"])
        XCTAssertTrue(filling.isWritten(.translation, in: card))
        XCTAssertFalse(filling.isWritten(.phonetic, in: card))
        card.translation = "маячок"
        XCTAssertFalse(filling.isWritten(.translation, in: card), "changed by hand, it is the learner's")
        filling.undo(in: &card)
        XCTAssertEqual([card.translation, card.sourceExample, card.translatedExample, card.phonetic], ["маячок", "", "", "mine"])
    }

    func testAnotherMeaningChangesOnlyTheTextsOfTheAI() {
        var card = draft("bank")
        var filling = CardFilling(asked: card, meanings: [line, TopicSetLine(word: "", translation: "берег", example: "River bank.")])
        filling.choose(0, in: &card)
        card.sourceExample = "My own bank."
        filling.choose(1, in: &card)
        XCTAssertEqual(card.translation, "берег")
        XCTAssertEqual(card.sourceExample, "My own bank.")
        XCTAssertEqual(card.translatedExample, "", "the old translation belongs to the old sentence")
        XCTAssertEqual(filling.chosen, 1)
        filling.choose(7, in: &card)
        XCTAssertEqual(filling.chosen, 1)
    }

    func testAnExampleTypedDuringTheRunGetsNoForeignTranslation() {
        let asked = draft("lighthouse")
        var card = asked
        card.sourceExample = "I like it."
        var filling = CardFilling(asked: asked, meanings: [line])
        filling.choose(0, in: &card)
        XCTAssertEqual([card.sourceExample, card.translatedExample, card.translation], ["I like it.", "", "маяк"])
        // An example that was there from the start was sent, its translation fits.
        let known = draft("lighthouse") { $0.sourceExample = "I like it." }
        card = known
        filling = CardFilling(asked: known, meanings: [line])
        filling.choose(0, in: &card)
        XCTAssertEqual(card.translatedExample, "Маяк.")
    }

    func testTheRowIsThereOnlyWhenSomethingIsMissing() {
        XCTAssertFalse(CardFillRow.isNeeded(.idle, draft: draft("")))
        XCTAssertTrue(CardFillRow.isNeeded(.idle, draft: draft("word")))
        let full = draft("word") {
            $0.translation = "a"
            $0.sourceExample = "b"
            $0.translatedExample = "c"
        }
        XCTAssertFalse(CardFillRow.isNeeded(.idle, draft: full))
        XCTAssertFalse(CardFillRow.isNeeded(.filled(CardFilling(asked: full, meanings: [line])), draft: full), "nothing of the AI is left")
    }

    // MARK: Asking

    func testOneCardIsCountedAndOnlyWhatIsMissingIsAskedFor() async throws {
        let sets = sets(), fill = CardFill()
        let result = try await run(fill, draft("lighthouse") { $0.translation = "маяк" }, sets)
        XCTAssertEqual(result.filled?.meanings.first?.translation, "")
        XCTAssertEqual(sets.cardsLeft, 19)
        XCTAssertNil(sets.left, "sets are counted apart")
        XCTAssertEqual(service.filled.first?.wanted, [.example, .exampleTranslation, .phonetic, .partOfSpeech])
    }

    func testMisspeltAndUnknownWordsAreNotCounted() async throws {
        let sets = sets(), fill = CardFill()
        _ = try await run(fill, draft("ligthouse"), sets)
        XCTAssertEqual(fill.state, .misspelt("lighthouse"))
        fill.questionChanged()
        XCTAssertEqual(fill.state, .idle)
        _ = try await run(fill, draft("zzz"), sets)
        XCTAssertEqual(fill.state, .unknown)
        XCTAssertEqual(sets.cardsLeft, 20)
    }

    func testALostAnswerIsAskedForUnderTheSameNumbers() async throws {
        let sets = sets(), fill = CardFill(), id = UUID()
        service.error = .offline
        _ = try await run(fill, draft("lighthouse"), sets, cardID: id)
        XCTAssertEqual(fill.state, .trouble(.offline))
        service.error = nil
        _ = try await run(fill, draft("lighthouse"), sets, cardID: id)
        XCTAssertEqual(service.filled[0], service.filled[1])
        // Another text is another question, for the same card.
        service.error = .offline
        _ = try await run(fill, draft("lighthouse"), sets, cardID: id)
        _ = try await run(fill, draft("lighthouse") { $0.translation = "маяк" }, sets, cardID: id)
        XCTAssertNotEqual(service.filled[2].id, service.filled[3].id)
        XCTAssertEqual(service.filled[2].cards[0].id, id)
        XCTAssertEqual(service.filled[3].cards[0].id, id)
    }

    func testAnotherWordDuringTheRunDropsTheAnswer() async throws {
        let sets = sets(), fill = CardFill()
        service.holds = true
        var isFilled = false
        fill.start(draft("lighthouse"), cardID: UUID(), languages: languages, sets: sets) { _ in isFilled = true } onUsedUp: {}
        try await wait("the question") { !service.filled.isEmpty }
        fill.questionChanged()
        XCTAssertEqual(fill.state, .idle)
        try await wait("the service is told") { service.dropped == [service.filled[0].id] }
        service.holds = false
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertFalse(isFilled)
    }

    func testTheFreeCardsEndThenTheSubscription() async throws {
        let sets = sets(), fill = CardFill()
        service.usedCards = 19
        _ = try await run(fill, draft("one"), sets)
        XCTAssertTrue(sets.areCardsUsedUp)
        fill.reset()
        let result = try await run(fill, draft("two"), sets)
        XCTAssertTrue(result.isUsedUp)
        store.isOwned = true
        await sets.refresh()
        XCTAssertFalse(sets.areCardsUsedUp)
        _ = try await run(fill, draft("two"), sets)
        XCTAssertEqual(sets.cardsLeft, 499)
    }

    func testNothingIsSentWithoutConsent() async throws {
        let fill = CardFill()
        _ = try await run(fill, draft("lighthouse"), sets(open: false))
        XCTAssertTrue(service.filled.isEmpty)
        XCTAssertEqual(fill.state, .trouble(.unavailable))
    }

    /// The names of the texts are part of the contract with the service.
    func testACardAsItIsSent() throws {
        let id = UUID()
        let data = try JSONEncoder().encode(CardFillRequest.Card(id: id, line: line))
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: data), [
            "id": id.uuidString, "word": "", "translation": "маяк", "example": "A lighthouse.", "exampleTranslation": "Маяк.", "phonetic": "x", "partOfSpeech": "noun"
        ])
        let answer = #"{"cards":[{"id":"\#(id.uuidString.lowercased())","state":"misspelt","suggestion":"a","meanings":[]}],"left":3,"cardsLeft":20}"#
        XCTAssertEqual(
            try JSONDecoder().decode(CardFillAnswer.self, from: Data(answer.utf8)),
            CardFillAnswer(cards: [FilledCard(id: id, state: .misspelt, suggestion: "a")], cardsLeft: 20)
        )
    }

    /// Closed or another word while the answer was coming: when it was ready already, the same question brings it.
    func testGivenUpAndAskedAgainKeepsTheNumber() async throws {
        let sets = sets(), fill = CardFill(), id = UUID()
        service.holds = true
        fill.start(draft("lighthouse"), cardID: id, languages: languages, sets: sets) { _ in } onUsedUp: {}
        try await wait("the question") { service.filled.count == 1 }
        fill.reset()
        service.holds = false
        _ = try await run(fill, draft("lighthouse"), sets, cardID: id)
        XCTAssertEqual(service.filled[1].id, service.filled[0].id)
        _ = try await run(fill, draft("tower"), sets, cardID: id)
        XCTAssertNotEqual(service.filled[2].id, service.filled[0].id)
    }

    func testAnAnswerThatIsNoLongerKeptIsAskedForAnewOnlyByTheLearner() async throws {
        let sets = sets(), fill = CardFill(), id = UUID()
        service.error = .offline
        _ = try await run(fill, draft("lighthouse"), sets, cardID: id)
        service.error = nil
        service.forgotten = [service.filled[0].id]
        _ = try await run(fill, draft("lighthouse"), sets, cardID: id)
        XCTAssertEqual(fill.state, .trouble(.gone))
        let filled = try await run(fill, draft("lighthouse"), sets, cardID: id).filled
        XCTAssertNotNil(filled)
        XCTAssertEqual(service.filled.count, 3)
        XCTAssertNotEqual(service.filled[2].id, service.filled[0].id)
    }
}
