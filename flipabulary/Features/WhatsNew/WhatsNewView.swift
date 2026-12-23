import SwiftUI

/// Decides who sees the "What's New" screen: learners who used an earlier version, once.
enum WhatsNew {
    /// Raise it together with the items below when a version brings something to show.
    static let version = "1.7"
    static let seenKey = "flipabulary.whatsNew.seen"

    struct Item: Identifiable {
        let icon: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        /// Can be tried at once.
        var opensPractice = false

        var id: String { icon }
    }

    static let items = [
        Item(
            icon: "bolt.fill",
            title: "Cram",
            text: "Quizzes, pairs, letters, typing and more. The first three days are free, and the cards stay free.",
            opensPractice: true
        ),
        Item(
            icon: "bookmark",
            title: "Word sets",
            text: "Collect words from any stacks into a set of your own: for Cram and for widgets. Find them in Stacks."
        ),
        Item(
            icon: "mic",
            title: "Your own voice",
            text: "Record how a word sounds and listen to it on the cards."
        ),
        Item(
            icon: "stairs",
            title: "Ladder of repeats",
            text: "The statistics of a word show how far it has come. Tap a bar to move it."
        ),
        Item(
            icon: "chart.bar",
            title: "Learned words",
            text: "A chart in Statistics shows how many words you learn each day."
        ),
        Item(
            icon: "exclamationmark.circle",
            title: "Missed words",
            text: "After a review you see the words you missed and can practice them right away."
        ),
        Item(
            icon: "hand.tap",
            title: "Press and hold",
            text: "Hold a word in the list to review just this one."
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
    let tryPractice: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("What’s New")
                        .font(AppFont.screenTitle())
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                    ForEach(WhatsNew.items, content: row)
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
                if item.opensPractice {
                    TextLinkButton(title: "Try it now") {
                        tryPractice()
                        dismiss()
                    }
                    .accessibilityIdentifier("whatsNew.practice")
                }
            }
        }
        .accessibilityElement(children: item.opensPractice ? .contain : .combine)
    }
}
