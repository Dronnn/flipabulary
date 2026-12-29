import SwiftUI

/// What costs nothing, and what does. The same page from the settings, the onboarding and the purchase windows.
struct WhatIsFreeView: View {
    /// Over a purchase window or the onboarding nothing else is opened.
    var isOverWindows = false

    @Environment(AppEnvironment.self) private var app
    @State private var setsPrice: String?
    @State private var buysCram = false

    private var access: PracticeAccess { app.services.practiceAccess }
    private var sets: TopicSets { app.services.topicSets }

    private static let free: [(icon: String, title: String, text: String?)] = [
        ("rectangle.on.rectangle", "Cards and review", "As many words of your own as you like"),
        ("book", "Library", "Ready English words"),
        ("globe", "Translation", "By Apple, and a dictionary"),
        ("speaker.wave.2", "Sound", "The voice of Apple and your own recording"),
        ("square.grid.2x2", "Memory", "The game of finding pairs"),
        ("lock.iphone", "Widgets and Lock Screen", "Words in sight all day"),
        ("applewatch", "Apple Watch", "Cards on the watch"),
        ("square.and.arrow.down", "Import and export", "Files, text, Anki decks"),
        ("chart.bar", "Statistics and reminders", nil)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("You can learn words without paying and without ads.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                TitledGroup(title: "Always free") {
                    ForEach(Array(Self.free.enumerated()), id: \.offset) { index, line in
                        if index > 0 { SettingsDivider(inset: 54) }
                        row(line.icon, line.title, line.text)
                    }
                }
                TitledGroup(title: "Three days free") {
                    paid(
                        "Cram and seven more games", "Ten ways to learn words quickly, and seven games. Only days on which you practice count.",
                        access.isUnlocked ? L10n.text("purchased") : cramLeft, opens: !access.isUnlocked
                    ) { buysCram = true }
                    .accessibilityIdentifier("free.cram")
                }
                if sets.isOffered {
                    TitledGroup(title: "If you like") {
                        paid(
                            "Words by the AI", "It finds words on any topic and completes cards. Not in every country.",
                            aiLeft, opens: true
                        ) { app.openTopicSets() }
                        .accessibilityIdentifier("free.ai")
                    }
                }
                VStack(spacing: 8) {
                    GroupedSurface {
                        SettingsRow(title: "Support Flipabulary", showsChevron: !isOverWindows, action: isOverWindows ? nil : { app.router.supportVisible = true })
                    }
                    Text("A voluntary thank-you. No features are unlocked.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("What is free")
        .navigationBarTitleDisplayMode(.large)
        .fullScreenCover(isPresented: $buysCram) { PracticePurchaseView(onlyForever: false) {}.environment(app) }
        .task {
            await access.refresh()
            guard sets.isOffered else { return }
            await sets.refresh()
            await sets.readLeft()
            setsPrice = await sets.store.price()
        }
    }

    private var cramLeft: String {
        guard case .over = access.freeDays else { return L10n.text(access.freeDaysText ?? "") + ", " + L10n.text("then a purchase") }
        return L10n.text("The free days are over")
    }

    private var aiLeft: String {
        if sets.isSubscribed { return L10n.text("100 sets and 500 cards every month.") }
        let free = L10n.format("%1$lld sets and %2$lld cards free", sets.left ?? TopicSets.freeSets, sets.cardsLeft ?? TopicSets.freeCards)
        return setsPrice.map { free + ", " + L10n.format("then %@ a month", $0) } ?? free
    }

    private func row(_ icon: String, _ title: String, _ text: String?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(16, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                if let text {
                    Text(LocalizedStringKey(text))
                        .font(AppFont.font(12.5, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AppColor.success)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }

    private func paid(_ title: String, _ text: String, _ state: String, opens: Bool, action: @escaping () -> Void) -> some View {
        let opens = opens && !isOverWindows
        return Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.font(16, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(text))
                        .font(AppFont.font(12.5, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                    Text(verbatim: state)
                        .font(AppFont.font(12.5, .bold))
                        .foregroundStyle(AppColor.accentInk)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if opens {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppColor.textMuted)
                        .accessibilityHidden(true)
                }
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(opens)
        .accessibilityElement(children: .combine)
        .accessibilityRemoveTraits(opens ? [] : .isButton)
    }
}

/// A line under a price that opens the page.
struct WhatIsFreeLink: View {
    var text: LocalizedStringKey?
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 6) {
                Group {
                    if let text { Text(text) + Text(verbatim: " ") + Text("What else?").bold() } else { Text("What is free and what is not").bold() }
                }
                .multilineTextAlignment(.center)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).accessibilityHidden(true)
            }
            .font(AppFont.caption())
            .foregroundStyle(AppColor.accentInk)
        }
        .buttonStyle(TapAreaStyle())
        .accessibilityIdentifier("purchase.whatIsFree")
        .modifier(WhatIsFreeSheet(isPresented: $isOpen))
    }
}

/// The page over a window that stays as it is.
struct WhatIsFreeSheet: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(AppEnvironment.self) private var app

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            NavigationStack {
                WhatIsFreeView(isOverWindows: true)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isPresented = false }.accessibilityIdentifier("free.done")
                        }
                    }
            }
            .environment(app)
        }
    }
}
