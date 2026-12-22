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
    let maintenance: MaintenanceService
    let library: LibraryService
    let review: ReviewService
    let practice: PracticeService
    let practiceAccess: PracticeAccess
    let reminders: ReminderService
    let purchasing: SupportPurchasing

    private var didBootstrap = false
    private weak var firstOnboarding: OnboardingStore?
    private let usageTracker = AppUsageTracker()

    init(container: ModelContainer, defaults: UserDefaults = .standard) {
        self.container = container
        modelContext = container.mainContext

        #if DEBUG
        let resetPreferences = ProcessInfo.processInfo.arguments.contains("-UITestResetPreferences")
        #else
        let resetPreferences = false
        #endif
        preferences = PreferencesStore(defaults: defaults, reset: resetPreferences)
        drafts = DraftStore(defaults: defaults, reset: resetPreferences)
        #if DEBUG
        if resetPreferences {
            // A fresh install has never handed a language to iOS.
            UserDefaults.standard.removeObject(forKey: L10n.systemLanguagesKey)
            UserDefaults.standard.removeObject(forKey: L10n.handedToSystemKey)
        }
        // UI tests: choose the in-app language while the device stays in English.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-DebugLanguage"), arguments.indices.contains(index + 1),
           let language = AppLanguage(rawValue: arguments[index + 1]) {
            preferences.preferences.language = language
        }
        #endif
        #if DEBUG
        // Hosting unit tests: they check English text and must not touch the app's language settings.
        let isHostingUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        let isHostingUnitTests = false
        #endif
        if isHostingUnitTests {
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
        maintenance = MaintenanceService(modelContext: modelContext, preferences: preferences)
        library = LibraryService(modelContext: modelContext, preferences: preferences, maintenance: maintenance)
        review = ReviewService(
            modelContext: modelContext,
            preferences: preferences,
            library: library,
            maintenance: maintenance
        )
        practice = PracticeService(modelContext: modelContext)
        let maintenance = maintenance
        practiceAccess = PracticeAccess(
            store: Self.practiceStore(), defaults: defaults, calendar: { maintenance.calendar }, reset: resetPreferences
        )
        practice.onBegin = { [practiceAccess] in practiceAccess.practiceBegan() }
        reminders = ReminderService(preferences: preferences, maintenance: maintenance)
        #if DEBUG
        purchasing = ProcessInfo.processInfo.arguments.contains("-DebugSupportPreview")
            ? PreviewSupportService()
            : StoreKitSupportService()
        #else
        purchasing = StoreKitSupportService()
        #endif

        let seed = SeedService.prepare(context: modelContext, preferences: preferences)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-DebugDark") {
            preferences.preferences.appearance = .dark
        }
        #endif
        if let seedError = seed.error {
            maintenance.lastError = seedError
        }

        maintenance.onSnapshotPublished = { [weak self] in
            guard let self else { return }
            Task.finishingInBackground {
                await self.reminders.reconcile()
            }
        }
    }

    /// The onboarding of a new install comes in one window only: two would write over each other's words.
    func makeOnboarding() -> OnboardingStore {
        let store = OnboardingStore()
        if firstOnboarding?.isPresented == true { store.isPresented = false } else { firstOnboarding = store }
        return store
    }

    private static func soundDevice() -> WordSoundDevice? {
        #if DEBUG
        // -DebugSound granted|ask|denied: no microphone, no noise.
        let arguments = ProcessInfo.processInfo.arguments
        if let state = arguments.firstIndex(of: "-DebugSound").flatMap({ arguments.dropFirst($0 + 1).first }) {
            return PreviewWordSoundDevice(microphoneAccess: state == "ask" ? .notAsked : state == "denied" ? .denied : .granted)
        }
        #endif
        return nil
    }

    private static func practiceStore() -> PracticePurchasing {
        #if DEBUG
        // -DebugPracticeStore ok|offline|pending|restorable
        let arguments = ProcessInfo.processInfo.arguments
        if let state = arguments.firstIndex(of: "-DebugPracticeStore").flatMap({ arguments.dropFirst($0 + 1).first }) {
            let store = PreviewPracticeStore()
            store.isReachable = state != "offline"
            if state == "pending" { store.outcome = .pending }
            if state == "restorable" { store.restorable = [.forever] }
            return store
        }
        #endif
        return StoreKitPracticeStore()
    }

    /// Launch work for the whole app. It runs once, however many windows open.
    /// True for the window that did it.
    func bootstrap() async -> Bool {
        guard !didBootstrap else { return false }
        didBootstrap = true
        maintenance.refresh()
        let stackIDs = Set(maintenance.stacks().map(\.id))
        preferences.reconcile(validStackIDs: stackIDs)
        await review.repairIfNeeded()
        practice.endInterrupted()
        // Reminders wait on iOS notification settings, which can answer late; launch work must not wait for them.
        Task { await reminders.refreshAndReconcile() }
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
        NotificationInbox.shared.startDelivering { [weak self] destination in
            guard let window = self?.frontWindow ?? self?.windows.last else { return }
            Task { await window.handle(destination: destination) }
        }
    }

    func currentAppUsageSeconds(now: Date = Date()) -> Double {
        usageTracker.liveSeconds(now: now)
    }

    func currentAppUsageInterval(now: Date = Date()) -> AppUsageInterval? {
        usageTracker.liveInterval(now: now)
    }
}

extension ReviewService {
    func repairIfNeeded() async {
        for session in activeSessions() {
            recoverAfterRelaunch(session)
            repair(session)
        }
        try? modelContext.save()
    }
}
