import SwiftUI
import StoreKit
import SwiftData

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var app

    private enum PurchaseWindow: Identifiable {
        case tariffs, forever
        var id: Self { self }
    }

    @State private var purchase: PurchaseWindow?
    @State private var managesSubscription = false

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

    private var selectedStackName: String {
        app.selectedStack()?.displayName ?? L10n.text(VocabularyStack.defaultName)
    }

    private var selectedLanguage: AppLanguage {
        app.preferences.preferences.language ?? .system
    }

    private var languageMenu: some View {
        Menu {
            ForEach(AppLanguage.allCases) { language in
                Button {
                    app.setLanguage(language)
                    app.haptics.selection()
                } label: {
                    if language == selectedLanguage {
                        Label {
                            languageMenuLabel(language)
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        languageMenuLabel(language)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Language")
                        .font(AppFont.fieldValue())
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Switch languages without restarting the app.")
                        .multilineTextAlignment(.leading)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                Spacer(minLength: 8)
                if selectedLanguage == .system {
                    Text("System")
                        .font(AppFont.font(14, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                } else {
                    Text(verbatim: selectedLanguage.nativeName)
                        .font(AppFont.font(14, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("settings.language")
    }

    @ViewBuilder
    private func languageMenuLabel(_ language: AppLanguage) -> some View {
        if language == .system {
            Text("System")
        } else {
            Text(verbatim: language.nativeName)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Appearance")
                    GroupedSurface {
                        VStack(alignment: .leading, spacing: 12) {
                            AppearanceSelector(
                                selection: Binding(
                                    get: { app.preferences.preferences.appearance },
                                    set: { newValue in
                                        if app.preferences.preferences.appearance != newValue {
                                            app.haptics.selection()
                                        }
                                        app.preferences.preferences.appearance = newValue
                                    }
                                )
                            )
                            Text("Choose Light, Dark, or follow the system setting.")
                                .font(AppFont.caption())
                                .foregroundStyle(AppColor.textSecondary)
                        }
                        .padding(16)
                        SettingsDivider(inset: 16)
                        languageMenu
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Feedback")
                    GroupedSurface {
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
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Learning section")
                    GroupedSurface {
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
                        SettingsRow(title: "Widgets", detail: "Create sets and show a different one in each widget.") {
                            app.router.push(.widgets)
                        }
                        .accessibilityIdentifier("settings.widgets")
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "Import & Export", detail: "Bring in decks or export your words.") {
                            app.router.push(.importExport)
                        }
                        .accessibilityIdentifier("settings.importExport")
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Reminders")
                    GroupedSurface {
                        SettingsRow(
                            title: "Reminders",
                            value: app.localized(app.reminders.isEnabled ? "On" : "Off"),
                            detail: "Local notifications that respect your review workload."
                        ) {
                            app.router.push(.reminders)
                        }
                        .accessibilityIdentifier("settings.reminders")
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Help")
                    GroupedSurface {
                        SettingsRow(
                            title: "Show onboarding again",
                            detail: "Replay the welcome, word sets, learning, and widget setup."
                        ) {
                            app.onboarding.presentAgain()
                        }
                        .accessibilityIdentifier("settings.onboarding")
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "What’s New", detail: "What the latest version brought.") {
                            app.router.whatsNewVisible = true
                        }
                        .accessibilityIdentifier("settings.whatsNew")
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Cram")
                    GroupedSurface {
                        SettingsRow(title: purchaseTitle, value: ownedPeriod, detail: purchaseDetail, showsChevron: access.owned != [.forever]) {
                            if access.hasSubscription {
                                managesSubscription = true
                            } else if !access.isUnlocked {
                                purchase = .tariffs
                            }
                        }
                        .accessibilityIdentifier("settings.practice")
                        if access.isUnlocked, !access.isForever {
                            SettingsDivider(inset: 16)
                            SettingsRow(title: "Buy forever", detail: "One payment, no subscription.") {
                                purchase = .forever
                            }
                            .accessibilityIdentifier("settings.practice.forever")
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Support")
                    GroupedSurface {
                        SettingsRow(
                            title: "Support Flipabulary",
                            detail: "A voluntary thank-you. No features are unlocked."
                        ) {
                            app.router.supportVisible = true
                        }
                        .accessibilityIdentifier("settings.support")
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "About")
                    GroupedSurface {
                        SettingsRow(title: "Flipabulary", value: versionText, showsChevron: false)
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "Made for learning offline", detail: "Your words stay on this device.", showsChevron: false)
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
            PracticePurchaseView(onlyForever: window == .forever) {}
                .environment(app)
        }
        .task { await access.refresh() }
        .navigationTitle(app.localized("Settings"))
        .navigationBarTitleDisplayMode(.large)
    }
}
