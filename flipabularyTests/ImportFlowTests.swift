import SwiftData
import XCTest
@testable import flipabulary

/// What follows an import: the words that wait, the result, and taking it back.
@MainActor
final class ImportFlowTests: XCTestCase {
    private struct SaveError: Error {}

    private let suite = "import.flow.tests.\(UUID().uuidString)"
    private var folder: URL!
    private var app: AppEnvironment!
    private var fills: StackFills!
    private var file: URL { folder.appending(path: "fills/waiting.json") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)), schema = FlipabularySchema.schema
        let sets = TopicSets(store: PreviewTopicStore(), service: PreviewTopicSetService(), parent: PreviewParent(), defaults: defaults)
        fills = StackFills(sets: sets, file: file)
        let services = AppServices(
            container: try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]),
            defaults: defaults, snapshotStore: WidgetSnapshotStore(fileURL: folder.appending(path: "widgets.json")),
            topicSets: sets, stackFills: fills
        )
        app = AppEnvironment(services: services)
        app.onboarding.isPresented = false
        services.windowDidOpen(app)
    }

    override func tearDown() async throws {
        await app.maintenance.waitForPublication()
        app = nil
        fills = nil
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    /// Two words with a translation, one without.
    private func importWords(into flow: ImportFlow) throws -> ImportSummary {
        var plan = try ImportExportService.parsePasted("cup\tчашка\nfork\tвилка\nnail", name: "Kitchen")
        plan.keepsUntranslated = true
        let summary = try app.library.importPlan(plan, destinationStackID: nil).get()
        flow.report(summary, in: app)
        return summary
    }

    func testAFailedUndoCanBeTriedAgain() throws {
        let flow = ImportFlow()
        flow.staysOnPage = true
        let stackID = try XCTUnwrap(try importWords(into: flow).waiting.keys.first)
        XCTAssertEqual(fills.words(of: stackID).count, 1)
        let undo = try XCTUnwrap(flow.undo)

        app.library.saveOverride = { throw SaveError() }
        undo()
        XCTAssertNotNil(flow.errorMessage)
        XCTAssertNil(flow.result, "nothing green after a failure")
        XCTAssertEqual(app.library.stack(named: "Kitchen")?.cards.count, 2)

        app.library.saveOverride = nil
        try XCTUnwrap(flow.undo)()
        XCTAssertNil(flow.errorMessage)
        XCTAssertNotNil(flow.result)
        XCTAssertNil(flow.undo)
        XCTAssertNil(app.library.stack(named: "Kitchen"))
        XCTAssertTrue(fills.words(of: stackID).isEmpty)
    }

    func testAFailedUndoStaysInTheMessage() throws {
        _ = try importWords(into: ImportFlow())
        app.library.saveOverride = { throw SaveError() }
        try XCTUnwrap(app.router.toast?.secondAction).perform()
        XCTAssertNotNil(app.library.stack(named: "Kitchen"))
        app.library.saveOverride = nil
        try XCTUnwrap(app.router.toast?.action).perform()
        XCTAssertNil(app.library.stack(named: "Kitchen"))
    }

    /// The words would come back at the next start: all or nothing, and it can be tried again.
    func testAnUndoThatCannotBeWrittenIsNotCalledDone() throws {
        let flow = ImportFlow()
        _ = try importWords(into: flow)
        XCTAssertNil(flow.undo, "the message has it")
        // From now on nothing can be written.
        let place = folder.appending(path: "fills")
        try? FileManager.default.removeItem(at: place)
        try Data().write(to: place)
        let stackID = try XCTUnwrap(app.library.stack(named: "Kitchen")?.id)
        try XCTUnwrap(app.router.toast?.secondAction).perform()
        XCTAssertNotNil(app.library.stack(named: "Kitchen"))
        XCTAssertEqual(fills.words(of: stackID).count, 1)
        try XCTUnwrap(app.router.toast?.action).perform()
        XCTAssertNotNil(app.library.stack(named: "Kitchen"), "nor at the second try")

        try FileManager.default.removeItem(at: place)
        try XCTUnwrap(app.router.toast?.action).perform()
        XCTAssertNil(app.library.stack(named: "Kitchen"))
        XCTAssertFalse(fills.isUnsaved)
        XCTAssertEqual(app.router.toast?.text, L10n.text("Everything is as it was."))
    }

    func testWordsThatCannotBeSavedCanBeTakenBackAsLongAsTheWarningStands() throws {
        let place = folder.appending(path: "fills")
        try? FileManager.default.removeItem(at: place)
        try Data().write(to: place)
        let flow = ImportFlow()
        _ = try importWords(into: flow)
        XCTAssertTrue(fills.isUnsaved)
        app.router.toast = nil
        // Another try to import does not take the way back away.
        flow.open(folder.appending(path: "nothing.csv"), format: .csv)
        XCTAssertNil(flow.undo, "a page would take it for the undo of the latest import")
        try XCTUnwrap(flow.undoOfUnsaved)()
        XCTAssertNil(app.library.stack(named: "Kitchen"))
        XCTAssertNil(flow.undoOfUnsaved)
    }

    /// Two imports, two ways back: each takes only its own words.
    func testTheUndoOfALaterImportLeavesTheEarlierOneAlone() throws {
        let place = folder.appending(path: "fills")
        try? FileManager.default.removeItem(at: place)
        try Data().write(to: place)
        let flow = ImportFlow()
        flow.staysOnPage = true
        _ = try importWords(into: flow)
        XCTAssertNotNil(flow.undo)
        XCTAssertNil(flow.undoOfUnsaved, "the page has it")
        flow.report(try app.library.importPlan(try ImportExportService.parsePasted("saw\tпила", name: "Tools"), destinationStackID: nil).get(), in: app)
        XCTAssertNotNil(flow.undoOfUnsaved)
        try XCTUnwrap(flow.undo)()
        XCTAssertNil(app.library.stack(named: "Tools"))
        XCTAssertEqual(app.library.stack(named: "Kitchen")?.cards.count, 2)
        try XCTUnwrap(flow.undo)()
        XCTAssertNil(app.library.stack(named: "Kitchen"))
        XCTAssertNil(flow.undo)
    }

    /// Not deleted as long as its waiting words would come back at the next start.
    func testAStackWhoseWordsCannotBeForgottenStays() throws {
        let stackID = try XCTUnwrap(try importWords(into: ImportFlow()).waiting.keys.first)
        let place = folder.appending(path: "fills"), stack = try XCTUnwrap(app.library.stack(id: stackID))
        try? FileManager.default.removeItem(at: place)
        try Data().write(to: place)
        guard case .failure = app.deleteStack(stack, mode: .deleteCards) else { return XCTFail("deleted") }
        XCTAssertEqual(stack.cards.count, 2)
        XCTAssertEqual(fills.words(of: stackID).count, 1)
        // Nor when they were given up on the page before.
        fills.forgetWords(of: stackID)
        guard case .failure = app.deleteStack(stack, mode: .deleteCards) else { return XCTFail("deleted") }
        try FileManager.default.removeItem(at: place)
        XCTAssertNoThrow(try app.deleteStack(stack, mode: .deleteCards).get())
        XCTAssertNil(app.library.stack(id: stackID))
        XCTAssertTrue(StackFills(sets: app.services.topicSets, file: file).words(of: stackID).isEmpty)
    }

    func testWordsThatCannotBeSavedKeepTheWarningAndCanBeTakenBack() throws {
        // A file where the folder should be: nothing can be written.
        let place = folder.appending(path: "fills")
        try? FileManager.default.removeItem(at: place)
        try Data().write(to: place)
        let flow = ImportFlow()
        flow.staysOnPage = true
        let summary = try importWords(into: flow)
        XCTAssertEqual(summary.waiting.values.first?.count, 1)
        XCTAssertTrue(fills.isUnsaved, "the page says it until it is saved")
        XCTAssertNil(flow.result)
        XCTAssertNotNil(flow.undo)
        fills.saveAgain()
        XCTAssertTrue(fills.isUnsaved)

        try FileManager.default.removeItem(at: place)
        fills.saveAgain()
        XCTAssertFalse(fills.isUnsaved)
        try XCTUnwrap(flow.undo)()
        XCTAssertNil(app.library.stack(named: "Kitchen"))
    }
}

/// The phone translates the words that came alone.
@MainActor
final class ImportTranslationTests: XCTestCase {
    override func tearDown() async throws { PreviewTranslation.current = nil }

    private func words(_ text: String = "ladder\nhammer\nnail", from: String? = "en", to: String? = "ru") throws -> ImportTranslation {
        var plan = try ImportExportService.parsePasted(text, name: "Tools")
        (plan.wordLanguageCode, plan.translationLanguageCode) = (from, to)
        return ImportTranslation(plan: plan)
    }

    private func finished(_ words: ImportTranslation) async throws {
        for _ in 0..<200 where words.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(words.isRunning)
    }

    private func translations(_ words: ImportTranslation) -> Set<String> { Set(words.selection.translated.values.map(\.translation)) }

    func testKnownLanguagesAreTranslatedAtOnce() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: false)
        let words = try words()
        await words.begin()
        try await finished(words)
        XCTAssertEqual(words.selection.way, .phone)
        XCTAssertEqual(translations(words), ["лестница", "молоток", "гвоздь"])
        XCTAssertEqual(words.selection.chosen.totalCards, 3)
    }

    func testNothingIsLoadedWithoutBeingAsked() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: true)
        let words = try words()
        await words.begin()
        XCTAssertTrue(words.isOffered)
        XCTAssertEqual(words.selection.way, .skip)
        XCTAssertFalse(words.isRunning)
        words.choose(.phone)
        try await finished(words)
        XCTAssertEqual(translations(words).count, 3)
    }

    func testUnknownLanguagesAreAskedFor() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: false)
        let words = try words(from: nil, to: nil)
        await words.begin()
        XCTAssertTrue(words.isOffered)
        words.choose(.phone)
        XCTAssertTrue(words.asksForLanguages)
        words.languagesClosed()
        XCTAssertEqual(words.selection.way, .skip, "closed without an answer")

        words.choose(.phone)
        words.answer(TopicLanguage(code: "en"), TopicLanguage(code: "ru"))
        words.languagesClosed()
        try await finished(words)
        XCTAssertEqual(words.pair?.target, "ru")
        XCTAssertEqual(translations(words).count, 3)
    }

    func testAnotherStackForgetsWhatThePhoneWroteAndKeepsTheRest() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: false)
        let words = try words()
        await words.begin()
        try await finished(words)
        let row = ImportSelection.Row(deck: 0, card: 0, isAlone: true)
        var card = try XCTUnwrap(words.selection.card(for: row))
        card.translation = "стремянка"
        words.selection.correct(row, to: card)

        words.changeStack(word: "en", translation: "de")
        XCTAssertTrue(words.isRunning)
        XCTAssertEqual(translations(words), ["стремянка"])
        try await finished(words)
        XCTAssertEqual(words.pair?.target, "de")
        XCTAssertEqual(words.selection.card(for: row)?.translation, "стремянка")
        XCTAssertEqual(translations(words).count, 3)

        words.changeStack(word: "en", translation: "en")
        await words.begin()
        XCTAssertFalse(words.isOffered, "one language is no pair")
    }

    func testWhatWasLeftOutByHandStaysOut() async throws {
        PreviewTranslation.current = PreviewTranslation(needsDownload: false)
        let words = try words()
        await words.begin()
        try await finished(words)
        words.choose(.skip)
        // The page appears again after the editor of a word.
        await words.begin()
        XCTAssertEqual(words.selection.way, .skip)
        XCTAssertEqual(words.selection.chosen.totalCards, 0)
    }
}
