import StoreKit
import SwiftUI

/// The subscription for the sets, and why it is not part of Cram.
struct TopicSetPurchaseView: View {
    let onUnlocked: () -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum Phase { case loading, offer, unavailable, bought }

    @State private var phase = Phase.loading
    @State private var price: String?
    @State private var showsOwnAI = false
    @State private var message: (text: String, kind: InlineMessage.Kind)?

    private var sets: TopicSets { app.services.topicSets }
    private var isLargeText: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            AppColor.page.ignoresSafeArea()
            if phase == .bought {
                TopicSetNotice(
                    icon: "checkmark", title: "Purchase complete",
                    text: "100 sets and 500 cards every month."
                ) {
                    PrimaryActionButton(title: "Done", action: close)
                        .accessibilityIdentifier("topic.purchase.done")
                }
            } else {
                window
            }
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close", action: close)
                .accessibilityIdentifier("topic.purchase.close")
                .padding(.horizontal, 20)
                .padding(.top, 6)
        }
        .task { await load() }
        // Over this window: the card or the request behind it stays as it is.
        .sheet(isPresented: $showsOwnAI) {
            NavigationStack {
                OwnAIView(isOverWindows: true)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsOwnAI = false }.accessibilityIdentifier("ownAI.done")
                        }
                    }
            }
            .environment(app)
        }
        // Approved by a parent, or bought on another device, while the window is open.
        .onChange(of: sets.isSubscribed) { _, isSubscribed in
            if isSubscribed { showBought() }
        }
    }

    private var window: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                signs
                VStack(alignment: .leading, spacing: 4) {
                    Text("Words by topic").sectionLabelStyle()
                    Text("Words and cards with AI")
                        .font(AppFont.font(26, .bold, relativeTo: .title))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                benefits
                if phase == .unavailable {
                    InlineMessage(text: "The App Store could not be reached. Check your internet connection and try again.")
                        .accessibilityIdentifier("topic.purchase.unavailable")
                } else {
                    tariff
                }
                reason
                if sets.showsOwnAI { ownAI }
                WhatIsFreeLink().frame(maxWidth: .infinity)
                if isLargeText { notes }
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
    }

    private var signs: some View {
        HStack(spacing: 26) {
            ForEach(["list.bullet", "sparkles", "square.stack.3d.up"], id: \.self) { icon in
                let isMain = icon == "sparkles"
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .frame(width: 48, height: 48)
                    .background(isMain ? AppColor.accentSoft : AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(isMain ? AppColor.accent : AppColor.divider, lineWidth: 1)
                    )
                    .offset(y: isMain ? -8 : 0)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(["100 sets of words a month", "500 cards a month: translations and examples", "Words and phrases in any language", "Fills in whole stacks within this limit"], id: \.self) { text in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppColor.accentStrong)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(text))
                        .font(AppFont.font(15, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raisedSurface()
    }

    private var tariff: some View {
        AdaptiveRow {
            VStack(alignment: .leading, spacing: 2) {
                Text("Month")
                    .font(AppFont.font(16, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("every month")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer(minLength: 8)
            if let price {
                Text(verbatim: price)
                    .font(AppFont.font(19, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityIdentifier("topic.purchase.price")
            } else {
                ProgressView()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .background {
            RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
                .fill(AppColor.accentSoft)
                .stroke(AppColor.accent, lineWidth: 1.5)
        }
        .accessibilityElement(children: .combine)
    }

    private var reason: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Why separate?")
                .font(AppFont.font(16, .bold))
                .foregroundStyle(AppColor.textPrimary)
            Text(app.services.practiceAccess.isUnlocked
                ? "Cram stays yours, nothing is added to its price. The words are chosen by AI, a service outside the app, and we pay it for every request."
                : "The words are chosen by AI. It is a service outside the app, and we pay it for every request. That is why the sets are paid separately from Cram.")
                .font(AppFont.font(13.5, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raisedSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("topic.purchase.reason")
    }

    private var ownAI: some View {
        SettingsRow(title: "It also works without paying", detail: "Let a chat with an AI make a stack and import it.") { showsOwnAI = true }
            .raisedSurface()
            .accessibilityIdentifier("topic.purchase.ownAI")
    }

    private var bottom: some View {
        VStack(spacing: 10) {
            if let message { InlineMessage(text: message.text, kind: message.kind) }
            if !isLargeText { freeNote }
            if phase == .unavailable {
                PrimaryActionButton(title: "Try again") { Task { await load() } }
                    .accessibilityIdentifier("topic.purchase.retry")
            } else {
                PrimaryActionButton(
                    title: price.map { L10n.format("Subscribe for %@ a month", $0) } ?? "Continue",
                    isEnabled: price != nil && !sets.isPurchasing, isWorking: sets.isPurchasing
                ) { Task { await buy() } }
                    .accessibilityIdentifier("topic.purchase.buy")
                renewalNote
            }
            if !isLargeText { links }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(AppColor.page)
    }

    /// In the largest type they scroll with the rest and leave the room to the button.
    private var notes: some View {
        VStack(spacing: 10) {
            freeNote
            links
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var freeNote: some View {
        Text("Writing words yourself, lists, the translation by Apple, widgets and reminders stay free.")
            .font(AppFont.caption())
            .foregroundStyle(AppColor.textSecondary)
    }

    private var renewalNote: some View {
        Text("Renews by itself. Cancel at any time in the App Store.")
            .font(AppFont.font(11, .regular))
            .foregroundStyle(AppColor.textSecondary)
    }

    private var links: some View {
        let layout = isLargeText ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            Button("Restore") { Task { await restore() } }
                .disabled(sets.isPurchasing)
                .accessibilityIdentifier("topic.purchase.restore")
            if !isLargeText { Text(verbatim: "·").accessibilityHidden(true) }
            Link("Terms", destination: PracticePurchaseView.terms)
            if !isLargeText { Text(verbatim: "·").accessibilityHidden(true) }
            Link("Privacy", destination: PracticePurchaseView.privacy)
        }
        .buttonStyle(PurchaseLinkStyle())
        .font(AppFont.caption())
        .foregroundStyle(AppColor.textSecondary)
    }

    // MARK: Actions

    private func load() async {
        phase = .loading
        message = nil
        await sets.refresh()
        guard !sets.isSubscribed else { return showBought() }
        if sets.isPending { tell("The purchase waits for approval. The sets open as soon as it is approved.", .info) }
        price = await sets.store.price()
        if phase != .bought { phase = price == nil ? .unavailable : .offer }
    }

    private func buy() async {
        message = nil
        do {
            switch try await sets.purchase() {
            case .bought: showBought()
            case .pending: tell("The purchase waits for approval. The sets open as soon as it is approved.", .info)
            case .cancelled, nil: break
            }
        } catch TopicSetError.notOffered {
            app.haptics.error()
            tell("Words by topic are not offered in your country.", .error)
        } catch let error as TopicSetError {
            app.haptics.error()
            tell(error == .offline ? "No internet" : "The service does not answer", .error)
        } catch {
            app.haptics.error()
            tell(error.localizedDescription, .error)
        }
    }

    private func restore() async {
        message = nil
        do {
            switch try await sets.restore() {
            case true?: showBought()
            case false?: tell("No active subscription for the sets was found.", .info)
            case nil: break
            }
        } catch {
            app.haptics.error()
            tell(error.localizedDescription, .error)
        }
    }

    private func tell(_ text: String, _ kind: InlineMessage.Kind) {
        message = (text, kind)
        AccessibilityNotification.Announcement(L10n.text(text)).post()
    }

    private func showBought() {
        guard phase != .bought else { return }
        app.haptics.success()
        withAnimation(.easeInOut(duration: 0.25)) { phase = .bought }
    }

    private func close() {
        let isBought = phase == .bought
        dismiss()
        if isBought { onUnlocked() }
    }
}
