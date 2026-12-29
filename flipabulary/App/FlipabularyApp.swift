import SwiftUI
import SwiftData
import StoreKit
import UIKit

@main
struct FlipabularyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var services = Self.makeServices()

    var body: some Scene {
        WindowGroup {
            if let services {
                WindowView(services: services)
            } else {
                StorageFailureView { services = Self.makeServices() }
            }
        }
    }

    /// Nil when the library cannot be used right now.
    private static func makeServices() -> AppServices? {
        guard let services = PersistenceContainer.make().map({ AppServices(container: $0) }), services.isLibraryReady else { return nil }
        return services
    }
}

/// Keeps what belongs to one window, so two windows on iPad work independently.
private struct WindowView: View {
    @State private var app: AppEnvironment

    init(services: AppServices) {
        _app = State(initialValue: AppEnvironment(services: services))
    }

    var body: some View {
        content
            .environment(app)
            .modelContainer(app.container)
            .environment(\.locale, app.preferences.preferences.language?.locale ?? Locale.current)
            .preferredColorScheme(app.preferences.preferences.appearance.colorScheme)
    }

    @ViewBuilder
    private var content: some View {
        #if DEBUG
        if let stage = DebugLaunch.value(of: "-StoreStage") { StoreStage(name: stage) } else { RootView() }
        #else
        RootView()
        #endif
    }
}

struct StorageFailureView: View {
    let retry: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            AppColor.page.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(AppColor.accentStrong)
                Text("Library unavailable")
                    .font(AppFont.screenTitle())
                    .foregroundStyle(AppColor.textPrimary)
                Text("Flipabulary could not open its local library. Restart the app after freeing some storage.")
                    .font(AppFont.body())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(AppColor.textSecondary)
                Button("Try again", action: retry)
                    .font(AppFont.body())
                    .tint(AppColor.accentStrong)
                    .accessibilityIdentifier("storage.retry")
            }
            .padding(32)
        }
        .onChange(of: scenePhase) { _, phase in
            // The learner may be back from freeing storage.
            if phase == .active { retry() }
        }
    }
}

struct RootView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        @Bindable var router = app.router
        @Bindable var onboarding = app.onboarding
        NavigationStack(path: $router.path) {
            WordsView()
                .navigationDestination(for: AppRoute.self) { route in
                    destination(for: route)
                        // Back is an arrow only: no text drawn by the system in the device language.
                        .toolbarRole(.editor)
                }
        }
        .tint(AppColor.accent)
        .preferredColorScheme(app.preferences.preferences.appearance.colorScheme)
        .fullScreenCover(item: $router.editorTarget) { target in
            CardEditorView(target: target)
                .asCover(of: app)
        }
        .fullScreenCover(isPresented: $router.supportVisible) {
            SupportView(purchasing: app.purchasing)
                .asCover(of: app)
        }
        .fullScreenCover(isPresented: $router.topicSetVisible, onDismiss: router.openNext) {
            TopicSetView()
                .asCover(of: app)
        }
        .sheet(isPresented: $router.aiHelperVisible, onDismiss: router.openNext) {
            AIHelperView()
                .asCover(of: app)
        }
        .fullScreenCover(item: $router.stackFill, onDismiss: router.openNext) { launch in
            StackFillView(stackID: launch.id)
                .asCover(of: app)
        }
        .sheet(item: $router.scopePicker) { picker in
            ReviewScopePickerView(picker: picker)
                .asCover(of: app)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $router.whatsNewVisible, onDismiss: router.openNext) {
            WhatsNewView { destination in
                router.afterClosing = {
                    switch destination {
                    case .lockScreen: router.push(.lockScreen(.overview))
                    case .practice: app.startPractice()
                    case .topicSet: app.openTopicSets()
                    case .ownAI: router.push(.ownAI)
                    case .importExport: router.push(.importExport)
                    case .games: router.push(.games)
                    case .voice: router.push(.voice)
                    case .newWord: router.presentEditor(.new(stackID: app.selectedStackID ?? app.library.defaultStack()?.id))
                    case .newStack: router.push(.newFromWords)
                    case .library: router.push(.library)
                    case .stackSettings: if let id = app.selectedStackID ?? app.library.defaultStack()?.id { router.push(.stackSettings(id)) }
                    }
                }
            }
                .asCover(of: app)
        }
        .sheet(item: $router.donationOffer, onDismiss: router.openNext) { offer in
            DonationOfferView(learnedWords: offer.learnedWords) {
                router.afterClosing = { router.supportVisible = true }
            }
            .asCover(of: app)
        }
        .fullScreenCover(item: $router.reviewLaunch, onDismiss: router.openNext) { launch in
            ReviewView(sessionID: launch.id) {
                router.reviewLaunch = nil
            }
            .asCover(of: app)
        }
        .fullScreenCover(item: $router.practice) { launch in
            PracticeView(launch: launch)
                .asCover(of: app)
        }
        .fullScreenCover(item: $router.game) { launch in
            GameView(launch: launch, app: app)
                .asCover(of: app)
        }
        .fullScreenCover(isPresented: $onboarding.isPresented, onDismiss: app.onboardingDidClose) {
            OnboardingView()
                .asCover(of: app)
        }
        .showsToasts(at: .bottom)
        .onOpenURL { url in
            if url.isFromLockScreen { LockScreenUsage.recordNow() }
            Task { await app.handle(url: url) }
        }
        .task { await app.start() }
        .asksForAgeSignal()
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await app.didBecomeActive() }
            case .inactive, .background:
                app.didBecomeInactive()
            default:
                break
            }
        }
        .onChange(of: router.keepsLinksWaiting) { _, waits in
            if !waits { app.openPostponedLink() }
        }
        .onChange(of: app.ratingRequestTrigger) { _, _ in
            requestReview()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await app.handleTimeChange() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            Task { await app.handleTimeChange() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Task { await app.handleTimeChange() }
        }
    }

    @ViewBuilder
    private func destination(for route: AppRoute) -> some View {
        switch route {
        case .stacks:
            StacksView()
        case .stackSettings(let id):
            StackSettingsView(stackID: id)
        case .stackRules(let id):
            LearningRulesView(stackID: id)
        case .settings:
            SettingsView()
        case .widgets:
            WidgetSettingsView()
        case .lockScreen(let page):
            LockScreenView(page: page)
        case .reminders:
            RemindersView()
        case .voice:
            VoiceSettingsView()
        case .voices(let code):
            LanguageVoicesView(code: code)
        case .importExport:
            ImportExportView()
        case .export(let id):
            ImportExportView(stackID: id)
        case .library:
            LibraryView()
        case .libraryLanguage(let next):
            LibraryLanguageView(next: next)
        case .libraryCollection(let collection):
            LibraryCollectionView(collection: collection, language: app.libraryLanguage ?? LibraryCatalog.english)
        case .whatIsFree:
            WhatIsFreeView()
        case .ownAI:
            OwnAIView()
        case .watch:
            WatchGuideView()
        case .statistics(let stackID, let rangeDays):
            StatisticsView(stackID: stackID, rangeDays: rangeDays)
        case .newFromWords:
            GatherWordsView()
        case .games:
            GamesView()
        case .gameResults:
            GameResultsView()
        case .gameHelp:
            GameHelpView()
        }
    }
}

private extension View {
    /// A window over the words. The messages of the app are shown in front of it, or nobody would see them.
    func asCover(of app: AppEnvironment) -> some View { showsToasts(at: .top).environment(app) }
}
