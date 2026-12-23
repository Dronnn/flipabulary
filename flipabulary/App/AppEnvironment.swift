import Foundation
import Observation
import SwiftData
import UIKit

/// One window of the app. Windows share the library and the settings; each has its own navigation, editor,
/// review, chosen stack and filter.
@MainActor
@Observable
final class AppEnvironment {
    let services: AppServices
    let router = AppRouter()
    @ObservationIgnored private(set) lazy var onboarding = services.makeOnboarding()
    @ObservationIgnored private var hasShownNews = false
    @ObservationIgnored private var ratingRequestTask: Task<Void, Never>?
    private(set) var ratingRequestTrigger = 0

    /// The stack whose words this window shows, nil for all. A new window starts with the last choice.
    var selectedStackID: UUID? {
        didSet {
            preferences.preferences.selectedStackID = selectedStackID
            closeWordSet()
        }
    }
    var filter: CardFilter {
        didSet { preferences.preferences.filter = filter }
    }

    /// What is typed in the search field of the word list.
    var searchText = ""

    /// A word set opened from its widget. The list shows only its words until the learner chooses something else.
    private(set) var shownWordSetID: UUID?

    var shownWordSet: WidgetWordSet? { preferences.preferences.widgetWordSet(id: shownWordSetID) }

    func closeWordSet() { shownWordSetID = nil }

    /// The main screen with the words of one set.
    func showWords(of wordSetID: UUID) {
        showWords(stackID: nil)
        shownWordSetID = wordSetID
    }

    /// The main screen with all words of one stack, or of all stacks.
    func showWords(stackID: UUID?) {
        filter = .all
        searchText = ""
        selectedStackID = stackID
        router.popToRoot()
    }

    private(set) var isActive = false

    var container: ModelContainer { services.container }
    var preferences: PreferencesStore { services.preferences }
    var drafts: DraftStore { services.drafts }
    var haptics: HapticsService { services.haptics }
    var sound: WordSoundService { services.sound }

    func toggleSound(_ recording: Data, owner: UUID) {
        guard !sound.isPlaying(owner) else { return sound.stop() }
        Task {
            if await !sound.play(recording, owner: owner) { router.showToast("The recording can't be played.") }
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
    var maintenance: MaintenanceService { services.maintenance }
    var library: LibraryService { services.library }
    var review: ReviewService { services.review }
    var practice: PracticeService { services.practice }
    var reminders: ReminderService { services.reminders }
    var purchasing: SupportPurchasing { services.purchasing }

    init(services: AppServices) {
        self.services = services
        selectedStackID = services.preferences.preferences.selectedStackID
        filter = services.preferences.preferences.filter
    }

    func bootstrap() async {
        services.windowDidOpen(self)
        if UIApplication.shared.applicationState == .active { becomeActive() }
        let isFirstWindow = await services.bootstrap()
        dropMissingStack()
        #if DEBUG
        guard isFirstWindow else { return }
        try? await Task.sleep(for: .milliseconds(1_200))
        applyDebugRouteIfRequested()
        #endif
    }

    #if DEBUG
    private func applyDebugRouteIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-DebugRoute"), arguments.indices.contains(index + 1) else { return }
        let route = arguments[index + 1]
        switch route {
        case "settings":
            router.push(.settings)
        case "rules":
            if let stack = selectedStack() { router.push(.stackRules(stack.id)) }
        case "widgets":
            router.push(.widgets)
        case "reminders":
            router.push(.reminders)
        case "stacks":
            router.push(.stacks)
        case "statistics":
            router.push(.statistics(nil))
        case "stackSettings":
            if let stack = selectedStack() {
                router.push(.stackSettings(stack.id))
            }
        case "editor":
            router.presentEditor(.new(stackID: selectedScopeID() ?? library.defaultStack()?.id))
        case "editorEdit":
            if let card = library.cards().first(where: { $0.word == "ephemeral" }) ?? library.cards().first {
                router.presentEditor(.edit(card.id))
            }
        case "donation":
            router.donationOffer = DonationOffer(learnedWords: 24)
        case "support":
            router.supportVisible = true
        case "review":
            startReview(scopeID: selectedScopeID())
        case "practice":
            let modes = arguments.firstIndex(of: "-DebugPracticeModes").flatMap { arguments.dropFirst($0 + 1).first }
                .map { Set($0.split(separator: ",").compactMap { PracticeMode(rawValue: String($0)) }) }
            var ids = library.cards().map(\.id)
            if arguments.contains("-DebugLongPhrase") {
                var draft = CardDraft()
                draft.stackID = library.cards().first?.stack?.id
                draft.word = "I am writing to you because the parcel that I ordered three weeks ago has still not arrived, and nobody at the shop picks up the phone when I call them in the morning"
                draft.translation = "Длинная фраза"
                draft.sourceExample = draft.word
                draft.translatedExample = "Перевод длинной фразы"
                if case .success(let card) = library.saveCard(draft: draft, existing: nil, addAnyway: true) { ids = [card.id] }
            }
            router.practice = PracticeLaunch(run: modes.flatMap { practice.start(wordIDs: ids, modes: $0, count: ids.count) })
        default:
            break
        }
    }
    #endif

    /// The next cover can open only after the onboarding has gone.
    func onboardingDidClose() {
        switch onboarding.exit {
        case .look: break
        case .addWord: router.presentEditor(.new(stackID: library.defaultStack()?.id))
        case .importList:
            router.popToRoot()
            router.push(.importExport)
        }
    }

    /// Once after an update. When a link has already opened something, the screen waits for the next launch.
    func showWhatsNewIfNeeded() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-UITestInMemory") {
            router.whatsNewVisible = arguments.contains("-UITestWhatsNew")
            return
        }
        #endif
        guard WhatsNew.shouldShow(), NotificationInbox.shared.pendingDestination == nil,
              !onboarding.isPresented, !router.isCovered, router.path.isEmpty else { return }
        WhatsNew.markSeen()
        hasShownNews = true
        router.whatsNewVisible = true
    }

    /// Called when a finished review is closed from its summary. The rating prompt waits a moment and
    /// appears only on an uncovered main screen.
    func reviewSummaryDidClose(_ session: ReviewSession) {
        // One window by itself per start is enough.
        guard !hasShownNews, session.goodCount > 0,
              session.status == .completed,
              session.queue().presentations.allSatisfy({ $0.gradedAt != nil }) else { return }
        ratingRequestTask?.cancel()
        ratingRequestTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if await !self.requestRatingIfAppropriate() { await self.offerDonationIfAppropriate() }
        }
    }

    private var isRatingRequestSuppressed: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestInMemory") { return true }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return true }
        #endif
        return false
    }

    private var canPresentRatingRequest: Bool {
        isActive && !onboarding.isPresented && !router.isCovered && router.path.isEmpty
    }

    /// True when the request was made.
    private func requestRatingIfAppropriate() async -> Bool {
        guard !isRatingRequestSuppressed, canPresentRatingRequest else { return false }
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let stored = preferences.preferences.lastRatingRequest
        let now = maintenance.clock.now
        // When the last request still blocks, no count can make the rule true; skip reading the library.
        guard RatingRequestRule.shouldAsk(
            daysReviewed: RatingRequestRule.minimumDays,
            learnedWords: RatingRequestRule.minimumLearnedWords,
            lastRequestDate: stored?.date,
            lastRequestVersion: stored?.version,
            currentVersion: currentVersion,
            now: now
        ) else { return false }

        let learned = await library.learnedWordCount()
        let days = learned >= RatingRequestRule.minimumLearnedWords
            ? 0
            : await library.reviewedDayCount(calendar: maintenance.calendar)
        guard !isRatingRequestSuppressed, canPresentRatingRequest else { return false }
        let requestNow = maintenance.clock.now
        let latest = preferences.preferences.lastRatingRequest
        guard RatingRequestRule.shouldAsk(
            daysReviewed: days,
            learnedWords: learned,
            lastRequestDate: latest?.date,
            lastRequestVersion: latest?.version,
            currentVersion: currentVersion,
            now: requestNow
        ) else { return false }
        // The system does not tell whether the window came, so the request is recorded now.
        preferences.preferences.lastRatingRequest = RatingRequestRecord(date: requestNow, version: currentVersion)
        ratingRequestTrigger += 1
        return true
    }

    private func offerDonationIfAppropriate() async {
        // Asked once: skip reading the library and the purchases ever after.
        guard canPresentRatingRequest, preferences.preferences.lastDonationOffer == nil else { return }
        let learned = await library.learnedWordCount(limit: .max)
        guard learned >= DonationOfferRule.minimumLearnedWords else { return }
        let hasPaid = await purchasing.hasPaid()
        let now = maintenance.clock.now
        guard canPresentRatingRequest, DonationOfferRule.shouldOffer(
            learnedWords: learned,
            hasPaid: hasPaid || services.practiceAccess.isUnlocked,
            lastOffer: preferences.preferences.lastDonationOffer,
            lastRatingRequest: preferences.preferences.lastRatingRequest?.date,
            now: now,
            calendar: maintenance.calendar
        ) else { return }
        preferences.preferences.lastDonationOffer = now
        router.donationOffer = DonationOffer(learnedWords: learned)
    }

    private func becomeActive() {
        isActive = true
        services.windowDidBecomeActive(self)
    }

    /// The stack this window shows may have been deleted or merged, also in another window.
    func dropMissingStack() {
        guard let id = selectedStackID, library.stack(id: id) == nil, let home = library.defaultStack() else { return }
        selectedStackID = home.id
    }

    func didBecomeActive() async {
        becomeActive()
        maintenance.refresh()
        if !router.reviewIsCovered,
           let launch = router.reviewLaunch,
           let session = review.session(id: launch.id),
           session.status == .active {
            review.resume(session)
        }
        await reminders.refreshAndReconcile()
    }

    func didBecomeInactive() {
        isActive = false
        services.windowDidBecomeInactive()
        if let launch = router.reviewLaunch, let session = review.session(id: launch.id) {
            review.pause(session)
        }
    }

    func handleTimeChange() async {
        maintenance.refresh()
        await reminders.refreshAndReconcile()
    }

    func handle(url: URL) async {
        guard let destination = AppDestination.parse(url) else { return }
        await handle(destination: destination)
    }

    private var linkNumber = 0
    private var postponedLink: AppDestination?

    /// iOS closed the app while a word was being typed: open the editor again with that text.
    func reopenUnsavedWord() {
        guard let unsaved = drafts.latest, NotificationInbox.shared.pendingDestination == nil,
              !onboarding.isPresented, !router.isCovered, router.path.isEmpty else { return }
        if let id = unsaved.cardID, library.card(id: id) != nil {
            router.presentEditor(.edit(id))
        } else {
            if unsaved.cardID != nil {
                // The word itself is gone, the text is not.
                drafts.detach(unsaved.id)
            }
            router.presentEditor(.new(stackID: unsaved.draft.stackID))
        }
    }

    var isReviewOpenInAnotherWindow: Bool { !services.reviewsOpen(besides: self).isEmpty }

    /// The link that waited for the editor to close.
    func openPostponedLink() {
        guard let destination = postponedLink else { return }
        let number = linkNumber
        Task {
            // The next cover can open only after the editor is gone.
            try? await Task.sleep(for: .milliseconds(600))
            // A newer link wins. While something else is open, like the review of the saved word, it waits on.
            guard number == linkNumber, !router.keepsLinksWaiting else { return }
            await handle(destination: destination)
        }
    }

    func handle(destination: AppDestination) async {
        linkNumber += 1
        let number = linkNumber
        postponedLink = nil
        // Typed text comes first: the learner stays in the editor, the link opens when the editor closes.
        guard !router.hasUnsavedText else {
            postponedLink = destination
            router.showToast("Save or close this word first. What you tapped opens right after.")
            return
        }
        if case .review = destination, router.reviewLaunch != nil || router.practice != nil { return }
        if router.closeCovers() {
            // The next cover can open only after the previous one is gone.
            try? await Task.sleep(for: .milliseconds(600))
            // A newer link wins, and so does text typed meanwhile.
            guard number == linkNumber, !router.hasUnsavedText else { return }
        }
        switch destination {
        case .settings:
            router.popToRoot()
            router.push(.settings)
        case .widgets:
            router.popToRoot()
            router.push(.widgets)
        case .reminders:
            router.popToRoot()
            router.push(.reminders)
        case .importFile(let url):
            router.fileToImport = url
            router.popToRoot()
            router.push(.importExport)
        case .words(let stackID, let wordSetID):
            router.popToRoot()
            filter = .all
            searchText = ""
            // Without a stack the link shows all words, as the widget does.
            selectedStackID = nil
            if let stackID {
                if let stack = library.stack(id: stackID) {
                    selectedStackID = stack.id
                } else {
                    router.showToast("That stack is no longer available. Showing all stacks.")
                }
            }
            if wordSetID != nil {
                shownWordSetID = wordSetID
                if shownWordSet == nil {
                    shownWordSetID = nil
                    router.showToast("That word set is no longer available. Showing all words.")
                }
            }
        case .card(let id):
            guard let card = library.card(id: id), let stack = card.stack else {
                router.popToRoot()
                router.showToast("That word is no longer in your library.")
                return
            }
            router.popToRoot()
            selectedStackID = stack.id
            router.presentEditor(.edit(card.id))
        case .review(let stackID):
            var effectiveScopeID = stackID
            if let stackID {
                if let stack = library.stack(id: stackID) {
                    selectedStackID = stack.id
                } else {
                    router.showToast("That stack is no longer available. Showing all stacks.")
                    selectedStackID = nil
                    effectiveScopeID = nil
                }
            }
            startReview(scopeID: effectiveScopeID)
        }
    }

    func startReview(scopeID: UUID?, singleCardID: UUID? = nil) {
        // Go on with an unfinished review of these words instead of ending it.
        if singleCardID == nil, let session = review.unfinishedReview(
            scopeID: scopeID,
            besides: services.reviewsOpen(besides: self)
        ) {
            router.reviewLaunch = ReviewLaunch(id: session.id)
            return
        }
        switch review.requestReview(
            scopeID: scopeID,
            singleCardID: singleCardID,
            keeping: services.reviewsOpen(besides: self)
        ) {
        case .started(let id):
            router.reviewLaunch = ReviewLaunch(id: id)
        case .needsScope(let stacks):
            router.scopePicker = ScopePickerState(stacks: stacks)
        case .empty(let nextDueAt):
            router.popToRoot()
            if let nextDueAt {
                router.showToast(
                    L10n.format("All caught up. Next review %@.", L10n.dateTime(nextDueAt)),
                    secondText: L10n.text("This pause is on purpose: right after an answer the word is still fresh in your memory. Recalling it later works better."),
                    action: ToastAction(title: "Cram") { [weak self] in self?.startPractice(scopeID.map(PracticeScope.stack) ?? .all) }
                )
            } else if let stack = library.stackWithNewWordsSwitchedOff(scopeID: scopeID) {
                router.showToast(
                    L10n.format("New words are switched off in “%@”: its daily limit is 0.", stack.displayName),
                    action: ToastAction(title: "Change") { [router] in router.push(.stackSettings(stack.id)) }
                )
            } else {
                router.showToast("All caught up. Add a word to keep going.")
            }
        case .failure(let message):
            router.showToast(message)
        }
    }

    /// Own word sets serve widgets and Practice.
    @discardableResult
    func createWordSet(name: String, cardIDs: [UUID]) -> WidgetWordSet {
        let set = WidgetWordSet(name: name, cardIDs: cardIDs)
        preferences.preferences.widgetWordSets.append(set)
        maintenance.publishSnapshot()
        return set
    }

    func newWordSet() -> WordSetEditing {
        let count = preferences.preferences.widgetWordSets.count
        return WordSetEditing(set: createWordSet(name: L10n.format("Word set %lld", count + 1), cardIDs: []), isNew: true)
    }

    func deleteWordSet(_ id: UUID) {
        preferences.preferences.deleteWordSet(id)
        maintenance.publishSnapshot()
    }

    func startPractice(_ scope: PracticeScope) {
        router.practice = PracticeLaunch(scope: scope)
    }

    /// What the Words screen shows now.
    private var practiceScope: PracticeScope {
        if let shownWordSet { return .wordSet(shownWordSet.id) }
        return selectedScopeID().map(PracticeScope.stack) ?? .all
    }

    func startPractice() { startPractice(practiceScope) }

    func selectedScopeID() -> UUID? {
        library.stack(id: selectedStackID)?.id
    }

    func selectedStack() -> VocabularyStack? {
        library.stack(id: selectedStackID) ?? library.defaultStack()
    }

    /// The newest review left unfinished, unless another window shows it.
    func unfinishedReview() -> ReviewSession? {
        review.latestActiveSession(besides: services.reviewsOpen(besides: self))
    }

    /// Switches the in-app language everywhere: views, messages made by services, and widgets.
    func setLanguage(_ language: AppLanguage) {
        preferences.preferences.language = language
        L10n.language = language
        L10n.applyToSystem(language)
        maintenance.publishSnapshot()
        // Scheduled reminders carry their text; reschedule them in the new language.
        Task { await reminders.reconcile() }
    }

    func localized(_ key: String) -> String {
        L10n.string(key, language: preferences.preferences.language)
    }

    func createOrEditReviewCard() {
        router.presentEditor(.new(stackID: selectedScopeID() ?? library.defaultStack()?.id))
    }
}
