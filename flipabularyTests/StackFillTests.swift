import SwiftData
import XCTest
@testable import flipabulary

/// The AI completes a whole stack, in parts, and nothing is written before the learner has looked.
@MainActor
final class StackFillTests: XCTestCase {
    private let suite = "StackFillTests"
    private var defaults: UserDefaults!
    private var harness: TestHarness!
    private let store = PreviewTopicStore()
    private let service = PreviewTopicSetService()
    private let file = URL.temporaryDirectory.appending(path: "stack-fills-test.json")

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        // The App Store has told the country before.
        defaults.set(true, forKey: "flipabulary.sets.offered.v1")
        try? FileManager.default.removeItem(at: file)
        harness = try TestHarness()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: file)
        harness.finish()
        harness = nil
    }

    private func makeFills() async throws -> StackFills {
        let sets = TopicSets(store: store, service: service, parent: PreviewParent(), defaults: defaults)
        sets.answer(.adult)
        sets.agree()
        await sets.refresh()
        return StackFills(sets: sets, file: file)
    }

    private func run(_ words: [String], isNew: Bool = false, parts: [StackFillPart] = [.example]) -> StackFillRun {
        StackFillRun(
            learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: parts,
            items: words.map { .init(id: UUID(), isNew: isNew, asked: TopicSetLine(word: $0, translation: isNew ? "" : "перевод")) }
        )
    }

    private func numbered(_ count: Int) -> [String] { (1...count).map { "word\($0)" } }

    private func wait(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), what)
    }

    private func stack(_ name: String = "Anki") throws -> VocabularyStack { try harness.library.createStack(named: name).get() }

    private func card(_ word: String, in stack: VocabularyStack, example: String = "", exampleTranslation: String = "") throws -> VocabularyCard {
        var draft = CardDraft()
        draft.stackID = stack.id
        draft.word = word
        draft.translation = "перевод"
        draft.sourceExample = example
        draft.translatedExample = exampleTranslation
        return try harness.library.saveCard(draft: draft, existing: nil).get()
    }

    // MARK: Parts

    func testAsksInPartsOfTwentyAndEndsWithEverything() async throws {
        store.isOwned = true
        let fills = try await makeFills(), stack = UUID()
        var ready: [UUID] = []
        fills.onReady = { ready.append($0) }
        fills.begin(run(numbered(45)), for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(service.filled.map(\.cards.count), [20, 20, 5])
        XCTAssertEqual(Set(service.filled.map(\.id)).count, 3)
        XCTAssertEqual(service.filled.first?.wanted, [.example, .exampleTranslation])
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 45)
        XCTAssertEqual(ready, [stack])
    }

    func testNewWordsComeAloneAndGetAllTexts() async throws {
        store.isOwned = true
        let fills = try await makeFills(), stack = UUID()
        var both = run(["nail", "bank"], isNew: true)
        both.items += run(["ladder"]).items
        fills.bring(both.items.prefix(2).map { WaitingWord(id: $0.id, line: $0.asked) }, to: stack)
        fills.begin(both, for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(service.filled.map(\.cards.count), [2, 1])
        XCTAssertEqual(service.filled.first?.wanted, CardText.allCases)
        XCTAssertEqual(fills.run(of: stack)?.items[1].meanings.count, 3)
        XCTAssertEqual(fills.run(of: stack)?.items[1].line.translation, "банк")
    }

    func testStopsWhenTheFreeCardsAreOverAndGoesOnWithTheSubscription() async throws {
        let fills = try await makeFills(), stack = UUID()
        fills.begin(run(numbered(34)), for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(fills.troubles[stack], .freeSetsOver)
        XCTAssertEqual(fills.run(of: stack)?.doneCount, 20)
        store.isOwned = true
        fills.goOn(stack)
        try await wait("the rest") { !fills.isWorking(stack) }
        XCTAssertNil(fills.troubles[stack])
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 34)
    }

    func testWithoutInternetTheSameQuestionIsAskedAgain() async throws {
        let fills = try await makeFills(), stack = UUID()
        service.error = .offline
        fills.begin(run(numbered(3)), for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(fills.troubles[stack], .offline)
        service.error = nil
        fills.goOn(stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(service.filled.count, 2)
        XCTAssertEqual(service.filled[0], service.filled[1])
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 3)
    }

    func testAnInterruptionByTheSystemIsNoTrouble() async throws {
        let fills = try await makeFills(), stack = UUID()
        service.holds = true
        fills.begin(run(numbered(3)), for: stack)
        try await wait("the question") { service.filled.count == 1 }
        fills.appWasLeft()
        service.error = .offline
        service.holds = false
        try await wait("the second try") { service.filled.count == 2 }
        service.error = nil
        try await wait("the end") { !fills.isWorking(stack) }
        // The second try may have met the same error: then it is a trouble like any other.
        if fills.troubles[stack] != nil {
            fills.goOn(stack)
            try await wait("the end") { !fills.isWorking(stack) }
        }
        XCTAssertEqual(service.filled[0].id, service.filled[1].id)
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 3)
    }

    func testStoppingKeepsWhatIsReadyAndDropsTheRest() async throws {
        store.isOwned = true
        let fills = try await makeFills(), stack = UUID()
        service.fills = { [service] card in
            // The second part does not come.
            service.holds = true
            return PreviewTopicSetService.sample(card)
        }
        fills.begin(run(numbered(30)), for: stack)
        try await wait("the second question") { service.filled.count == 2 }
        fills.leaveOutWaiting(stack)
        service.holds = false
        XCTAssertFalse(fills.isWorking(stack))
        try await wait("the question taken back") { service.dropped == [service.filled[1].id] }
        XCTAssertEqual(fills.run(of: stack)?.items.count, 20)
        XCTAssertEqual(fills.run(of: stack)?.waiting.count, 0)
    }

    /// An undo must not take the stack away from words that came from elsewhere.
    func testWordsOfOthersInAStackAreSeen() async throws {
        let fills = try await makeFills(), stack = UUID(), mine = WaitingWord(line: TopicSetLine(word: "nail", translation: ""))
        XCTAssertFalse(fills.holdsOthers(stack, besides: []))
        fills.keep([mine], for: stack)
        XCTAssertFalse(fills.holdsOthers(stack, besides: [mine.id]))
        XCTAssertTrue(fills.holdsOthers(stack, besides: []))
    }

    func testOutlivesARestart() async throws {
        let fills = try await makeFills(), stack = UUID()
        service.error = .offline
        fills.begin(run(numbered(3)), for: stack)
        fills.keep([WaitingWord(line: TopicSetLine(word: "nail", translation: "")), WaitingWord(line: TopicSetLine(word: "Nail", translation: ""))], for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        service.error = nil
        let restarted = try await makeFills()
        XCTAssertEqual(restarted.run(of: stack), fills.run(of: stack))
        XCTAssertEqual(restarted.words(of: stack).map(\.line.word), ["nail"])
        let other = UUID()
        restarted.stackIsGone(stack, movedTo: other)
        XCTAssertNil(restarted.run(of: stack))
        XCTAssertEqual(restarted.words(of: other).count, 1)
        // What was paid for goes with the cards.
        XCTAssertEqual(restarted.run(of: other)?.items.count, 3)
    }

    func testAnUnreadableFileIsPutAsideAndTwoAccentsAreTwoWords() async throws {
        let fills = try await makeFills(), stack = UUID()
        fills.keep(["si", "sí", "Si"].map { WaitingWord(line: TopicSetLine(word: $0, translation: "")) }, for: stack)
        XCTAssertEqual(fills.words(of: stack).map(\.line.word), ["si", "sí"])
        try Data("{broken".utf8).write(to: file)
        let restarted = try await makeFills()
        XCTAssertTrue(restarted.words(of: stack).isEmpty)
        restarted.keep([WaitingWord(line: TopicSetLine(word: "new", translation: ""))], for: stack)
        let aside = try FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil).filter { $0.lastPathComponent.contains("unreadable") }
        XCTAssertEqual(try aside.map { try Data(contentsOf: $0) }, [Data("{broken".utf8)])
        aside.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    func testWhatWasDeletedMeanwhileIsNotSent() async throws {
        store.isOwned = true
        let fills = try await makeFills(), stack = UUID(), asked = run(numbered(45))
        // Two of the second part, and a new word that waits no longer.
        let gone = Set(asked.items[20...21].map(\.id))
        fills.hasCard = { item, _ in !gone.contains(item.id) }
        var all = asked
        all.items += run(["nail"], isNew: true).items
        fills.begin(all, for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(service.filled.map(\.cards.count), [20, 20, 3])
        XCTAssertEqual(fills.run(of: stack)?.items.count, 43)

        // Nothing is left at all.
        let other = UUID()
        fills.hasCard = { _, _ in false }
        fills.begin(run(numbered(3)), for: other)
        try await wait("the end") { !fills.isWorking(other) }
        XCTAssertNil(fills.run(of: other))
        XCTAssertEqual(service.filled.count, 3)
    }

    func testAnswersSurviveAMergeInOtherLanguages() async throws {
        let fills = try await makeFills(), first = UUID(), second = UUID()
        var german = StackFillRun(learned: TopicLanguage(code: "de"), translation: TopicLanguage(code: "ru"), parts: [.example], items: run(["Boot", "Haus"]).items)
        german.items[0].state = .filled
        german.items[0].meanings = [TopicSetLine(word: "", translation: "", example: "Ein Boot.")]
        store.isOwned = true
        fills.begin(run(["saw"]), for: first)
        try await wait("the end") { !fills.isWorking(first) }
        service.error = .offline
        fills.begin(german, for: second)
        try await wait("no internet") { !fills.isWorking(second) }
        fills.stackIsGone(second, movedTo: first)
        XCTAssertEqual(fills.run(of: first)?.items.map(\.asked.word), ["saw", "Boot"], "the one that waits would be asked in English")
        XCTAssertEqual(fills.run(of: first)?.items.last, german.items[0], "with its example")
        XCTAssertNil(fills.run(of: second))
    }

    /// An import taken back while the AI is at its words.
    func testForgottenWordsLeaveTheRunToo() async throws {
        store.isOwned = true
        let fills = try await makeFills(), stack = UUID(), asked = run(["boat", "house"], isNew: true)
        fills.keep(asked.items.map { WaitingWord(id: $0.id, line: $0.asked) }, for: stack)
        let restore = fills.wayBack(for: [stack])
        fills.begin(asked, for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 2)
        fills.forgetWords([asked.items[0].id], of: stack)
        XCTAssertEqual(fills.run(of: stack)?.items.map(\.id), [asked.items[1].id])
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 1)
        fills.forgetWords(of: stack)
        XCTAssertNil(fills.run(of: stack))
        restore()
        XCTAssertEqual(fills.words(of: stack).count, 2)
    }

    func testWordsOfAStackThatIsGoneComeBackAtTheStart() async throws {
        let main = try stack("Main"), lost = UUID(), fills = try await makeFills()
        let word = WaitingWord(line: TopicSetLine(word: "boat", translation: ""))
        fills.keep([word], for: lost)
        fills.bringBackWords(from: [main.id], to: main.id)
        XCTAssertEqual(fills.words(of: main.id), [word])
        XCTAssertTrue(fills.words(of: lost).isEmpty)
    }

    func testTwoMeaningsOfOneWordSurviveAMerge() async throws {
        let fills = try await makeFills(), money = UUID(), river = UUID()
        fills.keep([WaitingWord(line: TopicSetLine(word: "bank", translation: "", example: "I went to the bank."))], for: money)
        fills.keep([WaitingWord(line: TopicSetLine(word: "bank", translation: "", example: "We sat on the bank."), tags: ["river"])], for: river)
        fills.stackIsGone(river, movedTo: money)
        XCTAssertEqual(fills.words(of: money).map(\.line.example), ["I went to the bank.", "We sat on the bank."])
    }

    func testCardsStayWhenTheirWordsCannotBeKept() throws {
        let stack = try stack()
        var item = StackFillRun.Item(id: UUID(), isNew: true, asked: TopicSetLine(word: "nail", translation: ""))
        item.state = .filled
        item.meanings = [TopicSetLine(word: "", translation: "гвоздь")]
        let run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.translation], items: [item])
        let result = try harness.library.write(run, into: stack).get()
        XCTAssertEqual(stack.cards.map(\.id), [item.id], "one number for the AI")
        guard case .failure = harness.library.takeBack(result, keep: { _ in false }) else { return XCTFail() }
        XCTAssertEqual(stack.cards.map(\.translation), ["гвоздь"])
        XCTAssertEqual(stack.wordLanguageCode, "en")
        XCTAssertEqual(try harness.library.takeBack(result).get().map(\.id), [item.id])
        XCTAssertTrue(stack.cards.isEmpty)
        // Once more with the same number.
        XCTAssertEqual(try harness.library.write(run, into: stack).get().created.count, 1)
    }

    func testASecondWindowDoesNotReplaceWhatIsThere() async throws {
        let fills = try await makeFills(), stack = UUID()
        fills.begin(run(numbered(3)), for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        fills.begin(run(numbered(1)), for: stack)
        XCTAssertEqual(fills.run(of: stack)?.items.count, 3)
    }

    func testANewCardThatWasChangedMeanwhileIsNotTakenBack() throws {
        let stack = try stack()
        var run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.translation], items: ["nail", "hook"].map {
            var item = StackFillRun.Item(id: UUID(), isNew: true, asked: TopicSetLine(word: $0, translation: ""))
            item.state = .filled
            item.meanings = [TopicSetLine(word: "", translation: "перевод " + $0)]
            return item
        })
        run.items[1].isChosen = true
        XCTAssertNil(stack.wordLanguageCode)
        let result = try harness.library.write(run, into: stack).get()
        XCTAssertEqual(stack.wordLanguageCode, "en")
        XCTAssertEqual(stack.translationLanguageCode, "ru")
        stack.cards.first { $0.word == "nail" }?.sourceExample = "My nail."
        XCTAssertEqual(try harness.library.takeBack(result).get().map(\.line.word), ["hook"])
        XCTAssertEqual(stack.cards.map(\.word), ["nail"])
    }

    // MARK: Writing

    func testAWordChangedIntoAnotherOneOfTheStackIsNotWrittenTwice() throws {
        let stack = try stack()
        let hook = try card("hook", in: stack), saw = try card("saw", in: stack)
        var run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example], items: [
            .init(id: hook.id, asked: TopicSetLine(CardDraft(card: hook)))
        ])
        run.items[0].state = .filled
        run.items[0].edited = TopicSetLine(word: "Saw", translation: saw.translation, example: "My saw.")
        XCTAssertEqual(try harness.library.write(run, into: stack).get().count, 0)
        XCTAssertEqual(hook.word, "hook")
    }

    /// Chosen in another window while the AI was working.
    func testNewerLanguagesOfTheStackStay() throws {
        let stack = try stack()
        let hook = try card("hook", in: stack)
        // Nothing was chosen when it began, and one of the two is by now.
        (stack.wordLanguageCode, stack.translationLanguageCode) = (nil, "uk")
        var early = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example], items: [
            .init(id: hook.id, asked: TopicSetLine(CardDraft(card: hook)))
        ], stackLanguages: [nil, nil])
        early.items[0].state = .filled
        early.items[0].meanings = [TopicSetLine(word: "", translation: "", example: "A hook.")]
        let written = try harness.library.write(early, into: stack).get()
        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(stack.translationLanguageCode, "uk")
        _ = try harness.library.takeBack(written).get()
        (stack.wordLanguageCode, stack.translationLanguageCode) = ("en", "de")
        var run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example], items: [
            .init(id: hook.id, asked: TopicSetLine(CardDraft(card: hook)))
        ], stackLanguages: ["en", "de"])
        run.items[0].state = .filled
        run.items[0].meanings = [TopicSetLine(word: "", translation: "", example: "A hook.", exampleTranslation: "Крюк.")]
        var other = run
        XCTAssertEqual(try harness.library.write(run, into: stack).get().count, 1)
        XCTAssertEqual(stack.translationLanguageCode, "ru")
        stack.translationLanguageCode = "fr"
        other.items[0].edited = TopicSetLine(word: "hook", translation: hook.translation, example: "Another hook.")
        hook.sourceExample = nil
        hook.translatedExample = nil
        XCTAssertEqual(try harness.library.write(other, into: stack).get().count, 1)
        XCTAssertEqual(stack.translationLanguageCode, "fr")
    }

    func testWritesOnlyEmptyFieldsAndTakesThemBack() throws {
        let stack = try stack()
        let empty = try card("ladder", in: stack), half = try card("saw", in: stack, example: "My saw."), full = try card("bolt", in: stack, example: "A", exampleTranslation: "Б")
        var run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example], items: [empty, half, full].map {
            .init(id: $0.id, asked: TopicSetLine(CardDraft(card: $0)))
        })
        XCTAssertTrue(run.take(run.items.map {
            FilledCard(id: $0.id, state: .filled, meanings: [TopicSetLine(word: "", translation: "", example: "New.", exampleTranslation: "Новый.")])
        }))
        let word = WaitingWord(line: TopicSetLine(word: "nail", translation: ""), tags: ["tools"])
        var new = StackFillRun.Item(id: word.id, isNew: true, tags: word.tags, asked: word.line)
        new.state = .filled
        new.meanings = [TopicSetLine(word: "", translation: "гвоздь", example: "A nail.", exampleTranslation: "Гвоздь.")]
        run.items.append(new)
        // Typed in the card while the AI was working.
        full.phonetic = "own"

        let result = try harness.library.write(run, into: stack).get()
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual([stack.wordLanguageCode, stack.translationLanguageCode], ["en", "ru"])
        XCTAssertEqual(empty.sourceExample, "New.")
        XCTAssertEqual(half.sourceExample, "My saw.")
        XCTAssertEqual(half.translatedExample, "Новый.")
        XCTAssertEqual(full.sourceExample, "A")
        XCTAssertEqual(full.phonetic, "own")
        let created = try XCTUnwrap(stack.cards.first { $0.word == "nail" })
        XCTAssertEqual(created.translation, "гвоздь")
        XCTAssertEqual(created.tags.map(\.name), ["tools"])

        // Changed by hand afterwards: it stays.
        half.translatedExample = "Моя пила."
        XCTAssertEqual(try harness.library.takeBack(result).get(), [word])
        XCTAssertNil(empty.sourceExample)
        XCTAssertEqual(half.translatedExample, "Моя пила.")
        XCTAssertEqual(stack.cards.count, 3)
        XCTAssertNil(stack.wordLanguageCode, "nobody had chosen the languages before")
        XCTAssertNil(stack.translationLanguageCode)
    }

    /// Marked as learned by hand, or put into a word set: no longer only the work of the AI.
    func testANewWordThatWasUsedStays() throws {
        let stack = try stack()
        var run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example], items: ["nail", "hook", "boat"].map {
            var item = StackFillRun.Item(id: UUID(), isNew: true, asked: TopicSetLine(word: $0, translation: ""))
            item.state = .filled
            item.meanings = [TopicSetLine(word: "", translation: "перевод \($0)")]
            return item
        })
        run.requestID = UUID()
        let result = try harness.library.write(run, into: stack).get()
        let nail = try XCTUnwrap(stack.cards.first { $0.word == "nail" }), hook = try XCTUnwrap(stack.cards.first { $0.word == "hook" })
        harness.clock.now += 60
        _ = try harness.library.setFullyLearned(cardID: nail.id, mastered: true).get()
        harness.preferences.preferences.widgetWordSets = [WidgetWordSet(name: "One", cardIDs: [hook.id])]
        XCTAssertEqual(try harness.library.takeBack(result).get().map(\.line.word), ["boat"])
        XCTAssertEqual(Set(stack.cards.map(\.word)), ["nail", "hook"])
    }

    func testAFileThatCannotBeMovedIsNotWrittenOver() async throws {
        let folder = URL.temporaryDirectory.appending(path: "stack-fills-locked"), locked = folder.appending(path: "fills.json")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: locked)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fills = StackFills(sets: TopicSets(store: store, service: service, parent: PreviewParent(), defaults: defaults), file: locked)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        let word = WaitingWord(line: TopicSetLine(word: "nail", translation: ""), tags: []), stack = UUID()
        XCTAssertEqual(fills.keep([word, word], for: stack).count, 1)
        XCTAssertEqual(fills.keep([word], for: stack).count, 0, "already there")
        XCTAssertTrue(fills.isUnsaved)
        XCTAssertEqual(try Data(contentsOf: locked), Data("broken".utf8))
        fills.saveAgain()
        XCTAssertFalse(fills.isUnsaved)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 2)
    }

    func testLanguagesChosenAfterTheAIStay() throws {
        let stack = try stack(), ladder = try card("ladder", in: stack)
        var run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example], items: [
            .init(id: ladder.id, asked: TopicSetLine(CardDraft(card: ladder)))
        ])
        XCTAssertTrue(run.take([FilledCard(id: ladder.id, state: .filled, meanings: [TopicSetLine(word: "", translation: "", example: "New.", exampleTranslation: "Новый.")])]))
        let result = try harness.library.write(run, into: stack).get()
        stack.translationLanguageCode = "uk"
        _ = try harness.library.takeBack(result).get()
        XCTAssertNil(ladder.sourceExample)
        XCTAssertEqual([stack.wordLanguageCode, stack.translationLanguageCode], ["en", "uk"])
    }

    func testACardThatBecameAnotherWordStaysAsItIs() throws {
        let stack = try stack(), card = try card("ladder", in: stack)
        var run = StackFillRun(learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example], items: [
            .init(id: card.id, asked: TopicSetLine(CardDraft(card: card)))
        ])
        _ = run.take([FilledCard(id: card.id, state: .filled, meanings: [TopicSetLine(word: "", translation: "", example: "A ladder.")])])
        card.word = "hammer"
        XCTAssertEqual(try harness.library.write(run, into: stack).get().count, 0)
        XCTAssertNil(card.sourceExample)
        card.word = "ladder"
        run.items[0].isChosen = false
        XCTAssertEqual(try harness.library.write(run, into: stack).get().count, 0)
    }

    func testMissingCountsEachCardOnce() throws {
        let stack = try stack()
        _ = try card("ladder", in: stack)
        _ = try card("bolt", in: stack, example: "A", exampleTranslation: "Б")
        let missing = StackFillMissing(stack.cards)
        XCTAssertEqual(missing.counts[.example], 1)
        XCTAssertEqual(missing.counts[.phonetic], 2)
        XCTAssertEqual(missing.count(lacking: [.example, .phonetic]), 2)
        XCTAssertEqual(missing.count(lacking: [.example]), 1)
        XCTAssertEqual(missing.count(lacking: []), 0)
    }

    // MARK: Import

    func testAnImportKeepsWordsWithoutATranslationOnlyWhenWanted() throws {
        let csv = "word,translation\nladder,лестница\nnail,\nNail,\nwrench,\n"
        var plan = try ImportExportService.parseCSV(data: Data(csv.utf8), fileName: "Tools.csv")
        XCTAssertEqual(plan.totalCards, 1)
        XCTAssertEqual(plan.untranslatedCount, 3)
        XCTAssertEqual(plan.skippedRows, 3)
        plan.newStackName = "Without"
        let without = try harness.library.importPlan(plan, destinationStackID: nil).get()
        XCTAssertEqual(without.skipped, 3)
        XCTAssertTrue(without.waiting.isEmpty)
        plan.newStackName = "With"
        plan.keepsUntranslated = true
        let with = try harness.library.importPlan(plan, destinationStackID: nil).get()
        XCTAssertEqual(with.imported, 1)
        XCTAssertEqual(with.skipped, 1)
        XCTAssertEqual(with.waiting.values.first?.map(\.line.word), ["nail", "wrench"])
        XCTAssertEqual(with.waiting.keys.first, harness.library.stack(named: "With")?.id)
    }

    func testAListOfWordsAloneMakesAStackThatWaits() throws {
        var plan = try ImportExportService.parseCSV(data: Data("nail\nwrench\npliers\n".utf8), fileName: "words.txt")
        XCTAssertEqual(plan.totalCards, 0)
        XCTAssertEqual(plan.untranslatedCount, 3)
        plan.keepsUntranslated = true
        let summary = try harness.library.importPlan(plan, destinationStackID: nil).get()
        XCTAssertEqual(summary.imported, 0)
        let stack = try XCTUnwrap(harness.library.stack(named: "words"))
        XCTAssertEqual(summary.waiting[stack.id]?.count, 3)
        XCTAssertTrue(stack.cards.isEmpty)
    }

    func testGoingOnAfterAStopAsksUnderTheSameNumber() async throws {
        let fills = try await makeFills(), stack = UUID()
        service.holds = true
        fills.begin(run(numbered(3)), for: stack)
        try await wait("the question") { service.filled.count == 1 }
        fills.stop(stack)
        service.holds = false
        try await wait("the question taken back") { service.dropped.count == 1 }
        XCTAssertEqual(fills.run(of: stack)?.waiting.count, 3)
        fills.goOn(stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertEqual(service.filled.map(\.id), Array(repeating: service.filled[0].id, count: 2))
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 3)
    }

    /// Counted, but not kept any longer: also after a restart nothing is counted again until the learner goes on.
    func testAnAnswerThatIsGoneIsNotAskedForAnewWithoutAWord() async throws {
        let fills = try await makeFills(), stack = UUID()
        service.error = .offline
        fills.begin(run(numbered(3)), for: stack)
        try await wait("the end") { !fills.isWorking(stack) }
        let number = service.filled[0].id
        service.error = nil
        service.forgotten = [number]
        for fills in [fills, try await makeFills()] {
            fills.goOn(stack)
            try await wait("the end") { !fills.isWorking(stack) }
            XCTAssertEqual(fills.troubles[stack], .gone)
            XCTAssertEqual(service.filled.last?.id, number)
        }
        fills.goOn(stack)
        try await wait("the end") { !fills.isWorking(stack) }
        XCTAssertNotEqual(service.filled.last?.id, number)
        XCTAssertEqual(fills.run(of: stack)?.ready.count, 3)
    }

    func testTellsHowManyTextsHadNoPlace() throws {
        let stack = try stack(), kept = try card("ladder", in: stack), other = try card("nail", in: stack), doomed = try card("boat", in: stack)
        var run = StackFillRun(
            learned: TopicLanguage(code: "en"), translation: TopicLanguage(code: "ru"), parts: [.example],
            items: [kept, other, doomed].map { .init(id: $0.id, asked: TopicSetLine(CardDraft(card: $0))) }
        )
        _ = run.take(run.items.map { FilledCard(id: $0.id, state: .filled, meanings: [TopicSetLine(word: "", translation: "", example: "A \($0.asked.word).")]) })
        other.word = "hammer"
        harness.library.deleteCards([doomed])
        try harness.save()
        let result = try harness.library.write(run, into: stack).get()
        XCTAssertEqual(result.cardIDs, [kept.id])
        XCTAssertEqual(result.leftOut, 2)
    }
}
