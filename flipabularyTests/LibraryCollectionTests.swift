import XCTest
@testable import flipabulary

/// The Library: what is in the app, choosing, translating and saving.
@MainActor
final class LibraryCollectionTests: XCTestCase {
    private let russian = TopicLanguage(code: "ru")

    private func library(of harness: TestHarness) -> [(pair: CardDraft.Pair, stack: String)] {
        harness.library.cards().map { (CardDraft.Pair($0), $0.stack?.displayName ?? "") }
    }

    // MARK: The words in the app

    func testEveryCollectionIsWholeAndCanBeSaved() {
        XCTAssertEqual(Set(LibraryCatalog.words.keys), Set(LibraryCollection.allCases.map(\.rawValue)))
        var ids = Set<String>()
        for collection in LibraryCollection.allCases {
            let entries = collection.entries
            let count = switch collection { case .questions: 10; case .first, .spoken, .time, .verbs, .things, .adjectives: 30; default: collection.level == nil ? 20 : 30 }
            XCTAssertEqual(entries.count, count, collection.rawValue)
            XCTAssertEqual(Set(entries.map { SearchNormalizer.normalize($0.word) }).count, count, "a word twice in \(collection)")
            for entry in entries {
                XCTAssertTrue(ids.insert(entry.id).inserted, entry.id)
                var draft = CardDraft()
                (draft.word, draft.translation, draft.sourceExample) = (entry.word, entry.meaning, entry.example)
                XCTAssertTrue(draft.validateBasic(stackExists: true).isValid, entry.id)
                XCTAssertFalse(entry.example.isEmpty, entry.id)
            }
        }
    }

    /// A language is in the app as a whole or not at all.
    func testCheckedTranslationsAreComplete() {
        let ids = Set(LibraryCollection.allCases.flatMap(\.entries).map(\.id))
        for language in LibraryCatalog.languages {
            guard let translations = LibraryCatalog.translations(into: TopicLanguage(code: language.rawValue)) else { continue }
            XCTAssertEqual(Set(translations.keys), ids, language.rawValue)
            for (id, text) in translations {
                XCTAssertEqual(text, text.trimmingCharacters(in: .whitespacesAndNewlines), "\(language) \(id)")
                XCTAssertFalse(text.isEmpty, "\(language) \(id)")
            }
        }
    }

    /// Order of Andrew: no card of the Library has an empty field, in any language.
    func testEveryCardIsFilledCompletely() {
        for language in LibraryCatalog.languages {
            for collection in LibraryCollection.allCases {
                for line in LibraryDraft(collection, into: TopicLanguage(code: language.rawValue)).words.items.map(\.line) {
                    let fields = [line.word, line.translation, line.example, line.exampleTranslation, line.phonetic, line.partOfSpeech]
                    XCTAssertFalse(fields.contains(""), "\(language) \(collection) \(line.word)")
                    XCTAssertNotEqual(line.exampleTranslation, line.example, "\(language) \(line.word)")
                    XCTAssertTrue(line.draft.validateBasic(stackExists: true).isValid, "\(language) \(line.word)")
                }
            }
        }
    }

    // MARK: Choosing

    func testInEnglishEveryWordHasItsExplanation() {
        let draft = LibraryDraft(.cafe, into: LibraryCatalog.english)
        XCTAssertEqual(draft.missing, 0)
        XCTAssertEqual(draft.words.chosen.count, 20)
        XCTAssertEqual(draft.words.items[0].line.translation, LibraryCollection.cafe.entries[0].meaning)
    }

    func testSavedWordsAreShownAndNotTakenAgain() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let stack = harness.makeStack(name: "Mine"), draft = LibraryDraft(.cafe, into: LibraryCatalog.english)
        let first = draft.words.items[0].line, second = draft.words.items[1].line
        harness.makeCard(word: first.word.uppercased(), translation: first.translation, stack: stack)
        harness.makeCard(word: second.word, translation: "something else", stack: stack)
        try harness.save()
        draft.compare(with: library(of: harness))
        XCTAssertEqual(draft.words.items.prefix(3).map(\.state), [.saved, .otherMeaning, .new])
        XCTAssertEqual(draft.words.items.prefix(3).map(\.isChosen), [false, false, true])
        XCTAssertEqual(draft.homes[draft.words.items[0].id], "Mine")
        draft.toggle(draft.words.items[0].id)
        XCTAssertFalse(draft.words.items[0].isChosen, "it is there already")
        // The other meaning may be wanted, and the next look leaves the tick.
        draft.toggle(draft.words.items[1].id)
        draft.compare(with: library(of: harness))
        XCTAssertTrue(draft.words.items[1].isChosen)
        draft.chooseAll(false)
        XCTAssertTrue(draft.words.chosen.isEmpty)
        draft.chooseAll(true)
        XCTAssertEqual(draft.words.chosen.count, 19)
    }

    func testACorrectionIsSavedAndAWordLeftOutIsNot() throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        let draft = LibraryDraft(.questions, into: LibraryCatalog.english)
        var line = draft.words.items[0].line.draft
        line.translation = "my own words"
        draft.correct(draft.words.items[0].id, to: line)
        draft.correct(draft.words.items[1].id, to: nil)
        let saved = try harness.library.save(draft.words).get()
        XCTAssertEqual(saved.count, 9)
        XCTAssertTrue(saved.isNewStack)
        let stack = try XCTUnwrap(harness.library.stack(id: saved.stackID))
        XCTAssertEqual([stack.wordLanguageCode, stack.translationLanguageCode], ["en", "en"])
        XCTAssertTrue(stack.cards.contains { $0.word == line.word && $0.translation == "my own words" })
        XCTAssertFalse(stack.cards.contains { $0.word == draft.words.items[1].line.word })
        // And back again: nothing stays behind.
        let summary = ImportSummary(imported: 9, skipped: 0, stacks: [], stackIDs: [saved.stackID], cardIDs: Set(saved.cardIDs), newStackIDs: [saved.stackID])
        XCTAssertEqual(try harness.library.takeBack(summary).get(), 0)
        XCTAssertNil(harness.library.stack(id: saved.stackID))
    }

    // MARK: Translating

    private func wait(_ what: String, until isTrue: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(10)
        while !isTrue() {
            guard ContinuousClock.now < end else { return XCTFail(what) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// A language that will not be in the app.
    private let icelandic = TopicLanguage(code: "is")

    func testTheDeviceTranslatesWhatIsNotInTheApp() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: true)
        defer { PreviewTranslation.current = nil }
        let draft = LibraryDraft(.cafe, into: icelandic)
        XCTAssertEqual(draft.missing, 20)
        XCTAssertTrue(draft.words.chosen.isEmpty, "a word without a translation is no card")
        await draft.begin()
        XCTAssertEqual(draft.state, .needsLanguage, "the window of the system opens only when asked")
        // Written by hand: the translation leaves it alone.
        var line = draft.words.items[2].line.draft
        line.translation = "þjónn"
        draft.correct(draft.words.items[2].id, to: line)
        draft.translate()
        try await wait("translated") { draft.state == .ready }
        XCTAssertEqual(draft.missing, 0)
        XCTAssertEqual(draft.words.chosen.count, 20)
        XCTAssertEqual(draft.words.items[2].line.translation, "þjónn")
        XCTAssertTrue(draft.isTranslatedByDevice)
        XCTAssertTrue(draft.words.items.allSatisfy { !$0.line.exampleTranslation.isEmpty }, "the sentences too")
    }

    /// A second visit: what is saved is recognised when its translation comes.
    func testSavedWordsAreFoundAfterTheTranslation() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: false)
        defer { PreviewTranslation.current = nil }
        let harness = try TestHarness()
        defer { harness.finish() }
        let entries = LibraryCollection.cafe.entries
        harness.makeCard(word: entries[0].word, translation: "[\(entries[0].word)]", stack: harness.makeStack(name: "Mine"))
        try harness.save()
        let draft = LibraryDraft(.cafe, into: icelandic)
        draft.compare(with: library(of: harness))
        await draft.begin()
        try await wait("translated") { draft.state == .ready }
        XCTAssertEqual(draft.words.savedCount, 1)
        XCTAssertEqual(draft.words.chosen.count, 19)
    }

    func testWithoutTheLanguageEnglishIsStillThere() async {
        // Without a translator, as in the tests of the app.
        PreviewTranslation.current = nil
        let draft = LibraryDraft(.cafe, into: TopicLanguage(typed: "Klingon")!)
        await draft.begin()
        XCTAssertEqual(draft.state, .impossible)
        draft.explainInEnglish()
        XCTAssertEqual(draft.state, .ready)
        XCTAssertEqual(draft.words.chosen.count, 20)
        XCTAssertEqual(draft.words.request.translation, LibraryCatalog.english)
        XCTAssertFalse(draft.isTranslatedByDevice)
    }

    /// The words of the learner are not mixed up with the explanations.
    func testExplanationsInEnglishLeaveCorrectionsAlone() async {
        let draft = LibraryDraft(.cafe, into: TopicLanguage(typed: "Klingon")!)
        await draft.begin()
        var line = draft.words.items[3].line.draft
        (line.word, line.translation) = ("my word", "my translation")
        draft.correct(draft.words.items[3].id, to: line)
        XCTAssertEqual(draft.corrected, [draft.words.items[3].id])
        draft.explainInEnglish()
        XCTAssertEqual(draft.words.items[3].line.word, "my word")
        XCTAssertEqual(draft.words.items[3].line.translation, "my translation")
        XCTAssertEqual(draft.words.items[4].line.translation, LibraryCollection.cafe.entries[4].meaning)
        XCTAssertEqual(draft.words.chosen.count, 20)
    }

    /// The page comes back after an undo: the stack chosen before stays.
    func testTheStackIsSuggestedOnlyUntilOneIsChosen() {
        let draft = LibraryDraft(.cafe, into: LibraryCatalog.english), home = UUID(), chosen = UUID()
        draft.suggest(home)
        XCTAssertEqual(draft.words.stackID, home)
        draft.put(into: chosen)
        draft.suggest(home)
        XCTAssertEqual(draft.words.stackID, chosen)
        draft.put(into: nil)
        draft.suggest(home)
        XCTAssertNil(draft.words.stackID, "a new stack is a choice too")
    }

    func testCancelKeepsWhatIsThere() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: false)
        defer { PreviewTranslation.current = nil }
        let draft = LibraryDraft(.cafe, into: icelandic)
        draft.translate()
        draft.stop()
        XCTAssertNotEqual(draft.state, .translating)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(draft.state, .unfinished, "a late answer changes nothing")
        draft.translate()
        try await wait("translated") { draft.state == .ready }
    }
}
