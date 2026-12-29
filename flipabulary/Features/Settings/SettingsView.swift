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
    @State private var setsPrice: String?

    private var sets: TopicSets { app.services.topicSets }
    private var access: PracticeAccess { app.services.practiceAccess }

    private var purchaseTitle: String {
        if access.isForever { return "Yours forever" }
        return access.isUnlocked ? "Your subscription is active" : "Unlock Cram"
    }

    private var ownedPeriod: String? {
        guard !access.isForever else { return nil }
        return PracticeTariff.allCases.first(where: access.owned.contains).map { L10n.text($0.title) }
    }

    private var purchaseDetail: String? {
        guard access.isUnlocked else { return access.freeDaysText }
        guard access.hasSubscription else { return nil }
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

    private var selectedStackName: String {
        app.selectedStack()?.displayName ?? L10n.text(VocabularyStack.defaultName)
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

    private func cramRow(title: String, value: String?, detail: String?) -> some View {
        SettingsRow(title: title, value: value, detail: detail, showsChevron: access.owned != [.forever]) {
            if access.hasSubscription {
                managesSubscription = true
            } else if !access.isUnlocked {
                purchase = .tariffs
            }
        }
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
            title: "Continue automatically",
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
        if let left = sets.left {
            SettingsRow(
                title: "Sets left",
                value: L10n.format("%lld of %lld", left, sets.isSubscribed ? TopicSets.setsAMonth : TopicSets.freeSets),
                showsChevron: false
            )
            .accessibilityIdentifier("settings.sets.left")
            SettingsDivider(inset: 16)
        }
        SettingsToggleRow(
            title: "Send requests to OpenAI",
            detail: "Without it the sets do not work.",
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
        SettingsDivider(inset: 16)
        SettingsRow(title: "Restore purchases") { Task { await restore() } }
            .accessibilityIdentifier("settings.sets.restore")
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

    /// Age and consent, as before the first request.
    private var consent: some View {
        TopicSetGateView(
            close: { asksForConsent = false },
            addWord: {
                asksForConsent = false
                app.router.popToRoot()
            },
            importList: {
                asksForConsent = false
                app.router.path = [.importExport]
            },
            goBack: { asksForConsent = false }
        )
        .pageBackground()
        .environment(app)
        .onChange(of: sets.gate) { _, gate in
            if gate == .open { asksForConsent = false }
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

                TitledGroup(title: "Feedback") {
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
                    SettingsDivider(inset: 16)
                    SettingsToggleRow(
                        title: "Play words automatically",
                        detail: "Your recording plays by itself every time the word appears on a card.",
                        isOn: Binding(
                            get: { app.preferences.preferences.playsRecordings },
                            set: { newValue in
                                app.preferences.preferences.playsRecordings = newValue
                                app.haptics.selection()
                            }
                        ),
                        accessibilityIdentifier: "settings.playsRecordings"
                    )
                }

                TitledGroup(title: "Learning section") {
                    SettingsRow(title: "Learning rules", value: selectedStackName, detail: "Learning intervals and long-term reviews.") {
                        guard let stack = app.selectedStack() else { return }
                        app.router.push(.stackRules(stack.id))
                    }
                    .accessibilityIdentifier("settings.rules")
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "Stack settings", value: selectedStackName) {
                        if let stack = app.selectedStack() {
                            app.router.push(.stackSettings(stack.id))
                        } else if let stack = app.library.defaultStack() {
                            app.router.push(.stackSettings(stack.id))
                        }
                    }
                    .accessibilityIdentifier("settings.stack")
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "Statistics", detail: "Time, reviews, accuracy, and progress by day and stack.") {
                        app.router.push(.statistics(nil))
                    }
                    .accessibilityIdentifier("settings.statistics")
                    SettingsDivider(inset: 16)
                    SettingsRow(title: "Import & Export", detail: "Bring in decks or export your words.") {
                        app.router.push(.importExport)
                    }
                    .accessibilityIdentifier("settings.importExport")
                }

                TitledGroup(title: "Reminders") {
                    SettingsRow(
                        title: "Reminders",
                        value: L10n.text(app.reminders.isEnabled ? "On" : "Off"),
                        detail: "Local notifications that respect your review workload."
                    ) {
                        app.router.push(.reminders)
                    }
                    .accessibilityIdentifier("settings.reminders")
                }

                TitledGroup(title: "Help") {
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

                if sets.isOffered {
                    TitledGroup(title: "Purchases") {
                        cramRow(
                            title: "Cram", value: L10n.text(access.isUnlocked ? "purchased" : "not purchased"),
                            detail: access.isUnlocked ? purchaseTitle : purchaseDetail
                        )
                        foreverRow
                        SettingsDivider(inset: 16)
                        SettingsRow(
                            title: "Words by topic", value: L10n.text(sets.isSubscribed ? "purchased" : "not purchased"),
                            detail: sets.isSubscribed ? "Manage subscription" : setsPrice.map { L10n.format("%@ a month", $0) }
                        ) {
                            if sets.isSubscribed {
                                managesSubscription = true
                            } else if sets.gate == .open {
                                purchase = .sets
                            } else {
                                // Age and consent first: nobody pays for what stays closed.
                                buysAfterConsent = true
                                asksForConsent = true
                            }
                        }
                        .accessibilityIdentifier("settings.sets")
                    }
                    TitledGroup(title: "Words by topic") { setsRows }
                    TitledGroup(title: "Cram") { goesOnRow }
                } else {
                    TitledGroup(title: "Cram") {
                        cramRow(title: purchaseTitle, value: ownedPeriod, detail: purchaseDetail)
                        foreverRow
                        SettingsDivider(inset: 16)
                        goesOnRow
                    }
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
                    Text("Flipabulary works offline. Widgets and reminders use the data already on this device.")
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
            consent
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
