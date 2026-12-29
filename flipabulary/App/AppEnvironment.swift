import Foundation
import SwiftUI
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
    @ObservationIgnored private(set) var ratingRequestTask: Task<Void, Never>?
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

    var voice: WordVoice { services.voice }

    /// What the learner's stacks teach, the largest first.
    var learnedLanguages: [TopicLanguage] {
        var counts: [TopicLanguage: Int] = [:]
        for stack in library.stacks() {
            if let code = stack.wordLanguageCode { counts[TopicLanguage(code: code), default: 0] += stack.cards.count }
        }
        return counts.keys.sorted { (one: TopicLanguage, other: TopicLanguage) -> Bool in
            let first = counts[one] ?? 0, second = counts[other] ?? 0
            return first == second ? one.name() < other.name() : first > second
        }
    }

    func heard(_ card: VocabularyCard) -> HeardWord {
        HeardWord(
            id: card.id, word: card.word, stackID: card.stack?.id, languageCode: card.stack?.wordLanguageCode, recording: card.recording,
            choice: preferences.preferences.speech.words[card.id]
        )
    }

    /// A tap on the speaker. What stands in the way is asked where the speaker is.
    func toggleVoice(_ word: HeardWord, slowly: Bool = false, problem: Binding<SpeechProblem?>) {
        Task { problem.wrappedValue = await voice.toggle(word, slowly: slowly) ?? problem.wrappedValue }
    }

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
    var liveWords: LiveWordsService { services.liveWords }
    var purchasing: SupportPurchasing { services.purchasing }

    init(services: AppServices) {
        self.services = services
        selectedStackID = services.preferences.preferences.selectedStackID
        filter = services.preferences.preferences.filter
    }

    /// Everything a new window does by itself, in this order.
    func start() async {
        await bootstrap()
        try? await Task.sleep(for: .milliseconds(450))
        // An unsaved word goes first, What's New waits for the next launch.
        reopenUnsavedWord()
        showWhatsNewIfNeeded()
        services.startDeliveringNotifications()
    }

    func bootstrap() async {
        services.windowDidOpen(self)
        if UIApplication.shared.applicationState == .active { becomeActive() }
        let isFirstWindow = await services.bootstrap()
        dropMissingStack()
        #if DEBUG
        guard isFirstWindow else { return }
        try? await Task.sleep(for: .milliseconds(1_200))
        openDebugRoute()
        #endif
    }

    /// The next cover can open only after the onboarding has gone.
    func onboardingDidClose() {
        switch onboarding.exit {
        case .look: openPostponedLink()
        // The link opens when the editor closes.
        case .addWord: router.presentEditor(.new(stackID: library.defaultStack()?.id))
        // As with the editor.
        case .topicSet: openTopicSets()
        case .ownAI: router.path = [.ownAI]
        case .importList:
            // A file shared with the app meanwhile is the list that was meant.
            if case .importFile? = postponedLink { openPostponedLink() } else {
                postponedLink = nil
                router.path = [.importExport]
            }
        }
    }

    /// Once after an update. When a link has already opened something, the screen waits for the next launch.
    func showWhatsNewIfNeeded() {
        if DebugLaunch.has("-UITestInMemory") {
            router.whatsNewVisible = DebugLaunch.has("-UITestWhatsNew")
            return
        }
        guard WhatsNew.shouldShow(), services.inbox.pendingDestination == nil, isMainScreenFree else { return }
        WhatsNew.markSeen()
        services.hasShownNews = true
        router.whatsNewVisible = true
    }

    /// Called when a finished review is closed from its summary. The rating prompt waits a moment and
    /// appears only on an uncovered main screen.
    func reviewSummaryDidClose(_ session: ReviewSession) {
        // One window by itself per start is enough.
        guard !services.hasShownNews, session.goodCount > 0,
              session.status == .completed,
              session.queue().presentations.allSatisfy({ $0.gradedAt != nil }) else { return }
        ratingRequestTask?.cancel()
        ratingRequestTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if await !self.requestRatingIfAppropriate() { await self.offerDonationIfAppropriate() }
        }
    }

    /// Nothing covers the words, and no other screen is open.
    var isMainScreenFree: Bool {
        !onboarding.isPresented && !router.isCovered && !router.listAsks && router.path.isEmpty
    }

    /// True when the request was made.
    private func requestRatingIfAppropriate() async -> Bool {
        guard services.asksForRating else { return false }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        func mayAsk(days: Int, learned: Int) -> Bool {
            let last = preferences.preferences.lastRatingRequest
            return isActive && isMainScreenFree && RatingRequestRule.shouldAsk(
                daysReviewed: days, learnedWords: learned,
                lastRequestDate: last?.date, lastRequestVersion: last?.version,
                currentVersion: version, now: maintenance.clock.now
            )
        }
        // When the last request still blocks, no count can make the rule true; skip reading the library.
        guard mayAsk(days: RatingRequestRule.minimumDays, learned: RatingRequestRule.minimumLearnedWords) else { return false }
        let learned = await library.learnedWordCount()
        let isEnough = learned >= RatingRequestRule.minimumLearnedWords
        let days = isEnough ? 0 : await library.reviewedDayCount(calendar: maintenance.calendar)
        guard mayAsk(days: days, learned: learned) else { return false }
        // The system does not tell whether the window came, so the request is recorded now.
        preferences.preferences.lastRatingRequest = RatingRequestRecord(date: maintenance.clock.now, version: version)
        ratingRequestTrigger += 1
        return true
    }

    private func offerDonationIfAppropriate() async {
        // Asked once: skip reading the library and the purchases ever after.
        guard isActive, isMainScreenFree, preferences.preferences.lastDonationOffer == nil else { return }
        let now = maintenance.clock.now
        let usesLockScreen = DonationOfferRule.usesLockScreen(services.lockScreenUsage(), now: now, calendar: maintenance.calendar)
        let learned = await library.learnedWordCount(limit: .max)
        guard usesLockScreen || learned >= DonationOfferRule.minimumLearnedWords else { return }
        let hasPaid = await purchasing.hasPaid()
        guard isActive, isMainScreenFree, DonationOfferRule.shouldOffer(
            learnedWords: learned,
            usesLockScreen: usesLockScreen,
            hasPaid: hasPaid || services.practiceAccess.isUnlocked,
            lastOffer: preferences.preferences.lastDonationOffer,
            lastRatingRequest: preferences.preferences.lastRatingRequest?.date,
            now: now,
            calendar: maintenance.calendar
        ) else { return }
        preferences.preferences.lastDonationOffer = now
        router.donationOffer = DonationOffer(learnedWords: usesLockScreen ? nil : learned)
    }

    private func becomeActive() {
        isActive = true
        // Of two windows the one in use tells it.
        voice.onFailure = { [router] in router.showToast($0) }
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
        await reminders.reconcile()
        await liveWords.refresh()
    }

    func didBecomeInactive() {
        isActive = false
        services.stackFills.appWasLeft()
        services.windowDidBecomeInactive()
        if let launch = router.reviewLaunch, let session = review.session(id: launch.id) {
            review.pause(session)
        }
    }

    func handleTimeChange() async {
        maintenance.refresh()
        await reminders.reconcile()
        await liveWords.refresh()
    }

    func handle(url: URL) async {
        if let destination = AppDestination.parse(url) { await handle(destination: destination) }
    }

    private var linkNumber = 0
    private var postponedLink: AppDestination?

    /// iOS closed the app while a word was being typed: open the editor again with that text.
    func reopenUnsavedWord() {
        guard let unsaved = drafts.latest, services.inbox.pendingDestination == nil, isMainScreenFree else { return }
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
    @discardableResult
    func openPostponedLink() -> Task<Void, Never>? {
        guard let destination = postponedLink else { return nil }
        let number = linkNumber
        return Task {
            // The next cover can open only after the editor is gone.
            try? await Task.sleep(for: .milliseconds(600))
            // A newer link wins. While something else is open, like the review of the saved word, it waits on.
            guard number == linkNumber, !router.keepsLinksWaiting, !onboarding.isPresented else { return }
            await handle(destination: destination)
        }
    }

    func handle(destination: AppDestination) async {
        linkNumber += 1
        let number = linkNumber
        postponedLink = nil
        // Nothing opens under the onboarding.
        guard !onboarding.isPresented else { return postponedLink = destination }
        // Typed text comes first: the learner stays in the editor, the link opens when the editor closes.
        guard !router.hasUnsavedText else {
            postponedLink = destination
            router.showToast("Save or close this word first. What you tapped opens right after.")
            return
        }
        if case .review = destination, router.reviewLaunch != nil || router.practice != nil || router.game != nil { return }
        if router.closeCovers() {
            // The next cover can open only after the previous one is gone.
            try? await Task.sleep(for: .milliseconds(600))
            // A newer link wins, and so does text typed meanwhile.
            guard number == linkNumber, !router.hasUnsavedText else { return }
        }
        switch destination {
        case .settings: router.path = [.settings]
        case .widgets: router.path = [.widgets]
        case .lockScreen: router.path = [.lockScreen(.overview)]
        case .newWord:
            router.popToRoot()
            router.presentEditor(.new(stackID: library.defaultStack()?.id))
        case .reminders: router.path = [.reminders]
        case .importFile(let url):
            router.fileToImport = url
            router.path = [.importExport]
        case .words(let stackID, let wordSetID):
            // Without a stack the link shows all words, as the widget does.
            showWords(stackID: existing(stackID))
            guard let wordSetID else { return }
            if preferences.preferences.widgetWordSet(id: wordSetID) != nil {
                shownWordSetID = wordSetID
            } else {
                router.showToast("That word set is no longer available. Showing all words.")
            }
        case .card(let id):
            router.popToRoot()
            guard let card = library.card(id: id), let stack = card.stack else {
                return router.showToast("That word is no longer in your library.")
            }
            selectedStackID = stack.id
            router.presentEditor(.edit(card.id))
        case .review(let stackID):
            // The words of a deleted stack are gone; a review of all the others was not asked for.
            if let stackID, library.stack(id: stackID) == nil { return showWords(stackID: existing(stackID)) }
            if stackID != nil { selectedStackID = stackID }
            startReview(scopeID: stackID)
        }
    }

    /// The stack of a link, nil for all. One that was deleted is told about.
    private func existing(_ stackID: UUID?) -> UUID? {
        guard let stackID, library.stack(id: stackID) == nil else { return stackID }
        router.showToast("That stack is no longer available. Showing all stacks.")
        return nil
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

    /// Words by topic, with the languages of the stack on the screen.
    func openTopicSets(inNewStack: Bool = false) {
        let stack = selectedStackID.flatMap { library.stack(id: $0) }
        services.topicSets.prepareRequest(
            wordLanguage: stack?.wordLanguageCode, translationLanguage: stack?.translationLanguageCode,
            interface: OnboardingSample.interfaceLanguage.rawValue,
            place: inNewStack ? .newStack : .open(stack?.id == library.defaultStack()?.id ? nil : stack?.id)
        )
        router.topicSetVisible = true
    }

    /// The same topic again if the stack was made by one.
    func addWordsByTopic(to stack: VocabularyStack) {
        if offersMoreWords(for: stack.id) { return openMoreWords(for: stack.id) }
        services.topicSets.prepareRequest(
            wordLanguage: stack.wordLanguageCode, translationLanguage: stack.translationLanguageCode,
            interface: OnboardingSample.interfaceLanguage.rawValue, place: .sameStack(stack.id)
        )
        router.topicSetVisible = true
    }

    /// The words waiting for the AI go where the cards go.
    func deleteStack(_ stack: VocabularyStack, mode: StackDeletionMode) -> Result<Void, LibraryWriteError> {
        let id = stack.id
        return library.deleteStack(stack, mode: mode).map { _ in
            services.stackFills.stackIsGone(id, movedTo: mode == .moveCardsToDefault ? library.defaultStack()?.id : nil)
            dropMissingStack()
            if router.path.last == .stackSettings(id) { router.path.removeLast() }
        }
    }

    /// Languages of the stack or of the last set, when none were chosen here yet.
    var preparedOwnAI: OwnAIRequest {
        let sets = services.topicSets, stack = selectedStack()
        var request = sets.ownAI
        if request.learned == nil { request.learned = stack?.wordLanguageCode.map(TopicLanguage.init(code:)) ?? sets.request.learned }
        if request.translation == nil {
            let native = TopicLanguage(code: OnboardingSample.interfaceLanguage.rawValue)
            request.translation = stack?.translationLanguageCode.map(TopicLanguage.init(code:)) ?? sets.request.translation
                ?? (request.learned == native ? nil : native)
        }
        return request
    }

    /// Offered when everything of a stack made by topic is repeated.
    func offersMoreWords(for stackID: UUID?) -> Bool {
        guard let stackID, services.topicSets.isOffered, services.topicSets.topic(of: stackID) != nil else { return false }
        return library.stack(id: stackID) != nil
    }

    /// The texts have come while the learner was elsewhere.
    func stackIsFilled(_ stackID: UUID) {
        guard router.stackFill?.id != stackID, let run = services.stackFills.run(of: stackID) else { return }
        router.showToast(L10n.format("%lld cards are ready to be checked.", run.items.count), action: ToastAction(title: "Check") { [weak self] in
            guard let self, !self.router.isCovered else { return }
            self.router.stackFill = StackFillLaunch(id: stackID)
        })
    }

    func openMoreWords(for stackID: UUID) {
        services.topicSets.prepareMore(for: stackID)
        router.topicSetVisible = true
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
}
