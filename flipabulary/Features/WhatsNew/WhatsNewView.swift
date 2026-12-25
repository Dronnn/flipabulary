import SwiftUI

/// Decides who sees the "What's New" screen: learners who used an earlier version, once.
enum WhatsNew {
    /// Raise it together with the items below when a version brings something to show.
    static let version = "1.8"
    static let seenKey = "flipabulary.whatsNew.seen"

    struct Item: Identifiable {
        let icon: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        /// Can be tried at once.
        var opensLockScreen = false

        var id: String { icon }
    }

    static let items = [
        Item(
            icon: "lock.iphone",
            title: "Your words on the Lock Screen",
            text: "Under the clock, above it, or as a number of words to review. Free.",
            opensLockScreen: true
        ),
        Item(
            icon: "rectangle.on.rectangle",
            title: "Live words",
            text: "A large card on the Lock Screen. The button “Next” shows the next word."
        ),
        Item(
            icon: "square.grid.2x2",
            title: "New widgets",
            text: "A card that turns over and a countdown to your next review. Each widget has its own words."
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
    let setUpLockScreen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("What’s New")
                        .font(AppFont.screenTitle())
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                    LockScreenDemo()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .frame(maxWidth: .infinity)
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
                if item.opensLockScreen {
                    TextLinkButton(title: "Set up") {
                        setUpLockScreen()
                        dismiss()
                    }
                    .accessibilityIdentifier("whatsNew.lockScreen")
                }
            }
        }
        .accessibilityElement(children: item.opensLockScreen ? .contain : .combine)
    }
}
