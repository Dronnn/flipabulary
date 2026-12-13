import Foundation
import Observation
import SwiftData
import UIKit

@MainActor
@Observable
final class AppEnvironment {
    let container: ModelContainer
    let modelContext: ModelContext
    let preferences: PreferencesStore
    let haptics: HapticsService
    let maintenance: MaintenanceService
    let library: LibraryService
    let review: ReviewService
    let reminders: ReminderService
    let purchasing: SupportPurchasing
    let router: AppRouter
    let notificationInbox: NotificationInbox
    let onboarding: OnboardingStore

    private(set) var didBootstrap = false
    @ObservationIgnored private let usageTracker = AppUsageTracker()

    init(container: ModelContainer) {
        self.container = container
        modelContext = container.mainContext

        #if DEBUG
        let resetPreferences = ProcessInfo.processInfo.arguments.contains("-UITestResetPreferences")
        #else
        let resetPreferences = false
        #endif
        preferences = PreferencesStore(reset: resetPreferences)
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
        maintenance = MaintenanceService(modelContext: modelContext, preferences: preferences)
        library = LibraryService(modelContext: modelContext, preferences: preferences, maintenance: maintenance)
        review = ReviewService(
            modelContext: modelContext,
            preferences: preferences,
            library: library,
            maintenance: maintenance
        )
        reminders = ReminderService(preferences: preferences, maintenance: maintenance)
        #if DEBUG
        purchasing = ProcessInfo.processInfo.arguments.contains("-DebugSupportPreview")
            ? PreviewSupportService()
            : StoreKitSupportService()
        #else
        purchasing = StoreKitSupportService()
        #endif
        router = AppRouter()
        notificationInbox = .shared
        onboarding = OnboardingStore()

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

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        if UIApplication.shared.applicationState == .active {
            startAppUsage()
        }
        maintenance.refresh()
        let stackIDs = Set(maintenance.stacks().map(\.id))
        preferences.reconcile(validStackIDs: stackIDs)
        await review.repairIfNeeded()
        // Reminders wait on iOS notification settings, which can answer late; launch work must not wait for them.
        Task { await reminders.refreshAndReconcile() }
        #if DEBUG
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
            router.push(.learningRules)
        case "widgets":
            router.push(.widgets)
        case "reminders":
            router.push(.reminders)
        case "stacks":
            router.push(.stacks)
        case "stackSettings":
            if let stack = library.selectedStack() ?? library.defaultStack() {
                router.push(.stackSettings(stack.id))
            }
        case "editor":
            router.presentEditor(.new(stackID: selectedScopeID() ?? library.defaultStack()?.id))
        case "editorEdit":
            if let card = library.cards().first {
                router.presentEditor(.edit(card.id))
            }
        case "support":
            router.supportVisible = true
        case "review":
            startReview(scopeID: selectedScopeID())
        default:
            break
        }
    }
    #endif

    func appDidBecomeActive() async {
        startAppUsage()
        maintenance.refresh()
        if !router.reviewIsCovered,
           let launch = router.reviewLaunch,
           let session = review.session(id: launch.id),
           session.status == .active {
            review.resume(session)
        }
        await reminders.refreshAndReconcile()
    }

    func appDidBecomeInactive() {
        stopAppUsage()
        if let session = review.latestActiveSession() {
            review.pause(session)
        }
    }

    func appDidEnterBackground() {
        appDidBecomeInactive()
    }

    func handleTimeChange() async {
        maintenance.refresh()
        await reminders.refreshAndReconcile()
    }

    func startAppUsage() {
        usageTracker.start()
    }

    func stopAppUsage() {
        guard let interval = usageTracker.stop() else { return }
        maintenance.addAppUsage(from: interval.start, to: interval.end)
    }

    func currentAppUsageSeconds(now: Date = Date()) -> Double {
        usageTracker.liveSeconds(now: now)
    }

    func currentAppUsageInterval(now: Date = Date()) -> AppUsageInterval? {
        usageTracker.liveInterval(now: now)
    }

    func handle(url: URL) async {
        guard let destination = AppDestination.parse(url) else { return }
        await handle(destination: destination)
    }

    private var linkNumber = 0

    func handle(destination: AppDestination) async {
        // Typed text comes first: the learner stays in the editor and can follow the link again later.
        guard !router.hasUnsavedText else { return }
        if case .review = destination, router.reviewLaunch != nil { return }
        linkNumber += 1
        let number = linkNumber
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
        case .words(let stackID):
            router.popToRoot()
            // Without a stack the link shows all words, as the widget does.
            preferences.preferences.selectedStackID = nil
            if let stackID {
                if let stack = library.stack(id: stackID) {
                    preferences.preferences.selectedStackID = stack.id
                } else {
                    router.showToast("That stack is no longer available. Showing all stacks.")
                }
            }
        case .card(let id):
            guard let card = library.card(id: id), let stack = card.stack else {
                router.popToRoot()
                router.showToast("That word is no longer in your library.")
                return
            }
            router.popToRoot()
            preferences.preferences.selectedStackID = stack.id
            router.presentEditor(.edit(card.id))
        case .review(let stackID):
            var effectiveScopeID = stackID
            if let stackID {
                if let stack = library.stack(id: stackID) {
                    preferences.preferences.selectedStackID = stack.id
                } else {
                    router.showToast("That stack is no longer available. Showing all stacks.")
                    preferences.preferences.selectedStackID = nil
                    effectiveScopeID = nil
                }
            }
            // Go on with an unfinished review of these words instead of ending it.
            if let session = review.latestActiveSession(),
               effectiveScopeID == nil || session.stackID == effectiveScopeID {
                router.reviewLaunch = ReviewLaunch(id: session.id)
            } else {
                startReview(scopeID: effectiveScopeID)
            }
        }
    }

    func startReview(scopeID: UUID?, singleCardID: UUID? = nil) {
        switch review.requestReview(scopeID: scopeID, singleCardID: singleCardID) {
        case .started(let id):
            router.reviewLaunch = ReviewLaunch(id: id)
        case .needsScope(let stacks):
            router.scopePicker = ScopePickerState(stacks: stacks)
        case .empty(let nextDueAt):
            router.popToRoot()
            if let nextDueAt {
                router.showToast(L10n.format("All caught up. Next review %@.", L10n.dateTime(nextDueAt)))
            } else {
                router.showToast("All caught up. Add a word to keep going.")
            }
        case .failure(let message):
            router.showToast(message)
        }
    }

    func selectedScopeID() -> UUID? {
        let selected = preferences.preferences.selectedStackID
        if let selected, library.stack(id: selected) != nil { return selected }
        return nil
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

extension ReviewService {
    func repairIfNeeded() async {
        for session in activeSessions() {
            recoverAfterRelaunch(session)
            repair(session)
        }
        try? modelContext.save()
    }
}
