import XCTest
import SwiftData
@testable import flipabulary

@MainActor
final class ReviewEntryTests: XCTestCase {
    private let suite = "review.entry.tests.\(UUID().uuidString)"

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func makeEnvironment() throws -> (AppServices, AppEnvironment) {
        let schema = FlipabularySchema.schema
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let services = AppServices(
            container: try ModelContainer(for: schema, configurations: [memory]),
            defaults: try XCTUnwrap(UserDefaults(suiteName: suite))
        )
        let app = AppEnvironment(services: services)
        // These learners have the onboarding behind them.
        app.onboarding.isPresented = false
        services.windowDidOpen(app)
        return (services, app)
    }

    func testToastWithSecondTextStaysLongerAndKeepsBothTexts() {
        let short = ToastMessage(text: "Saved")
        XCTAssertNil(short.secondText)
        XCTAssertEqual(short.duration, 3)

        let long = ToastMessage(text: "First", secondText: "Second")
        XCTAssertEqual(long.secondText, "Second")
        XCTAssertEqual(long.duration, 8)
    }

    func testEmptyReviewWithNextDateShowsThePauseExplanation() throws {
        let (services, app) = try makeEnvironment()
        let stack = try services.library.createStack(named: "Future").get()
        stack.newCardsPerDay = 0
        let card = VocabularyCard(word: "later", translation: "позже", stack: stack)
        services.modelContext.insert(card)
        card.learningState?.lifecycle = .learning
        card.learningState?.repeatCount = 1
        card.learningState?.lastGradedAt = Date()
        card.learningState?.nextDueAt = Date().addingTimeInterval(3_600)
        try services.modelContext.save()
        services.maintenance.refresh()

        app.startReview(scopeID: stack.id)

        let toast = try XCTUnwrap(app.router.toast)
        XCTAssertTrue(toast.text.hasPrefix("All caught up. Next review"), toast.text)
        XCTAssertEqual(
            toast.secondText,
            "This pause is on purpose: right after an answer the word is still fresh in your memory. Recalling it later works better."
        )
        XCTAssertEqual(toast.duration, 8)
    }

    func testALinkToADeletedStackStartsNoReviewOfOtherWords() async throws {
        let (services, app) = try makeEnvironment()
        let stack = try services.library.createStack(named: "Kept").get()
        services.modelContext.insert(VocabularyCard(word: "one", translation: "один", stack: stack))
        try services.modelContext.save()
        services.maintenance.refresh()
        app.selectedStackID = stack.id

        await app.handle(destination: .review(stackID: UUID()))

        XCTAssertNil(app.router.reviewLaunch)
        XCTAssertNil(app.selectedStackID)
        XCTAssertEqual(app.router.toast?.text, "That stack is no longer available. Showing all stacks.")

        await app.handle(destination: .review(stackID: stack.id))
        XCTAssertNotNil(app.router.reviewLaunch)
    }

    func testALinkWaitsForTheOnboarding() async throws {
        let (services, app) = try makeEnvironment()
        let stack = try services.library.createStack(named: "Kept").get()
        let card = VocabularyCard(word: "one", translation: "один", stack: stack)
        services.modelContext.insert(card)
        try services.modelContext.save()
        app.onboarding.isPresented = true
        await app.handle(destination: .card(id: card.id))
        XCTAssertNil(app.router.editorTarget)
        app.onboarding.isPresented = false
        app.onboardingDidClose()
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertNotNil(app.router.editorTarget)
    }

    func testSingleWordReviewStartsFromTheChosenWord() throws {
        let (services, app) = try makeEnvironment()
        let stack = try services.library.createStack(named: "One word").get()
        let card = VocabularyCard(word: "one", translation: "один", stack: stack)
        services.modelContext.insert(card)
        try services.modelContext.save()
        services.maintenance.refresh()

        app.startReview(scopeID: nil, singleCardID: card.id)

        let id = try XCTUnwrap(app.router.reviewLaunch?.id)
        let session = try XCTUnwrap(services.review.session(id: id))
        XCTAssertEqual(session.singleCardID, card.id)
        XCTAssertEqual(services.review.currentCard(for: session)?.id, card.id)
    }
}
