import Foundation
import SwiftData
import UIKit

/// What every window of the app shares: the library, the settings and the services that work on them.
@MainActor
final class AppServices {
    let container: ModelContainer
    let modelContext: ModelContext
    let preferences: PreferencesStore
    let drafts: DraftStore
    let haptics: HapticsService
    let sound: WordSoundService
    let voice: WordVoice
    let maintenance: MaintenanceService
    let library: LibraryService
    let review: ReviewService
    let practice: PracticeService
    let practiceAccess: PracticeAccess
    let topicSets: TopicSets
    let stackFills: StackFills
    let games: GameStore
    let reminders: ReminderService
    let liveWords: LiveWordsService
    let watch: WatchLink
    let purchasing: SupportPurchasing
    let ageSignal = AgeSignal()

    /// In any window: one screen by itself per start is enough.
    var hasShownNews = false
    private var didBootstrap = false
    private weak var firstOnboarding: OnboardingStore?
    private let usageTracker: AppUsageTracker
    /// The window of Apple cannot be shown everywhere.
    let asksForRating: Bool
    let inbox: NotificationInbox
    /// False when the file could be opened, but not read or written.
    let isLibraryReady: Bool
    let lockScreenUsage: () -> LockScreenUsage

    init(
        container: ModelContainer,
        defaults: UserDefaults = .standard,
        clock: DateProviding = SystemClock(),
        calendar: Calendar = .autoupdatingCurrent,
        snapshotStore: WidgetSnapshotStore = .shared,
        notifications: NotificationCenterAdapter? = nil,
        purchasing: SupportPurchasing? = nil,
        practiceStore: PracticePurchasing? = nil,
        topicSets: TopicSets? = nil,
        stackFills: StackFills? = nil,
        asksForRating: Bool = !DebugLaunch.has("-UITestInMemory") && !DebugLaunch.hostsUnitTests,
        inbox: NotificationInbox? = nil,
        lockScreenUsage: @escaping () -> LockScreenUsage = { .load() }
    ) {
        self.inbox = inbox ?? .shared
        self.lockScreenUsage = lockScreenUsage
        self.asksForRating = asksForRating
        usageTracker = AppUsageTracker(clock: clock)
        self.container = container
        modelContext = container.mainContext

        let resetPreferences = DebugLaunch.has("-UITestResetPreferences")
        preferences = PreferencesStore(defaults: defaults, reset: resetPreferences)
        drafts = DraftStore(defaults: defaults, reset: resetPreferences)
        if resetPreferences {
            // A fresh install has never handed a language to iOS.
            UserDefaults.standard.removeObject(forKey: L10n.systemLanguagesKey)
            UserDefaults.standard.removeObject(forKey: L10n.handedToSystemKey)
        }
        // UI tests choose the in-app language while the device stays in English.
        if let language = DebugLaunch.value(of: "-DebugLanguage").flatMap(AppLanguage.init) {
            preferences.preferences.language = language
        }
        if DebugLaunch.hostsUnitTests {
            // They check English text and must not touch the app's language settings.
            L10n.language = .english
        } else {
            let language = L10n.syncWithSystem(preferences.preferences.language)
            if language != preferences.preferences.language {
                preferences.preferences.language = language
            }
            L10n.language = language
        }
        haptics = HapticsService(preferences: preferences)
        sound = WordSoundService(device: Self.soundDevice())
        voice = WordVoice(preferences: preferences, sound: sound)
        maintenance = MaintenanceService(
            modelContext: modelContext, preferences: preferences, clock: clock, calendar: calendar, snapshotStore: snapshotStore
        )
        WidgetSnapshotStore.removeOldCopy()
        library = LibraryService(modelContext: modelContext, preferences: preferences, maintenance: maintenance, clock: clock)
        review = ReviewService(
            modelContext: modelContext,
            preferences: preferences,
            library: library,
            maintenance: maintenance,
            clock: clock,
            calendar: calendar
        )
        practice = PracticeService(modelContext: modelContext, clock: clock)
        let maintenance = maintenance
        practiceAccess = PracticeAccess(
            store: practiceStore ?? Self.practiceStore(), defaults: defaults, clock: clock, calendar: { maintenance.calendar }, reset: resetPreferences
        )
        self.topicSets = topicSets ?? Self.makeTopicSets(defaults: defaults, reset: resetPreferences)
        self.stackFills = stackFills ?? StackFills(
            sets: self.topicSets, file: DebugLaunch.hostsUnitTests || DebugLaunch.has("-UITestInMemory") ? nil : StackFills.defaultFile
        )
        self.stackFills.hasCard = { [library] item, stackID in
            // A library that cannot be read right now has not lost its cards.
            guard let found = try? library.findCard(id: item.id) as VocabularyCard?? else { return true }
            guard let card = found, card.stack?.id == stackID else { return false }
            return card.word == item.asked.word && card.translation == item.asked.translation
        }
        games = GameStore(file: DebugLaunch.hostsUnitTests || DebugLaunch.has("-UITestInMemory") ? nil : GameStore.defaultFile)
        library.games = games
        practice.onBegin = { [practiceAccess] in practiceAccess.practiceBegan() }
        reminders = ReminderService(
            preferences: preferences, maintenance: maintenance, notifications: notifications, clock: clock, calendar: calendar
        )
        liveWords = LiveWordsService(maintenance: maintenance)
        watch = WatchLink(maintenance: maintenance)
        self.purchasing = purchasing ?? Self.supportStore()

        isLibraryReady = SeedService.prepare(context: modelContext, preferences: preferences)
        if DebugLaunch.has("-DebugDark") { preferences.preferences.appearance = .dark }

        maintenance.onPublicationEnded = { [weak self] in
            guard let self else { return }
            // After a failure the file still holds the old words, and asking for it would publish again without end.
            if !self.maintenance.publicationFailed { self.watch.wordsChanged() }
            Task.withBackgroundTime {
                await self.reminders.reconcile()
                await self.liveWords.refresh()
            }
        }
    }

    /// The onboarding of a new install comes in one window only: two would write over each other's words.
    func makeOnboarding() -> OnboardingStore {
        let store = OnboardingStore()
        // Asked before the onboarding can be skipped: after that a new learner looks like one who updated.
        if store.isPresented { _ = WhatsNew.shouldShow() }
        if firstOnboarding?.isPresented == true { store.isPresented = false } else { firstOnboarding = store }
        return store
    }

    private static func soundDevice() -> WordSoundDevice? {
        #if DEBUG
        // -DebugSound granted|ask|denied: no microphone, no noise.
        if let state = DebugLaunch.value(of: "-DebugSound") {
            return PreviewWordSoundDevice(microphoneAccess: state == "ask" ? .notAsked : state == "denied" ? .denied : .granted)
        }
        #endif
        return nil
    }

    private static func practiceStore() -> PracticePurchasing {
        #if DEBUG
        // StoreKit belongs to the tests alone: used before their session exists, it stays with the real App Store.
        if DebugLaunch.hostsUnitTests { return PreviewPracticeStore() }
        // -DebugPracticeStore ok|offline|pending|restorable|owned
        if let state = DebugLaunch.value(of: "-DebugPracticeStore") {
            let store = PreviewPracticeStore()
            store.isReachable = state != "offline"
            if state == "pending" { store.outcome = .pending }
            if state == "restorable" { store.restorable = [.forever] }
            if state == "owned" { store.tariffs = [.forever] }
            return store
        }
        #endif
        return StoreKitPracticeStore()
    }

    private static func makeTopicSets(defaults: UserDefaults, reset: Bool) -> TopicSets {
        #if DEBUG
        // -DebugTopicSets ok|slow|offline|senseless|down|over|month|subscribed|closed|own: no App Store, no internet.
        let state = DebugLaunch.value(of: "-DebugTopicSets")
        if state != nil || DebugLaunch.hostsUnitTests || DebugLaunch.has("-UITestInMemory") {
            let store = PreviewTopicStore(), service = PreviewTopicSetService()
            if state == nil || state == "closed" { store.country = "CHN" }
            // Only the learner's own AI.
            if state == "own" { store.country = "RUS" }
            if state == "subscribed" || state == "month" { store.isOwned = true }
            if state == "slow" { service.delay = .seconds(600) }
            if state == "offline" { service.error = .offline }
            if state == "senseless" { service.error = .notUnderstood }
            if state == "down" { service.error = .unavailable }
            if state == "over" {
                service.used = TopicSets.freeSets
                service.usedCards = TopicSets.freeCards
            }
            if state == "month" {
                service.paid = TopicSets.setsAMonth
                service.paidCards = TopicSets.cardsAMonth
            }
            let sets = TopicSets(store: store, service: service, parent: PreviewParent(), defaults: defaults, reset: reset)
            if DebugLaunch.has("-DebugTopicSetsOpen") {
                sets.answer(.adult)
                sets.agree()
            }
            return sets
        }
        #endif
        return TopicSets(
            store: StoreKitTopicStore(), service: RemoteTopicSetService(), parent: SystemParentAsking(),
            defaults: defaults, reset: reset
        )
    }

    private static func supportStore() -> SupportPurchasing {
        #if DEBUG
        if DebugLaunch.hostsUnitTests || DebugLaunch.has("-DebugSupportPreview") { return PreviewSupportService() }
        #endif
        return StoreKitSupportService()
    }

    /// Launch work for the whole app. It runs once, however many windows open.
    /// True for the window that did it.
    func bootstrap() async -> Bool {
        guard !didBootstrap else { return false }
        didBootstrap = true
        maintenance.refresh()
        let stackIDs = Set(maintenance.stacks().map(\.id))
        preferences.reconcile(validStackIDs: stackIDs)
        // Without stacks the library could not be read.
        if !stackIDs.isEmpty, let main = library.defaultStack() { stackFills.bringBackWords(from: stackIDs, to: main.id) }
        review.repairIfNeeded()
        practice.endInterrupted()
        if !preferences.preferences.speech.words.isEmpty { preferences.forgetVoices(except: library.knownCardIDs) }
        // Reminders wait on iOS notification settings, which can answer late; launch work must not wait for them.
        Task { await reminders.reconcile() }
        return true
    }

    // MARK: Windows

    private struct Window {
        weak var app: AppEnvironment?
    }

    private var openWindows: [Window] = []
    private weak var frontWindow: AppEnvironment?

    private var windows: [AppEnvironment] { openWindows.compactMap(\.app) }

    func windowDidOpen(_ window: AppEnvironment) {
        openWindows.removeAll { $0.app == nil || $0.app === window }
        openWindows.append(Window(app: window))
        if frontWindow == nil { frontWindow = window }
        // The window in use hears it, whichever was opened last.
        stackFills.onReady = { [weak self] in (self?.frontWindow ?? self?.windows.last)?.stackIsFilled($0) }
    }

    func windowDidBecomeActive(_ window: AppEnvironment) {
        frontWindow = window
        usageTracker.start()
    }

    /// Time in the app runs while at least one window is in use.
    func windowDidBecomeInactive() {
        guard !windows.contains(where: \.isActive), let interval = usageTracker.stop() else { return }
        maintenance.addAppUsage(from: interval.start, to: interval.end)
    }

    /// Reviews shown in other windows. This window neither continues nor ends them.
    func reviewsOpen(besides window: AppEnvironment) -> Set<UUID> {
        Set(windows.filter { $0 !== window }.compactMap { $0.router.reviewLaunch?.id })
    }

    /// A tapped notification opens in the window used last.
    func startDeliveringNotifications() {
        inbox.startDelivering { [weak self] destination in
            guard let window = self?.frontWindow ?? self?.windows.last else { return }
            Task { await window.handle(destination: destination) }
        }
    }

    func currentAppUsageInterval(now: Date = Date()) -> AppUsageInterval? {
        usageTracker.liveInterval(now: now)
    }
}
