import XCTest
import SwiftData
@testable import flipabulary

@MainActor
final class WindowTests: XCTestCase {
    private let suite = "window.tests.\(UUID().uuidString)"

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func makeServices() throws -> AppServices {
        let schema = FlipabularySchema.schema
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return AppServices(
            container: try ModelContainer(for: schema, configurations: [memory]),
            defaults: try XCTUnwrap(UserDefaults(suiteName: suite))
        )
    }

    func testWindowsShareTheLibraryButNotWhatTheyShow() throws {
        let services = try makeServices()
        let first = AppEnvironment(services: services)
        let second = AppEnvironment(services: services)
        services.windowDidOpen(first)
        services.windowDidOpen(second)
        let stack = try services.library.createStack(named: "Window").get()

        first.selectedStackID = stack.id
        first.filter = .difficult
        first.router.push(.settings)
        first.router.presentEditor(.new(stackID: stack.id))
        first.router.hasUnsavedText = true

        XCTAssertNotEqual(second.selectedStackID, stack.id)
        XCTAssertNotEqual(second.filter, .difficult)
        XCTAssertTrue(second.router.path.isEmpty)
        XCTAssertNil(second.router.editorTarget)
        XCTAssertFalse(second.router.hasUnsavedText)
        XCTAssertNotNil(second.library.stack(id: stack.id))
        XCTAssertEqual(AppEnvironment(services: services).selectedStackID, stack.id, "a new window starts with the last choice")
    }

    func testAReviewBelongsToTheWindowThatShowsIt() throws {
        let services = try makeServices()
        let first = AppEnvironment(services: services)
        let second = AppEnvironment(services: services)
        services.windowDidOpen(first)
        services.windowDidOpen(second)
        let stack = try services.library.createStack(named: "Window").get()
        let card = VocabularyCard(word: "word", translation: "translation", stack: stack)
        services.modelContext.insert(card)
        try services.modelContext.save()

        first.startReview(scopeID: stack.id)
        let shown = try XCTUnwrap(first.router.reviewLaunch?.id)
        XCTAssertNil(second.unfinishedReview(), "the other window does not offer to continue it")
        second.startReview(scopeID: stack.id)
        let own = try XCTUnwrap(second.router.reviewLaunch?.id)
        XCTAssertNotEqual(own, shown)
        XCTAssertEqual(services.review.session(id: shown)?.status, .active)

        first.router.reviewLaunch = nil
        XCTAssertEqual(first.unfinishedReview()?.id, shown, "after closing, the review can be continued")
    }

    func testAWindowLeavesAStackDeletedInAnotherOne() throws {
        let services = try makeServices()
        let window = AppEnvironment(services: services)
        let stack = try services.library.createStack(named: "Window").get()
        window.selectedStackID = stack.id
        XCTAssertNoThrow(try services.library.deleteStack(stack, mode: .deleteCards).get())
        window.dropMissingStack()
        XCTAssertEqual(window.selectedStackID, services.library.defaultStack()?.id)
    }

    func testEditsOfOneWordInTwoWindowsAreBothKept() {
        var opened = CardDraft()
        opened.word = "word"
        opened.translation = "old"
        opened.sourceExample = "example"
        opened.tagNames = ["old"]
        var saved = opened
        saved.translation = "new"
        saved.phonetic = "wɜːd"
        saved.tagNames = ["travel"]
        var typed = opened
        typed.tagNames = ["old", "work"]
        typed.sourceExample = "better example"

        let result = typed.rebased(from: opened, onto: saved)
        XCTAssertEqual(result.translation, "new")
        XCTAssertEqual(result.phonetic, "wɜːd")
        XCTAssertEqual(result.sourceExample, "better example")
        XCTAssertEqual(result.tagNames, ["travel", "work"], "a tag removed in one window stays removed")
    }

    func testAVoiceDoesNotGoToTheWordOfTheOtherWindow() {
        var opened = CardDraft()
        opened.word = "cat"
        opened.translation = "кошка"
        var saved = opened
        saved.word = "dog"
        saved.translation = "собака"
        var typed = opened
        typed.recording = Data("cat".utf8)
        XCTAssertNil(typed.rebased(from: opened, onto: saved).recording)
        saved.word = "Cat"
        XCTAssertEqual(typed.rebased(from: opened, onto: saved).recording, typed.recording, "still the same word")
        // Changed here as well: the voice belongs to the word that is on this screen.
        typed.word = "kitten"
        saved.word = "dog"
        XCTAssertEqual(typed.rebased(from: opened, onto: saved).recording, typed.recording)
    }

    /// Open screens rely on this to notice a word deleted in another window.
    func testDeletedWordIsReportedAtOnce() throws {
        let services = try makeServices()
        let card = VocabularyCard(word: "word", translation: "translation", stack: services.library.defaultStack())
        services.modelContext.insert(card)
        try services.modelContext.save()
        nonisolated(unsafe) let watched = card
        var isGone = false
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { isGone = isGone || watched.modelContext == nil }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        XCTAssertNoThrow(try services.library.deleteCard(card).get())
        XCTAssertTrue(isGone)
    }

    func testWhatsNewIsForLearnersWhoUpdatedAndOnlyOnce() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))

        XCTAssertFalse(WhatsNew.shouldShow(defaults: defaults), "a new learner sees the onboarding")
        defaults.set(true, forKey: OnboardingStore.completedKey)
        XCTAssertFalse(WhatsNew.shouldShow(defaults: defaults), "and not this screen on the second launch")

        defaults.removeObject(forKey: WhatsNew.seenKey)
        XCTAssertTrue(WhatsNew.shouldShow(defaults: defaults))
        WhatsNew.markSeen(defaults: defaults)
        XCTAssertFalse(WhatsNew.shouldShow(defaults: defaults))
    }
}
