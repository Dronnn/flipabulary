import SwiftUI

/// What the AI can do here and how much of it is left.
struct AIHelperView: View {
    /// Opened over another window of the AI: then it only explains.
    var onlyExplains = false

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var price: String?
    @State private var showsPurchase = false
    @State private var asksForConsent = false
    @State private var checksAge = false
    @State private var showsSent = false

    private var sets: TopicSets { app.services.topicSets }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    TopicSetHeader(title: "AI helper") { dismiss() }
                    Text("Finds words and completes your cards. Look through its texts: sometimes it is wrong.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)
                }
                balance
                if !onlyExplains { abilities }
                Button { showsSent = true } label: {
                    Text("Requests go to OpenAI. What is sent?")
                        .font(AppFont.font(13, .semibold))
                        .foregroundStyle(AppColor.accentStrong)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ai.sent")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .pageBackground()
        .checksAge($checksAge) { isSettled in
            guard isSettled else { return app.router.showToast(L10n.text("No internet")) }
            if sets.gate == .open { showsPurchase = true } else { asksForConsent = true }
        }
        .fullScreenCover(isPresented: $showsPurchase) {
            TopicSetPurchaseView {}.environment(app)
        }
        .fullScreenCover(isPresented: $asksForConsent) {
            if sets.gate == .open { showsPurchase = true }
        } content: {
            TopicSetConsentView(isPresented: $asksForConsent).environment(app)
        }
        .sheet(isPresented: $showsSent) {
            ScrollView {
                VStack(spacing: 14) {
                    TopicSetHeader(title: "Your request goes to OpenAI") { showsSent = false }
                    SentToOpenAI()
                }
                .multilineTextAlignment(.center)
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .pageBackground()
        }
        .task {
            await sets.refresh()
            price = await sets.store.price()
            await sets.readLeft()
        }
    }

    // MARK: Left

    private var balance: some View {
        TitledGroup(title: "Left") {
            VStack(alignment: .leading, spacing: 14) {
                bar("Sets by topic", sets.left, of: sets.isSubscribed ? TopicSets.setsAMonth : TopicSets.freeSets, "ai.sets")
                bar("Cards", sets.cardsLeft, of: sets.isSubscribed ? TopicSets.cardsAMonth : TopicSets.freeCards, "ai.cards")
                Text(verbatim: sets.isSubscribed
                    ? L10n.format("New ones come on %@.", L10n.dayOfMonth(TopicSets.nextMonth)) : L10n.text("Free, given once."))
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .padding(16)
            if !sets.isSubscribed {
                SettingsDivider(inset: 16)
                SettingsRow(title: price.map { L10n.format("More for %@ a month", $0) } ?? L10n.text("More with the subscription")) {
                    // Age and consent first: nobody pays for what stays closed.
                    checksAge = true
                }
                .accessibilityIdentifier("ai.subscribe")
            }
        }
    }

    /// Nil until the service has told: then only what there is at most.
    private func bar(_ title: String, _ left: Int?, of all: Int, _ identifier: String) -> some View {
        VStack(spacing: 6) {
            AdaptiveRow {
                Text(LocalizedStringKey(title)).foregroundStyle(AppColor.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: left.map { L10n.format("%lld of %lld", $0, all) } ?? L10n.format("up to %lld", all)).foregroundStyle(AppColor.accentStrong)
            }
            .font(AppFont.font(16, .bold))
            GeometryReader { proxy in
                Capsule().fill(AppColor.divider)
                    .overlay(alignment: .leading) {
                        Capsule().fill(AppColor.accentStrong).frame(width: proxy.size.width * min(1, Double(left ?? 0) / Double(max(all, 1))))
                    }
            }
            .frame(height: 7)
            .accessibilityHidden(true)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: left)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    // MARK: What it can do

    @ViewBuilder
    private var abilities: some View {
        TitledGroup(title: "What it can do") {
            row("sparkles", "Words by topic", "20 words or phrases with translations", "ai.topic") { app.openTopicSets() }
            SettingsDivider(inset: 60)
            row("square.and.pencil", "Fill in a card", "Write the word, it adds the rest", "ai.card") {
                app.router.presentEditor(.new(stackID: app.selectedStackID ?? app.library.defaultStack()?.id))
            }
            SettingsDivider(inset: 60)
            row("square.stack.3d.up", "Complete a stack", "Examples and translations for your words", "ai.stack") {
                app.router.push(app.selectedStackID.map(AppRoute.stackSettings) ?? .stacks)
            }
        }
        if sets.showsOwnAI {
            TitledGroup(title: "Our limits are not used") {
                row("bubble.left", "A stack from your own AI", "A ready request for any chat with an AI.", "ai.own") { app.router.push(.ownAI) }
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ text: String, _ identifier: String, _ open: @escaping @MainActor () -> Void) -> some View {
        Button {
            app.router.afterClosing = open
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(AppColor.accentStrong)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title)).font(AppFont.font(16.5, .bold)).foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(text)).font(AppFont.caption()).foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// How much is left; a tap explains it.
struct AILeftButton: View {
    let text: String

    @Environment(AppEnvironment.self) private var app
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 5) {
                Text(verbatim: text)
                Image(systemName: "info.circle").accessibilityHidden(true)
            }
            .font(AppFont.caption())
            .foregroundStyle(AppColor.textSecondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isOpen) {
            AIHelperView(onlyExplains: true).environment(app)
        }
    }
}

/// Age and consent, as before the first request.
struct TopicSetConsentView: View {
    @Binding var isPresented: Bool
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        TopicSetGateView(
            close: { isPresented = false },
            addWord: {
                isPresented = false
                app.router.aiHelperVisible = false
                app.router.popToRoot()
            },
            importList: {
                isPresented = false
                app.router.aiHelperVisible = false
                app.router.path = [.importExport]
            },
            goBack: { isPresented = false }
        )
        .pageBackground()
        .onChange(of: app.services.topicSets.gate) { _, gate in
            if gate == .open { isPresented = false }
        }
    }
}
