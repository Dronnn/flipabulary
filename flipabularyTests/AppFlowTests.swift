import SwiftData
import XCTest
@testable import flipabulary

/// What the app decides between its screens: links, notifications, requests, leaving and coming back.
@MainActor
final class AppFlowTests: XCTestCase {
    /// Keeps the text of a reminder, which is fixed when it is scheduled.
    private final class Notifications: NotificationCenterAdapter {
        var requests: [String: ReminderRequest] = [:]
        var titles: [String: String] = [:]

        func requestAuthorization() async -> Bool { true }
        func authorizationState() async -> ReminderAuthorization { .authorized }
        func add(_ request: ReminderRequest) async throws {
            requests[request.identifier] = request
            titles[request.identifier] = UserNotificationCenterAdapter.content(for: request).title
        }
        func pendingFeatureRequests() async -> [String] { Array(requests.keys) }
        func deliveredFeatureRequests() async -> [String] { [] }
        func removePending(identifiers: [String]) async {
            for id in identifiers { requests[id] = nil; titles[id] = nil }
        }
        func removeDelivered(identifiers: [String]) async {}
        var fireDates: [Date] { requests.values.map(\.fireDate).sorted() }
    }

    /// The App Store may take its time to say whether something was bought.
    private final class Purchases: SupportPurchasing {
        var hasBought = false
        var isSlow = false
        private var waiting: CheckedContinuation<Void, Never>?
        var isAsked: Bool { waiting != nil }

        func answer() {
            waiting?.resume()
            waiting = nil
        }

        func hasPaid() async -> Bool {
            if isSlow { await withCheckedContinuation { waiting = $0 } }
            return hasBought
        }
        func loadProducts() async throws -> [SupportProduct] { [] }
        func purchase(productID: String) async throws -> SupportPurchaseOutcome { .verified }
    }

    private struct TimedOut: Error {}

    private let suite = "app.flow.tests.\(UUID().uuidString)"
    private let clock = MutableClock(now: testDate("2026-11-07T10:00:00Z"))
    private let notifications = Notifications()
    private let purchasing = Purchases()
    private let inbox = NotificationInbox()
    private let practiceStore = PreviewPracticeStore()
    private var folder: URL!
    private var container: ModelContainer!
    private var services: AppServices!
    private var app: AppEnvironment!
    private var usage = LockScreenUsage()
    private var savedLanguages: Any?
    private var savedLanguage: AppLanguage?

    override func setUp() async throws {
        savedLanguage = L10n.language
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        savedLanguages = domain?[L10n.systemLanguagesKey]
        folder = FileManager.default.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let schema = FlipabularySchema.schema
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        services = try launch()
        app = openWindow()
    }

    override func tearDown() async throws {
        await services.maintenance.waitForPublication()
        await services.reminders.reconcile()
        UserDefaults.standard.set(savedLanguages, forKey: L10n.systemLanguagesKey)
        L10n.language = savedLanguage
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
        app = nil
        services = nil
        container = nil
    }

    // MARK: Helpers

    private var snapshotStore: WidgetSnapshotStore { WidgetSnapshotStore(fileURL: folder.appending(path: "widgets.json")) }

    /// A start of the app with the same library and settings.
    private func launch() throws -> AppServices {
        AppServices(
            container: container, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), clock: clock, calendar: testCalendar(),
            snapshotStore: snapshotStore, notifications: notifications, purchasing: purchasing, practiceStore: practiceStore,
            asksForRating: true, inbox: inbox, lockScreenUsage: { [unowned self] in usage }
        )
    }

    private func openWindow() -> AppEnvironment {
        let window = AppEnvironment(services: services)
        window.onboarding.isPresented = false
        services.windowDidOpen(window)
        return window
    }

    private func relaunch() async throws {
        await services.maintenance.waitForPublication()
        services = try launch()
        app = openWindow()
        await app.didBecomeActive()
    }

    @discardableResult
    private func addWord(_ word: String, to stack: VocabularyStack? = nil, isLearned: Bool = false) throws -> VocabularyCard {
        let card = VocabularyCard(
            word: word, translation: "\(word) translated", stack: try stack ?? XCTUnwrap(app.library.defaultStack()), createdAt: clock.now
        )
        services.modelContext.insert(card)
        if isLearned { card.learningState?.lifecycle = .learned }
        try services.modelContext.save()
        return card
    }

    private func addLearnedWords(_ count: Int) throws {
        for number in 0..<count { try addWord("learned \(number)", isLearned: true) }
    }

    private func openReview() throws -> ReviewSession {
        app.startReview(scopeID: nil)
        return try XCTUnwrap(services.review.session(id: XCTUnwrap(app.router.reviewLaunch?.id)))
    }

    private func close(_ session: ReviewSession) {
        app.router.reviewLaunch = nil
        app.reviewSummaryDidClose(session)
    }

    /// One new word answered, then "Done".
    private func finishReview() async throws {
        try addWord("word \(UUID().uuidString)")
        let session = try openReview()
        while session.status == .active {
            guard case .advanced = services.review.grade(session, grade: .good, allowUnrevealed: true) else { break }
        }
        XCTAssertEqual(session.status, .completed)
        close(session)
        await app.ratingRequestTask?.value
    }

    /// Stops the test when it takes too long: what follows relies on the condition.
    private func eventually(_ message: String, line: UInt = #line, _ condition: () -> Bool) async throws {
        let end = Date().addingTimeInterval(8)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
        guard !condition() else { return }
        XCTFail(message, line: line)
        throw TimedOut()
    }

    private func snapshot() async throws -> WidgetSnapshot {
        await services.maintenance.waitForPublication()
        return try XCTUnwrap(snapshotStore.load())
    }

    // MARK: Requests after a review

    func testTheRatingComesFirstTheDonationOnALaterDayAndEachOnlyOnce() async throws {
        await app.didBecomeActive()
        try addLearnedWords(20)

        try await finishReview()
        XCTAssertEqual(app.ratingRequestTrigger, 1)
        XCTAssertEqual(app.preferences.preferences.lastRatingRequest?.date, clock.now)
        XCTAssertNil(app.router.donationOffer, "never both")

        clock.advance(by: 3_600)
        try await finishReview()
        XCTAssertEqual(app.ratingRequestTrigger, 1)
        XCTAssertNil(app.router.donationOffer, "not on the day of the rating")

        clock.advance(by: 86_400)
        try await finishReview()
        XCTAssertEqual(app.ratingRequestTrigger, 1)
        XCTAssertEqual(app.router.donationOffer?.learnedWords, 20)

        clock.advance(by: 200 * 86_400)
        try await relaunch()
        try await finishReview()
        XCTAssertNil(app.router.donationOffer, "offered once in a lifetime, also after a new start")
        XCTAssertEqual(app.ratingRequestTrigger, 0, "the same version asks once")
    }

    func testAFewWordsAskForNothing() async throws {
        await app.didBecomeActive()
        try addLearnedWords(4)
        try await finishReview()
        XCTAssertEqual(app.ratingRequestTrigger, 0)
        XCTAssertNil(app.preferences.preferences.lastRatingRequest)
        XCTAssertNil(app.router.donationOffer)
    }

    func testAReviewEndedEarlyOrAfterWhatsNewAsksForNothing() async throws {
        await app.didBecomeActive()
        try addLearnedWords(20)
        try addWord("answered")
        try addWord("left")
        let session = try openReview()
        XCTAssertEqual(services.review.grade(session, grade: .good, allowUnrevealed: true), .advanced)
        XCTAssertTrue(services.review.endSession(session))
        close(session)
        XCTAssertNil(app.ratingRequestTask)

        services.hasShownNews = true
        try await finishReview()
        XCTAssertNil(app.ratingRequestTask, "one screen by itself per start is enough")
        XCTAssertNil(app.preferences.preferences.lastRatingRequest)
    }

    func testALearnerWhoMovesOnIsNotInterruptedAndIsAskedAnotherTime() async throws {
        await app.didBecomeActive()
        try addLearnedWords(20)
        let moves: [(String, @MainActor (AppEnvironment) -> Void)] = [
            ("another review", { $0.router.reviewLaunch = ReviewLaunch(id: UUID()) }),
            ("the settings", { $0.router.push(.settings) }),
            ("a question of the list", { $0.router.listAsks = true }),
            ("another app", { $0.didBecomeInactive() })
        ]
        for (name, move) in moves {
            try addWord(name)
            let session = try openReview()
            while case .advanced = services.review.grade(session, grade: .good, allowUnrevealed: true) {}
            close(session)
            move(app)
            await app.ratingRequestTask?.value
            XCTAssertEqual(app.ratingRequestTrigger, 0, name)
            XCTAssertNil(app.preferences.preferences.lastRatingRequest, "not made, so not remembered: \(name)")
            XCTAssertNil(app.router.donationOffer, name)
            app.router.reviewLaunch = nil
            app.router.popToRoot()
            app.router.listAsks = false
            await app.didBecomeActive()
        }
        try await finishReview()
        XCTAssertEqual(app.ratingRequestTrigger, 1)
    }

    func testWhoPaidIsNotAskedForADonation() async throws {
        await app.didBecomeActive()
        try addLearnedWords(20)
        app.preferences.preferences.lastRatingRequest = RatingRequestRecord(date: clock.now.addingTimeInterval(-86_400), version: "99")

        purchasing.hasBought = true
        try await finishReview()
        XCTAssertNil(app.router.donationOffer)

        purchasing.hasBought = false
        practiceStore.tariffs = [.forever]
        await services.practiceAccess.refresh()
        try await finishReview()
        XCTAssertNil(app.router.donationOffer, "the purchase of Practice counts too")
        XCTAssertNil(app.preferences.preferences.lastDonationOffer)

        practiceStore.tariffs = []
        await services.practiceAccess.refresh()
        try await finishReview()
        XCTAssertNotNil(app.router.donationOffer)
    }

    func testAReviewOpenedWhileTheAppStoreAnswersIsNotInterruptedAndTheOfferIsKept() async throws {
        await app.didBecomeActive()
        try addLearnedWords(20)
        app.preferences.preferences.lastRatingRequest = RatingRequestRecord(date: clock.now.addingTimeInterval(-86_400), version: "99")
        purchasing.isSlow = true
        try addWord("word")
        let session = try openReview()
        while case .advanced = services.review.grade(session, grade: .good, allowUnrevealed: true) {}
        close(session)
        try await eventually("the App Store is asked") { purchasing.isAsked }

        try addWord("another")
        let next = try openReview()
        purchasing.answer()
        await app.ratingRequestTask?.value
        XCTAssertNil(app.router.donationOffer)
        XCTAssertNil(app.preferences.preferences.lastDonationOffer, "the only offer is not used up")

        purchasing.isSlow = false
        while case .advanced = services.review.grade(next, grade: .good, allowUnrevealed: true) {}
        close(next)
        await app.ratingRequestTask?.value
        XCTAssertEqual(app.router.donationOffer?.learnedWords, 20)
    }

    func testTheHabitOfTheLockScreenBringsTheOfferWithoutLearnedWords() async throws {
        await app.didBecomeActive()
        for day in 0..<7 { usage.record(clock.now.addingTimeInterval(Double(day - 20) * 86_400), calendar: testCalendar()) }

        try await finishReview()
        XCTAssertEqual(app.ratingRequestTrigger, 0)
        let offer = try XCTUnwrap(app.router.donationOffer)
        XCTAssertNil(offer.learnedWords, "the offer speaks of the Lock Screen")
        XCTAssertEqual(app.preferences.preferences.lastDonationOffer, clock.now)
    }

    // MARK: Notifications

    func testAReminderThatStartsTheAppOpensItsReviewAndTheUnsavedWordWaits() async throws {
        let stack = try app.library.createStack(named: "Travel").get()
        try addWord("other")
        try addWord("ticket", to: stack)
        app.preferences.preferences.reminders.enabled = true
        app.preferences.preferences.reminders.stackID = stack.id
        await services.reminders.reconcile()
        let request = try XCTUnwrap(notifications.requests.values.first)
        let seen = UserDefaults.standard.object(forKey: WhatsNew.seenKey)
        addTeardownBlock { @MainActor in UserDefaults.standard.set(seen, forKey: WhatsNew.seenKey) }
        WhatsNew.markSeen()
        let userInfo = UserNotificationCenterAdapter.content(for: request).userInfo
        var draft = CardDraft()
        draft.word = "half typed"
        let unsaved = UnsavedWord(id: UUID(), cardID: nil, opened: CardDraft(), draft: draft, date: clock.now)
        services.drafts.save(unsaved)

        await services.maintenance.waitForPublication()
        services = try launch()
        app = openWindow()
        inbox.receive(try XCTUnwrap(NotificationInbox.destination(from: userInfo)))
        XCTAssertNil(app.router.reviewLaunch, "the app is not ready yet")
        await app.start()
        XCTAssertNil(app.router.editorTarget, "the tap comes first")
        try await eventually("the review opens") { app.router.reviewLaunch != nil }
        XCTAssertNil(app.router.editorTarget, "the tap comes first")
        let session = try XCTUnwrap(services.review.session(id: XCTUnwrap(app.router.reviewLaunch?.id)))
        XCTAssertEqual(session.stackID, stack.id)

        // The next start without a tap.
        await services.maintenance.waitForPublication()
        services = try launch()
        app = openWindow()
        await app.start()
        XCTAssertEqual(app.router.editorTarget, .new(stackID: nil))
        XCTAssertNil(app.router.reviewLaunch, "a tap opens once")
        XCTAssertEqual(services.drafts.take(cardID: nil)?.draft.word, "half typed")
    }

    func testANotificationOpensInTheWindowUsedLast() async throws {
        let card = try addWord("word")
        let other = openWindow()
        await app.didBecomeActive()
        await other.didBecomeActive()
        services.startDeliveringNotifications()
        inbox.receive(.card(id: card.id))
        try await eventually("the word opens") { other.router.editorTarget == .edit(card.id) }
        XCTAssertNil(app.router.editorTarget)

        await app.didBecomeActive()
        inbox.receive(.reminders)
        try await eventually("the reminders open") { app.router.path == [.reminders] }
        XCTAssertTrue(other.router.path.isEmpty)
    }

    func testTheTextOfAWordDeletedMeanwhileComesBackAsANewWord() throws {
        let card = try addWord("gone")
        var draft = CardDraft(card: card)
        draft.translation = "typed for minutes"
        let id = UUID()
        services.drafts.save(UnsavedWord(id: id, cardID: card.id, opened: CardDraft(card: card), draft: draft, date: clock.now))
        XCTAssertNoThrow(try app.library.deleteCard(card).get())
        services.drafts.release(id)

        app.reopenUnsavedWord()
        XCTAssertEqual(app.router.editorTarget, .new(stackID: draft.stackID))
        XCTAssertEqual(services.drafts.take(cardID: nil)?.draft.translation, "typed for minutes")
    }

    // MARK: Links

    func testALinkLeavesALineOfAListAlone() async throws {
        let word = try addWord("first")
        app.router.topicSetVisible = true
        app.router.hasUnsavedLine = true
        await app.handle(url: AppLinks.card(id: word.id))
        XCTAssertTrue(app.router.topicSetVisible)
        XCTAssertNil(app.router.editorTarget)

        app.router.hasUnsavedLine = false
        app.router.topicSetVisible = false
        await app.openPostponedLink()?.value
        XCTAssertEqual(app.router.editorTarget, .edit(word.id))
    }

    func testALinkWaitsWhileACollectionHasCorrections() async throws {
        let word = try addWord("first")
        app.router.path = [.library]
        app.router.hasUnsavedCorrections = true
        await app.handle(url: AppLinks.card(id: word.id))
        XCTAssertEqual(app.router.path, [.library])
        XCTAssertEqual(app.router.toast?.text, "Save these words or go back first. What you tapped opens right after.")
        app.router.hasUnsavedCorrections = false
        await app.openPostponedLink()?.value
        XCTAssertEqual(app.router.editorTarget, .edit(word.id))
    }

    /// The learner has chosen where to go: an old link does not open much later.
    func testTheLibraryChosenInTheOnboardingWinsOverALink() async throws {
        let word = try addWord("first")
        app.onboarding.isPresented = true
        await app.handle(url: AppLinks.card(id: word.id))
        app.onboarding.isPresented = false
        app.onboarding.complete(.library)
        app.onboardingDidClose()
        XCTAssertEqual(app.router.path, [.library])
        XCTAssertNil(app.openPostponedLink())
    }

    func testALinkLeavesTypedTextAloneAndOpensWhenNothingIsInItsWay() async throws {
        let first = try addWord("first"), second = try addWord("second")
        app.router.presentEditor(.new(stackID: nil))
        app.router.hasUnsavedText = true
        await app.handle(url: AppLinks.card(id: first.id))
        await app.handle(url: AppLinks.card(id: second.id))
        XCTAssertEqual(app.router.editorTarget, .new(stackID: nil))
        XCTAssertEqual(app.router.toast?.text, "Save or close this word first. What you tapped opens right after.")

        // The saved word is reviewed right away: the link waits on.
        app.router.hasUnsavedText = false
        app.router.editorTarget = nil
        app.startReview(scopeID: nil, singleCardID: first.id)
        let review = app.router.reviewLaunch
        await app.openPostponedLink()?.value
        XCTAssertEqual(app.router.reviewLaunch, review)
        XCTAssertNil(app.router.editorTarget)

        app.router.reviewLaunch = nil
        await app.openPostponedLink()?.value
        XCTAssertEqual(app.router.editorTarget, .edit(second.id), "the newest link opens")

        app.router.editorTarget = nil
        XCTAssertNil(app.openPostponedLink(), "a link opens once")
    }

    func testALinkClosesWhatCoversTheAppAndAnUnfinishedReviewStays() async throws {
        let card = try addWord("word")
        let session = try openReview()
        await app.handle(url: AppLinks.review(stackID: nil))
        XCTAssertEqual(app.router.reviewLaunch?.id, session.id, "a reminder does not disturb the review it asks for")

        await app.handle(url: AppLinks.card(id: card.id).fromLockScreen)
        XCTAssertNil(app.router.reviewLaunch)
        XCTAssertEqual(app.router.editorTarget, .edit(card.id))
        XCTAssertEqual(app.unfinishedReview()?.id, session.id)

        app.router.editorTarget = nil
        app.router.supportVisible = true
        app.router.afterClosing = { XCTFail("what the closed sheet wanted next is off") }
        await app.handle(url: AppLinks.lockScreen)
        app.router.openNext()
        XCTAssertFalse(app.router.isCovered)
        XCTAssertEqual(app.router.path, [.lockScreen(.overview)])

        app.startPractice(.all)
        let practice = app.router.practice?.id
        await app.handle(url: AppLinks.review(stackID: nil))
        XCTAssertEqual(app.router.practice?.id, practice, "a running practice is not thrown away for a reminder")
        XCTAssertNil(app.router.reviewLaunch)
    }

    func testTheNewestOfTwoQuickTapsWins() async throws {
        let first = try addWord("first"), second = try addWord("second")
        app.router.supportVisible = true
        let slow = Task { await app.handle(url: AppLinks.card(id: first.id)) }
        try await eventually("the first tap closes the sheet") { !app.router.supportVisible }
        await app.handle(url: AppLinks.card(id: second.id))
        await slow.value
        XCTAssertEqual(app.router.editorTarget, .edit(second.id))
    }

    func testALinkOfAWidgetShowsItsWordSetUntilTheLearnerChoosesSomethingElse() async throws {
        let stack = try app.library.createStack(named: "Travel").get()
        let card = try addWord("ticket", to: stack)
        let set = app.library.createWordSet(name: "Trip", cardIDs: [card.id])
        app.selectedStackID = stack.id
        app.filter = .difficult
        app.searchText = "left over"
        app.router.push(.settings)

        await app.handle(url: AppLinks.words(stackID: nil, wordSetID: set.id))
        XCTAssertEqual(app.shownWordSet?.id, set.id)
        XCTAssertEqual(app.filter, .all, "a filter must not hide words of the widget")
        XCTAssertEqual(app.searchText, "")
        XCTAssertTrue(app.router.path.isEmpty)
        app.startPractice()
        XCTAssertEqual(app.router.practice?.scope, .wordSet(set.id))
        app.router.practice = nil

        app.selectedStackID = stack.id
        XCTAssertNil(app.shownWordSet)
        app.startPractice()
        XCTAssertEqual(app.router.practice?.scope, .stack(stack.id))
        app.router.practice = nil

        await app.handle(url: AppLinks.words(stackID: nil, wordSetID: set.id))
        app.library.deleteWordSet(set.id)
        XCTAssertNil(app.shownWordSet, "a deleted set is not shown on")
        await app.handle(url: AppLinks.words(stackID: nil, wordSetID: set.id))
        XCTAssertEqual(app.router.toast?.text, "That word set is no longer available. Showing all words.")
        XCTAssertNil(app.selectedStackID)
    }

    func testALinkToADeletedWordSaysSoAndOpensNothing() async throws {
        let card = try addWord("gone"), id = card.id
        XCTAssertNoThrow(try app.library.deleteCard(card).get())
        app.router.push(.settings)
        await app.handle(url: AppLinks.card(id: id))
        XCTAssertNil(app.router.editorTarget)
        XCTAssertTrue(app.router.path.isEmpty)
        XCTAssertEqual(app.router.toast?.text, "That word is no longer in your library.")
    }

    func testAnEmptyWidgetOpensANewWordInAStackThatExists() async throws {
        await app.handle(url: AppLinks.newWord)
        XCTAssertEqual(app.router.editorTarget, .new(stackID: try XCTUnwrap(app.library.defaultStack()).id))
    }

    func testAFileOpenedDuringTheOnboardingIsImportedAfterIt() async throws {
        let file = folder.appending(path: "words.csv")
        app.onboarding.isPresented = true
        await app.handle(url: file)
        XCTAssertNil(app.router.fileToImport)
        app.onboarding.isPresented = false
        app.onboardingDidClose()
        try await eventually("the file opens") { app.router.fileToImport == file }
        XCTAssertEqual(app.router.path, [.importExport])
    }

    // MARK: Leaving and coming back

    func testTimeAwayCountsNeitherForTheReviewNorForTheUse() async throws {
        clock.now = testDate("2026-11-07T23:50:00Z")
        try addWord("word")
        await app.didBecomeActive()
        let other = openWindow()
        await other.didBecomeActive()
        let session = try openReview()

        clock.advance(by: 300)
        app.didBecomeInactive()
        XCTAssertTrue(services.maintenance.appUsageByDay().isEmpty, "the other window is still in use")
        clock.advance(by: 600)
        other.didBecomeInactive()
        clock.advance(by: 8 * 3_600)
        await app.didBecomeActive()
        clock.advance(by: 60)
        XCTAssertEqual(services.review.elapsedSeconds(session, at: clock.now), 360, accuracy: 0.01)
        app.didBecomeInactive()

        XCTAssertEqual(services.maintenance.appUsageByDay(), ["2026-11-07": 600, "2026-11-08": 360])
    }

    func testAReviewUnderAnOpenSheetDoesNotRunOnWhenTheAppComesBack() async throws {
        try addWord("word")
        await app.didBecomeActive()
        let session = try openReview()
        clock.advance(by: 10)
        app.router.reviewIsCovered = true
        app.didBecomeInactive()
        clock.advance(by: 100)
        await app.didBecomeActive()
        clock.advance(by: 100)
        XCTAssertEqual(services.review.elapsedSeconds(session, at: clock.now), 10, accuracy: 0.01)
    }

    func testANewDayBringsNewWordsToTheAppItsWidgetsAndTheReminders() async throws {
        let stack = try XCTUnwrap(app.library.defaultStack())
        stack.newCardsPerDay = 1
        // The answered word comes back in a year: only the daily limit decides.
        stack.steps = [365 * 86_400]
        try addWord("one")
        try addWord("two")
        app.preferences.preferences.reminders.enabled = true
        await app.didBecomeActive()
        let session = try openReview()
        while case .advanced = services.review.grade(session, grade: .good, allowUnrevealed: true) {}
        app.router.reviewLaunch = nil
        await app.didBecomeActive()
        XCTAssertEqual(services.maintenance.dueCount(scopeID: nil), 0)
        XCTAssertEqual(notifications.fireDates.first, testDate("2026-11-08T20:00:00Z"), "today is done")
        var widgets = try await snapshot()
        var stackInWidgets = try XCTUnwrap(widgets.stack(id: stack.id))
        XCTAssertEqual(stackInWidgets.remainingNewCards, 0)

        clock.now = testDate("2026-11-08T00:00:01Z")
        await app.handleTimeChange()
        XCTAssertEqual(services.maintenance.dueCount(scopeID: nil), 1)
        widgets = try await snapshot()
        stackInWidgets = try XCTUnwrap(widgets.stack(id: stack.id))
        XCTAssertEqual(stackInWidgets.remainingNewCards, 1)
        XCTAssertEqual(stackInWidgets.dueCount, 1)
        XCTAssertEqual(notifications.fireDates.first, testDate("2026-11-08T20:00:00Z"))
        XCTAssertEqual(notifications.fireDates.last, testDate("2026-11-14T20:00:00Z"), "the week ahead moves on")
    }

    func testAfterAFlightRemindersComeAtTheHourOfThePlace() async throws {
        try addWord("word")
        app.preferences.preferences.reminders.enabled = true
        await app.didBecomeActive()
        XCTAssertEqual(notifications.fireDates.first, testDate("2026-11-07T20:00:00Z"))
        let old = Set(notifications.fireDates)

        let tokyo = testCalendar(timeZone: "Asia/Tokyo")
        services.maintenance.calendar = tokyo
        services.reminders.calendar = tokyo
        services.review.calendar = tokyo
        await app.handleTimeChange()
        XCTAssertEqual(notifications.fireDates.first, testDate("2026-11-07T11:00:00Z"))
        XCTAssertTrue(old.isDisjoint(with: notifications.fireDates), "no reminder stays at the hour of the old place")
    }

    func testFlyingBackOverMidnightDoesNotGiveTheNewWordsOfADayTwice() async throws {
        let stack = try XCTUnwrap(app.library.defaultStack())
        stack.newCardsPerDay = 1
        stack.steps = [365 * 86_400]
        for word in ["one", "two", "three"] { try addWord(word) }
        await app.didBecomeActive()
        func fly(to timeZone: String) async {
            services.maintenance.calendar = testCalendar(timeZone: timeZone)
            services.review.calendar = services.maintenance.calendar
            services.reminders.calendar = services.maintenance.calendar
            await app.handleTimeChange()
        }
        func learnTheWordsOfToday() throws {
            let session = try openReview()
            while case .advanced = services.review.grade(session, grade: .good, allowUnrevealed: true) {}
            app.router.reviewLaunch = nil
        }
        clock.now = testDate("2026-11-07T15:30:00Z")
        try learnTheWordsOfToday()
        XCTAssertEqual(services.maintenance.dueCount(scopeID: nil), 0)

        await fly(to: "Asia/Tokyo")
        XCTAssertEqual(services.maintenance.dueCount(scopeID: nil), 1, "it is tomorrow there")
        try learnTheWordsOfToday()

        await fly(to: "UTC")
        XCTAssertEqual(services.maintenance.dueCount(scopeID: nil), 0, "this day had its word")
    }

    // MARK: Word sets and language

    func testWidgetsAndLiveWordsFollowAWordSet() async throws {
        let first = try addWord("first"), second = try addWord("second")
        let set = app.library.createWordSet(name: "Trip", cardIDs: [first.id])
        app.preferences.preferences.widgetDefaults.wordSetID = set.id
        app.preferences.preferences.widgetDefaults.sort = .manual
        app.preferences.preferences.lockScreen.live.source = .wordSet(set.id)
        services.maintenance.publishSnapshot()
        var shown = try await snapshot()
        XCTAssertEqual(shown.defaultWordSetID, set.id)
        let card = try XCTUnwrap(LiveWordsState(
            snapshot: shown, settings: shown.lockScreen.live, after: nil, place: .init(), startsAt: clock.now, now: clock.now
        ))
        XCTAssertEqual(card.words.map(\.word), ["first"])

        app.preferences.preferences.widgetWordSets[0].cardIDs = [second.id]
        app.preferences.preferences.widgetWordSets[0].name = "Holiday"
        services.maintenance.publishSnapshot()
        shown = try await snapshot()
        XCTAssertEqual(shown.wordSet(id: set.id)?.cards.map(\.word), ["second"])
        let changed = card.refreshed(snapshot: shown, settings: shown.lockScreen.live, startsAt: clock.now, now: clock.now)
        XCTAssertEqual(changed?.words.map(\.word), ["second"])
        XCTAssertEqual(changed?.sourceName, "Holiday")

        app.library.deleteWordSet(set.id)
        shown = try await snapshot()
        XCTAssertTrue(shown.wordSets.isEmpty)
        XCTAssertNil(shown.defaultWordSetID)
        XCTAssertEqual(shown.defaultSort, .dueFirst, "widgets of all words have no order of a set")
        XCTAssertNil(
            card.refreshed(snapshot: shown, settings: shown.lockScreen.live, startsAt: clock.now, now: clock.now),
            "the card ends instead of showing other words"
        )
    }

    func testAnotherLanguageReachesTheWidgetsAndTheScheduledReminders() async throws {
        try addWord("word")
        app.preferences.preferences.reminders.enabled = true
        await app.didBecomeActive()
        XCTAssertEqual(Set(notifications.titles.values), ["Time to review"])
        let scheduled = Set(notifications.requests.keys)

        app.setLanguage(.german)
        try await eventually("the reminders speak German") { Set(notifications.titles.values) == ["Zeit zum Wiederholen"] }
        XCTAssertEqual(Set(notifications.requests.keys), scheduled, "translated, not doubled")
        let german = try await snapshot().languageCode
        XCTAssertEqual(german, "de")

        app.setLanguage(.system)
        let system = try await snapshot().languageCode
        XCTAssertNil(system, "widgets follow the device again")
        await services.reminders.reconcile()
    }

    // MARK: Storage

    /// "Try again" after a failed start: words and settings are as they were.
    func testTheLibraryOpensAgainAfterAFailedStart() throws {
        let url = folder.appending(path: "library.store"), made = folder.appending(path: "made.store")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)), files = FileManager.default
        let store = PreferencesStore(defaults: defaults, reset: true)
        let first = try PersistenceContainer.openStore(at: made)
        let context = ModelContext(first)
        SeedService.prepare(context: context, preferences: store)
        let stack = try XCTUnwrap(context.fetch(FetchDescriptor<VocabularyStack>()).first)
        context.insert(VocabularyCard(word: "kept", translation: "saved", stack: stack))
        try context.save()
        store.preferences.reminders.stackID = stack.id
        // A copy, because the library above may stay open for a while.
        for suffix in ["", "-wal"] { try files.copyItem(atPath: made.path + suffix, toPath: url.path + suffix) }
        let settings = defaults.data(forKey: PreferencesStore.storageKey), content = try Data(contentsOf: url)

        try files.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        XCTAssertNil(PersistenceContainer.make(at: url))
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        XCTAssertEqual(try Data(contentsOf: url), content)
        XCTAssertEqual(defaults.data(forKey: PreferencesStore.storageKey), settings)

        container = try XCTUnwrap(PersistenceContainer.make(at: url))
        let opened = try launch()
        XCTAssertEqual(opened.library.cards().map(\.word), ["kept"])
        XCTAssertEqual(opened.preferences.preferences.reminders.stackID, opened.library.defaultStack()?.id)
    }
}
