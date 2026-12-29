import SwiftUI
import StoreKit
import UIKit

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.openURL) private var openURL

    private enum PurchaseWindow: Identifiable {
        case tariffs, forever, sets
        var id: Self { self }
    }

    @State private var purchase: PurchaseWindow?
    @State private var managesSubscription = false
    @State private var asksForConsent = false
    @State private var buysAfterConsent = false
    @State private var checksAge = false
    @State private var setsPrice: String?

    private var sets: TopicSets { app.services.topicSets }
    private var access: PracticeAccess { app.services.practiceAccess }

    private var purchaseDetail: String? {
        guard access.isUnlocked else { return access.freeDaysText }
        guard access.hasSubscription else { return "Yours forever" }
        return access.isForever ? "A subscription still runs beside it. You can cancel it." : "Manage subscription"
    }

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private static let address = "support@mrmaier.com"
    /// Opens the App Store with the window for stars and a review.
    private static let review = URL(string: "https://apps.apple.com/app/id6831894963?action=write-review")!

    /// Opens a letter. Without a mail app the address is copied.
    private func writeToDeveloper() {
        let device = UIDevice.current
        var letter = URLComponents()
        letter.scheme = "mailto"
        letter.path = Self.address
        letter.queryItems = [
            URLQueryItem(name: "subject", value: "Flipabulary"),
            URLQueryItem(name: "body", value: "\n\n\nFlipabulary \(versionText), \(device.systemName) \(device.systemVersion)")
        ]
        guard let url = letter.url else { return }
        openURL(url) { isOpen in
            guard !isOpen else { return }
            UIPasteboard.general.string = Self.address
            app.router.showToast(L10n.text("Address copied"))
        }
    }

    private var selectedLanguage: AppLanguage {
        app.preferences.preferences.language ?? .system
    }

    private var languageMenu: some View {
        MenuRow(title: "Language", detail: "Switch languages without restarting the app.", value: selectedLanguage.displayName) {
            ForEach(AppLanguage.allCases) { language in
                Button {
                    app.setLanguage(language)
                    app.haptics.selection()
                } label: {
                    if language == selectedLanguage {
                        Label(language.displayName, systemImage: "checkmark")
                    } else {
                        Text(verbatim: language.displayName)
                    }
                }
            }
        }
        .accessibilityIdentifier("settings.language")
    }

    // MARK: Purchases

    private var cramRow: some View {
        SettingsRow(
            title: "Cram and all games", value: L10n.text(access.isUnlocked ? "purchased" : "not purchased"),
            detail: purchaseDetail, showsChevron: access.owned != [.forever],
            // Bought for good: nothing left to do.
            action: access.owned == [.forever] ? nil : { if access.hasSubscription { managesSubscription = true } else { purchase = .tariffs } }
        )
        .accessibilityIdentifier("settings.practice")
    }

    @ViewBuilder
    private var foreverRow: some View {
        if access.isUnlocked, !access.isForever {
            SettingsDivider(inset: 16)
            SettingsRow(title: "Buy forever", detail: "Your subscription does not end by itself. Cancel it after the purchase.") {
                purchase = .forever
            }
            .accessibilityIdentifier("settings.practice.forever")
        }
    }

    private var goesOnRow: some View {
        SettingsToggleRow(
            title: "Cram continues by itself",
            detail: "After a right answer, in 3 seconds.",
            isOn: Binding(
                get: { app.preferences.preferences.practiceGoesOn },
                set: { newValue in
                    app.preferences.preferences.practiceGoesOn = newValue
                    app.haptics.selection()
                }
            ),
            accessibilityIdentifier: "settings.practice.goesOn"
        )
    }

    @ViewBuilder
    private var setsRows: some View {
        SettingsRow(title: "AI helper", detail: sets.leftText.trimmingCharacters(in: [".", "。"]) + " · " + sets.cardsLeftText) { app.router.aiHelperVisible = true }
            .accessibilityIdentifier("settings.ai")
        SettingsDivider(inset: 16)
        SettingsToggleRow(
            title: "Send requests to OpenAI",
            detail: "Without it the AI helper does not work.",
            isOn: Binding(
                get: { sets.gate == .open },
                set: { isOn in
                    app.haptics.selection()
                    if isOn { asksForConsent = true } else {
                        app.services.stackFills.stopAll()
                        sets.withdrawConsent()
                    }
                }
            ),
            accessibilityIdentifier: "settings.sets.consent"
        )
    }

    private func restore() async {
        do {
            guard let hasSets = try await sets.restore() else { return }
            await access.refresh()
            app.router.showToast(hasSets || access.isUnlocked ? "Purchases restored" : "No purchases were found.")
        } catch {
            app.router.showToast(error.localizedDescription)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TitledGroup(title: "Appearance") {
                    VStack(alignment: .leading, spacing: 12) {
                        ChoiceBar(
                            choices: AppearancePreference.allCases,
                            selection: app.preferences.preferences.appearance,
                            title: \.title,
                            accessibilityIdentifier: { "settings.appearance.\($0.rawValue)" }
                        ) { appearance in
                            app.haptics.selection()
                            app.preferences.preferences.appearance = appearance
                        }
                        Text("Choose Light, Dark, or follow the system setting.")
                            .font(AppFont.caption())
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    .padding(16)
                    SettingsDivider(inset: 16)
                    languageMenu
                }

                if sets.isOffered {
                    TitledGroup(title: "AI") { setsRows }
                }

                TitledGroup(title: "Learning section") {
                    SettingsRow(
                        title: "Reminders",
                        value: L10n.text(app.reminders.isEnabled ? "On" : "Off"),
                        detail: "Local notifications that respect your review workload."
                    ) {
                        app.router.push(.reminders)
                    }
                    .accessibilityIdentifier("settings.reminders")
                    SettingsDivider(inset: 16)
                    SettingsRow(
                        title: "Voice", value: L10n.text(app.preferences.preferences.speech.engine.title),
                        detail: "Who reads the words, how fast, and what plays by itself."
                    ) {
                        app.router.push(.voice)
                    }
                    .accessibilityIdentifier("settings.voice")
                    SettingsDivider(inset: 16)
                    goesOnRow
                    SettingsDivider(inset: 16)
                    SettingsToggleRow(
                        title: "Haptics",
                        detail: "Vibrate for swipes, ratings, and important actions.",
                        isOn: Binding(
                            get: { app.preferences.preferences.hapticsEnabled },
                            set: { newValue in
                                let wasEnabled = app.preferences.preferences.hapticsEnabled
                                app.preferences.preferences.hapticsEnabled = newValue
                                if newValue && !wasEnabled {
                                    app.haptics.selection()
                                }
                            }
                        ),
                        accessibilityIdentifier: "settings.haptics"
                    )
                }

                TitledGroup(title: "Data") {
                    SettingsRow(title: "Import & Export", detail: "Bring in decks or export your words.") {
                        app.router.push(.importExport)
                    }
                    .accessibilityIdentifier("settings.importExport")
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "Statistics", detail: "Time, reviews, accuracy, and progress by day and stack.") {
                        app.router.push(.statistics(nil))
                    }
                    .accessibilityIdentifier("settings.statistics")
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "Stacks", detail: "Languages, limits and rules of each stack.") { app.router.push(.stacks) }
                        .accessibilityIdentifier("settings.stacks")
                }

                TitledGroup(title: "Purchases") {
                    SettingsRow(title: "What is free", detail: "And what can be paid for.") { app.router.push(.whatIsFree) }
                        .accessibilityIdentifier("settings.whatIsFree")
                    SettingsDivider(inset: 16)
                    cramRow
                    foreverRow
                    if sets.isOffered {
                        SettingsDivider(inset: 16)
                        SettingsRow(
                            title: "Words by topic", value: L10n.text(sets.isSubscribed ? "purchased" : "not purchased"),
                            detail: sets.isSubscribed ? "Manage subscription" : setsPrice.map { L10n.format("%@ a month", $0) }
                        ) {
                            if sets.isSubscribed {
                                managesSubscription = true
                            } else {
                                checksAge = true
                            }
                        }
                        .accessibilityIdentifier("settings.sets")
                    }
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "Restore purchases") { Task { await restore() } }
                        .accessibilityIdentifier("settings.sets.restore")
                }

                TitledGroup(title: "Help") {
                    SettingsRow(title: "Games", detail: "How each game is played.") { app.router.push(.gameHelp) }
                        .accessibilityIdentifier("settings.games")
                    SettingsDivider(inset: 16)
                    if sets.showsOwnAI {
                        SettingsRow(title: "A stack from your own AI", detail: "A ready request for any chat with an AI.") { app.router.push(.ownAI) }
                            .accessibilityIdentifier("settings.ownAI")
                        SettingsDivider(inset: 16)
                    }
                    SettingsRow(
                        title: "Show onboarding again",
                        detail: "Replay the welcome, word sets, learning, and widget setup."
                    ) {
                        app.onboarding.presentAgain()
                    }
                    .accessibilityIdentifier("settings.onboarding")
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "What’s New", detail: "What each version brought.") {
                        app.router.whatsNewVisible = true
                    }
                    .accessibilityIdentifier("settings.whatsNew")
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "Apple Watch", detail: "Try it out and see everything the watch can show.") {
                        app.router.push(.watch)
                    }
                    .accessibilityIdentifier("settings.watch")
                }

                TitledGroup(title: "Support") {
                    SettingsRow(
                        title: "Support Flipabulary",
                        detail: "A voluntary thank-you. No features are unlocked."
                    ) {
                        app.router.supportVisible = true
                    }
                    .accessibilityIdentifier("settings.support")
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "About")
                    GroupedSurface {
                        SettingsRow(title: "Flipabulary", value: versionText, showsChevron: false)
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "Made for learning offline", detail: "Your words stay on this device.", showsChevron: false)
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "Write to the developer", action: writeToDeveloper)
                            .accessibilityIdentifier("settings.write")
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "Rate Flipabulary") { openURL(Self.review) }
                            .accessibilityIdentifier("settings.rate")
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "Privacy Policy") { openURL(PracticePurchaseView.privacy) }
                            .accessibilityIdentifier("settings.privacy")
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "Terms of Use") { openURL(PracticePurchaseView.terms) }
                            .accessibilityIdentifier("settings.terms")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Flipabulary works offline. Widgets and reminders use the data already on this device.")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Levels follow the CEFR-J list. The examples are ours.")
                            // The owners of the list ask for these words.
                            Text(verbatim: "The CEFR-J Wordlist Version 1.5. Compiled by Yukio Tono, Tokyo University of Foreign Studies. Retrieved from cefr-j.org on 29/12/2026.")
                        }
                    }
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .padding(.horizontal, 4)
                }
            }
            .padding(20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .manageSubscriptionsSheet(isPresented: $managesSubscription)
        .checksAge($checksAge) { isSettled in
            guard isSettled else { return app.router.showToast(L10n.text("No internet")) }
            // Age and consent first: nobody pays for what stays closed.
            if sets.gate == .open {
                purchase = .sets
            } else {
                buysAfterConsent = true
                asksForConsent = true
            }
        }
        .fullScreenCover(item: $purchase) { window in
            Group {
                if window == .sets { TopicSetPurchaseView {} } else { PracticePurchaseView(onlyForever: window == .forever) {} }
            }
            .environment(app)
        }
        .fullScreenCover(isPresented: $asksForConsent) {
            if buysAfterConsent, sets.gate == .open { purchase = .sets }
            buysAfterConsent = false
        } content: {
            TopicSetConsentView(isPresented: $asksForConsent).environment(app)
        }
        .task {
            await access.refresh()
            guard sets.isOffered else { return }
            await sets.refresh()
            setsPrice = await sets.store.price()
            await sets.readLeft()
        }
        .navigationTitle(L10n.text("Settings"))
        .navigationBarTitleDisplayMode(.large)
    }
}
