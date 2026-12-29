import StoreKit
import SwiftUI

/// What is sold, for how much, and how to get it back.
struct PracticePurchaseView: View {
    /// A practice waits behind the window.
    var startsPractice = false
    /// For a subscriber: only the purchase that ends the payments.
    var onlyForever = false
    let onUnlocked: () -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum Phase { case loading, offers, unavailable, bought }

    @State private var phase = Phase.loading
    @State private var offers: [PracticeOffer] = []
    @State private var chosen = PracticeTariff.year
    @State private var showsAll = false
    @State private var message: (text: String, kind: InlineMessage.Kind)?
    @State private var highlighted = 1
    @State private var managesSubscription = false

    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacy = URL(string: "https://mrmaier.com/flipabulary/privacy/")!

    private var access: PracticeAccess { app.services.practiceAccess }
    private var isBought: Bool { onlyForever ? access.isForever : access.isUnlocked }
    private var isLargeText: Bool { dynamicTypeSize.isAccessibilitySize }
    private var isWorking: Bool { access.isPurchasing }
    private var offer: PracticeOffer? { offers.first { $0.tariff == chosen } }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            AppColor.page.ignoresSafeArea()
            if phase == .bought {
                bought
            } else {
                window
            }
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close") { close() }
                .accessibilityIdentifier("purchase.close")
                .padding(.horizontal, 20)
                .padding(.top, 6)
        }
        .task { await load() }
        // Approved by a parent, or bought on another device, while the window is open.
        .onChange(of: isBought) { _, isBought in
            if isBought { showBought() }
        }
        .manageSubscriptionsSheet(isPresented: $managesSubscription)
    }

    // MARK: Window

    private var window: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                modes
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cram and games").sectionLabelStyle()
                    Text("Cram and play as much as you like")
                        .font(AppFont.font(26, .bold, relativeTo: .title))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                benefits
                switch phase {
                case .loading: loading
                case .unavailable: unavailable
                default: tariffs
                }
                if app.services.topicSets.isOffered { setsNote }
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

    private var modes: some View {
        HStack(spacing: 8) {
            ForEach(Array([PracticeMode.quiz, .pairs, .letters].enumerated()), id: \.element) { index, mode in
                let isHighlighted = index == highlighted
                Image(systemName: mode.systemImage)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .frame(width: 48, height: 48)
                    .background(
                        isHighlighted ? AppColor.accentSoft : AppColor.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(isHighlighted ? AppColor.accent : AppColor.divider, lineWidth: 1)
                    )
                    .offset(y: isHighlighted ? -8 : 0)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { highlighted = (highlighted + 1) % 3 }
            }
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach([
                "All modes of Cram: quiz, letters, typing and others",
                "All eight games: word search, bingo, falling words and others",
                "Any number of words and rounds, every day",
                "Your mistakes gathered for another go",
                "New modes and games are included"
            ], id: \.self) { text in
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

    /// Said before the purchase, so that nobody finds it out after paying.
    private var setsNote: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .foregroundStyle(AppColor.accentStrong)
                .accessibilityHidden(true)
            Text("Word sets by topic are not included: they are made by an AI service outside the app.")
                .font(AppFont.font(13, .regular))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("purchase.setsNote")
    }

    private var loading: some View {
        GroupedSurface {
            ForEach(0..<3, id: \.self) { index in
                if index > 0 { SettingsDivider(inset: 52) }
                HStack(spacing: 14) {
                    Circle().fill(AppColor.divider).frame(width: 22, height: 22)
                    RoundedRectangle(cornerRadius: 6).fill(AppColor.divider).frame(width: 110, height: 14)
                    Spacer()
                    RoundedRectangle(cornerRadius: 6).fill(AppColor.divider).frame(width: 54, height: 14)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 60)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading App Store options…")
    }

    private var unavailable: some View {
        VStack(spacing: 8) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 56, height: 56)
                .background(AppColor.accentSoft, in: Circle())
                .accessibilityHidden(true)
            Text("The store is not available")
                .font(AppFont.font(18, .bold))
                .foregroundStyle(AppColor.textPrimary)
            Text("The App Store could not be reached. Check your internet connection and try again.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(18)
        .frame(maxWidth: .infinity)
        .raisedSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("purchase.unavailable")
    }

    @ViewBuilder
    private var tariffs: some View {
        let main = offers.filter { [.year, .month, .forever].contains($0.tariff) }
        let others = offers.filter { !main.contains($0) }
        let shown = showsAll || main.isEmpty ? offers : main
        GroupedSurface {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, offer in
                if index > 0 { SettingsDivider(inset: 52) }
                row(offer)
            }
        }
        if !main.isEmpty, !others.isEmpty {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showsAll.toggle() }
                // A hidden choice must not be bought.
                if !showsAll, others.contains(where: { $0.tariff == chosen }) { chosen = main[0].tariff }
            } label: {
                HStack {
                    Text("More options")
                    Spacer()
                    Image(systemName: showsAll ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .font(AppFont.font(14.5, .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("purchase.more")
        }
    }

    private func row(_ offer: PracticeOffer) -> some View {
        let isChosen = offer.tariff == chosen
        let columns = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button {
            chosen = offer.tariff
            message = nil
            app.haptics.selection()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isChosen ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isChosen ? AppColor.accentStrong : AppColor.textMuted.opacity(0.6))
                    .accessibilityHidden(true)
                columns {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalizedStringKey(offer.tariff.title))
                            .font(AppFont.font(16, .semibold))
                            .foregroundStyle(AppColor.textPrimary)
                        Text(verbatim: detail(offer))
                            .font(AppFont.caption())
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    .multilineTextAlignment(.leading)
                    if !isLargeText { Spacer(minLength: 8) }
                    VStack(alignment: isLargeText ? .leading : .trailing, spacing: 4) {
                        Text(verbatim: offer.price)
                            .font(AppFont.font(16, .bold))
                            .foregroundStyle(AppColor.textPrimary)
                        if let saving = offer.saving {
                            Text(verbatim: L10n.format("Save %@", L10n.percent(saving)))
                                .font(AppFont.font(11, .bold))
                                .foregroundStyle(AppColor.success)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(AppColor.success.opacity(0.12), in: Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .background {
                if isChosen {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppColor.accentSoft)
                        .stroke(AppColor.accent, lineWidth: 1.5)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("purchase.\(offer.tariff.rawValue)")
    }

    private func detail(_ offer: PracticeOffer) -> String {
        if let price = offer.pricePerMonth { return L10n.format("%@ a month", price) }
        return L10n.text(offer.tariff == .forever ? "one payment" : "every month")
    }

    private var bottom: some View {
        VStack(spacing: 10) {
            if let message { InlineMessage(text: message.text, kind: message.kind) }
            if !isLargeText { freeNote }
            if phase == .unavailable {
                PrimaryActionButton(title: "Try again") { Task { await load() } }
                    .accessibilityIdentifier("purchase.retry")
            } else {
                PrimaryActionButton(
                    title: offer.map(buttonTitle) ?? "Continue", isEnabled: offer != nil && !isWorking, isWorking: isWorking
                ) { Task { await buy() } }
                    .accessibilityIdentifier("purchase.buy")
                if !isLargeText { renewalNote }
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
            renewalNote
            links
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var freeNote: some View {
        // The area to tap reaches into the gaps, so that no price is pushed out of sight.
        WhatIsFreeLink(text: "Cards, widgets and Memory stay free.").padding(.vertical, -12)
    }

    @ViewBuilder
    private var renewalNote: some View {
        if let offer, phase == .offers {
            Text(LocalizedStringKey(
                offer.tariff == .forever
                    ? "One payment, no subscription."
                    : "Renews by itself. Cancel at any time in the App Store."
            ))
            .font(AppFont.font(11, .regular))
            .foregroundStyle(AppColor.textSecondary)
            if onlyForever {
                Text("Your subscription does not end by itself. Cancel it after the purchase.")
                    .font(AppFont.font(13.5, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("purchase.cancelNote")
            }
        }
    }

    private var links: some View {
        let layout = isLargeText ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            if !onlyForever {
                Button("Restore") { Task { await restore() } }
                    .disabled(isWorking)
                    .accessibilityIdentifier("purchase.restore")
                if !isLargeText { Text(verbatim: "·").accessibilityHidden(true) }
            }
            Link("Terms", destination: Self.terms)
            if !isLargeText { Text(verbatim: "·").accessibilityHidden(true) }
            Link("Privacy", destination: Self.privacy)
        }
        .buttonStyle(PurchaseLinkStyle())
        .font(AppFont.caption())
        .foregroundStyle(AppColor.textSecondary)
    }

    private func buttonTitle(_ offer: PracticeOffer) -> String {
        switch offer.tariff {
        case .year: L10n.format("Continue for %@ a year", offer.price)
        case .halfYear: L10n.format("Continue for %@ every 6 months", offer.price)
        case .quarter: L10n.format("Continue for %@ every 3 months", offer.price)
        case .month: L10n.format("Continue for %@ a month", offer.price)
        case .forever: L10n.format("Buy for %@", offer.price)
        }
    }

    // MARK: Bought

    private var bought: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(AppColor.surface)
                .frame(width: 84, height: 84)
                .background(AppColor.success, in: Circle())
                .padding(.bottom, 20)
                .accessibilityHidden(true)
            Text("Cram and games").sectionLabelStyle()
            Text("Purchase complete")
                .font(AppFont.screenTitle())
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Everything is open: all modes and all games, and the future ones too.")
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
            if startsPractice {
                Text("The window closes and the practice begins.")
                    .font(AppFont.font(13.5, .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer()
            Spacer()
            if access.isForever, access.hasSubscription {
                Text("A subscription still runs beside it. You can cancel it.")
                    .font(AppFont.font(13.5, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Button("Manage subscription") { managesSubscription = true }
                    .buttonStyle(PurchaseLinkStyle())
                    .font(AppFont.font(16, .semibold))
                    .foregroundStyle(AppColor.accentInk)
                    .accessibilityIdentifier("purchase.manage")
            }
            PrimaryActionButton(title: startsPractice ? "Let's go" : "Done", action: close)
                .accessibilityIdentifier("purchase.done")
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    // MARK: Actions

    private func load() async {
        phase = .loading
        message = nil
        await access.refresh()
        guard !isBought else { return showBought() }
        if access.isPending { tell("The purchase waits for approval. Cram opens as soon as it is approved.", .info) }
        offers = ((try? await access.store.offers()) ?? []).filter { !onlyForever || $0.tariff == .forever }
        if !offers.contains(where: { $0.tariff == chosen }), let first = offers.first { chosen = first.tariff }
        if phase != .bought { phase = offers.isEmpty ? .unavailable : .offers }
    }

    private func buy() async {
        message = nil
        do {
            switch try await access.purchase(chosen, besideSubscription: onlyForever) {
            case .bought: showBought()
            case .pending: tell("The purchase waits for approval. Cram opens as soon as it is approved.", .info)
            case .cancelled, nil: break
            }
        } catch {
            app.haptics.error()
            tell(error.localizedDescription, .error)
        }
    }

    private func restore() async {
        message = nil
        do {
            switch try await access.restore() {
            case true?: showBought()
            case false?: tell("No active purchase of Cram was found.", .info)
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

/// The small links under a purchase.
struct PurchaseLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

extension PracticeTariff {
    var title: String {
        switch self {
        case .month: "Month"
        case .quarter: "3 months"
        case .halfYear: "Half a year"
        case .year: "Year"
        case .forever: "Forever"
        }
    }
}
