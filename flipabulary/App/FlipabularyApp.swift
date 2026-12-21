import SwiftUI
import SwiftData
import StoreKit
import UIKit

@main
struct FlipabularyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var services = PersistenceContainer.make().map { AppServices(container: $0) }

    var body: some Scene {
        WindowGroup {
            if let services {
                WindowView(services: services)
            } else {
                StorageFailureView {
                    services = PersistenceContainer.make().map { AppServices(container: $0) }
                }
            }
        }
    }
}

/// Keeps what belongs to one window, so two windows on iPad work independently.
private struct WindowView: View {
    @State private var app: AppEnvironment

    init(services: AppServices) {
        _app = State(initialValue: AppEnvironment(services: services))
    }

    var body: some View {
        RootView()
            .environment(app)
            .modelContainer(app.container)
            .environment(\.locale, app.preferences.preferences.language?.locale ?? Locale.current)
            .preferredColorScheme(app.preferences.preferences.appearance.colorScheme)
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
                .environment(app)
        }
        .fullScreenCover(isPresented: $router.supportVisible) {
            SupportView(purchasing: app.purchasing)
                .environment(app)
        }
        .sheet(item: $router.scopePicker) { picker in
            ReviewScopePickerView(picker: picker)
                .environment(app)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $router.whatsNewVisible) {
            WhatsNewView()
                .environment(app)
        }
        .fullScreenCover(item: $router.reviewLaunch) { launch in
            ReviewView(sessionID: launch.id) {
                router.reviewLaunch = nil
            }
            .environment(app)
        }
        .fullScreenCover(isPresented: $onboarding.isPresented) {
            OnboardingView()
                .environment(app)
        }
        .overlay(alignment: .bottom) {
            if let toast = router.toast {
                ToastView(message: toast.text, secondText: toast.secondText) {
                    router.toast = nil
                }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(toast.id)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: router.toast?.id)
        .onOpenURL { url in
            Task { await app.handle(url: url) }
        }
        .task {
            await app.bootstrap()
            try? await Task.sleep(for: .milliseconds(450))
            app.showWhatsNewIfNeeded()
            app.services.startDeliveringNotifications()
        }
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
        case .learningRules:
            LearningRulesView(stackID: nil)
        case .settings:
            SettingsView()
        case .widgets:
            WidgetSettingsView()
        case .reminders:
            RemindersView()
        case .importExport:
            ImportExportView()
        case .statistics(let stackID):
            StatisticsView(stackID: stackID)
        }
    }
}

struct ToastView: View {
    let message: String
    var secondText: String?
    var onTap: (() -> Void)?

    var body: some View {
        Group {
            if let secondText {
                VStack(spacing: 4) {
                    Text(LocalizedStringKey(message))
                        .font(AppFont.font(14, .semibold))
                    Text(LocalizedStringKey(secondText))
                        .font(AppFont.font(13, .regular))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(AppColor.textPrimary.opacity(0.94))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                )
                .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .onTapGesture { onTap?() }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isStaticText)
            } else {
                Text(LocalizedStringKey(message))
                    .font(AppFont.font(14, .medium))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(
                        Capsule().fill(AppColor.textPrimary.opacity(0.94))
                            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    )
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .foregroundStyle(AppColor.onAccent)
        .multilineTextAlignment(.center)
    }
}
