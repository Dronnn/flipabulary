import SwiftUI

/// Decides who sees the "What's New" screen: learners who used an earlier version, once.
enum WhatsNew {
    /// Raise it together with the items below when a version brings something to show.
    static let version = "1.9"
    static let seenKey = "flipabulary.whatsNew.seen"

    struct Item: Identifiable {
        let icon: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey

        var id: String { icon }
    }

    static let items = [
        Item(
            icon: "applewatch",
            title: "Your words on Apple Watch",
            text: "Cards that turn over, a word list and the words you choose. Free."
        ),
        Item(
            icon: "clock",
            title: "On the watch face",
            text: "A new word every half hour, or how many words are waiting. In the Smart Stack the card turns over too."
        ),
        Item(
            icon: "envelope",
            title: "Write to the developer",
            text: "Questions and ideas are welcome. You find this in the settings."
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

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("What’s New")
                        .font(AppFont.screenTitle())
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.bottom, 4)
                    WatchPicture()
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
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The card on the watch, with a sample word.
private struct WatchPicture: View {
    var body: some View {
        let card = WidgetSnapshot.sample.stacks[0].cards[0]
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(verbatim: card.word).font(.system(size: 15, weight: .semibold, design: .rounded)).opacity(0.8)
                Text(verbatim: card.translation).font(.system(size: 24, weight: .bold, design: .rounded))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(Color(red: 0.12, green: 0.11, blue: 0.09))
            .padding(.horizontal, 10)
            .frame(width: 152, height: 104)
            .background(Color(red: 0.73, green: 0.6, blue: 0.88), in: .rect(cornerRadius: 26, style: .continuous))
            Text(verbatim: "1/12").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(.white.opacity(0.16), in: .capsule)
        }
        .padding(.top, 34)
        .padding(.bottom, 16)
        .padding(.horizontal, 10)
        .background(.black, in: .rect(cornerRadius: 42, style: .continuous))
        .padding(7)
        .background(Color(white: 0.25), in: .rect(cornerRadius: 49, style: .continuous))
        .overlay(alignment: .trailing) {
            Capsule().fill(Color(white: 0.25)).frame(width: 7, height: 34).offset(x: 6, y: -24)
        }
        .environment(\.dynamicTypeSize, .large)
    }
}
