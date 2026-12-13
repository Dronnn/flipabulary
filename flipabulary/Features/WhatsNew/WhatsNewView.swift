import SwiftUI
import UIKit

/// Decides who sees the "What's New" screen: learners who used an earlier version, once.
enum WhatsNew {
    /// Raise it together with the items below when a version brings something to show.
    static let version = "1.6"
    static let seenKey = "flipabulary.whatsNew.seen"

    struct Item: Identifiable {
        let icon: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        var onlyPad = false

        var id: String { icon }
    }

    static let items = [
        Item(
            icon: "lightbulb",
            title: "Helpful hints",
            text: "The editor tells you when a word is already saved with another translation or the other way round."
        ),
        Item(
            icon: "textformat.abc.dottedunderline",
            title: "Spelling check",
            text: "Typos are underlined while you add a word."
        ),
        Item(
            icon: "arrow.counterclockwise",
            title: "Repeats on time",
            text: "A word you forgot comes back as soon as its time is up, not at the end of the session."
        ),
        Item(
            icon: "rectangle.split.2x1",
            title: "Two windows on iPad",
            text: "Open Flipabulary twice: each window works on its own.",
            onlyPad: true
        ),
        Item(
            icon: "globe",
            title: "Your language everywhere",
            text: "Every screen and reminder now uses the language you choose in the app."
        ),
        Item(
            icon: "bolt",
            title: "Faster and more reliable",
            text: "Large libraries open, import and merge without freezing, and many bugs are fixed."
        )
    ]

    /// True once after an update. New learners have the onboarding instead.
    static func shouldShow(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.string(forKey: seenKey) != version else { return false }
        guard defaults.bool(forKey: OnboardingStore.completedKey) else {
            markSeen(defaults: defaults)
            return false
        }
        return true
    }

    static func markSeen(defaults: UserDefaults = .standard) {
        defaults.set(version, forKey: seenKey)
    }
}

struct WhatsNewView: View {
    @Environment(\.dismiss) private var dismiss

    private var items: [WhatsNew.Item] {
        WhatsNew.items.filter { !$0.onlyPad || UIDevice.current.userInterfaceIdiom == .pad }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("What’s New")
                        .font(AppFont.screenTitle())
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                    ForEach(items, content: row)
                }
                .frame(maxWidth: 480, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.top, 40)
                .padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)

            PrimaryActionButton(title: "Continue") { dismiss() }
                .accessibilityIdentifier("whatsNew.continue")
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
        }
        .background(AppColor.page.ignoresSafeArea())
        .onAppear { WhatsNew.markSeen() }
    }

    private func row(_ item: WhatsNew.Item) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: item.icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(AppColor.accentStrong)
                .frame(width: 44, height: 44)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                Text(item.text)
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
