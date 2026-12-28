import SwiftUI

struct EmptyStateView: View {
    enum Action { case choose, showAll }

    let state: WatchEmptyState
    let perform: (Action) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 32, weight: .semibold)).foregroundStyle(WatchColor.accent)
                    .accessibilityHidden(true)
                Text(title).font(.system(.headline, design: .rounded, weight: .bold)).foregroundStyle(WatchColor.text)
                Text(message).font(.system(.footnote, design: .rounded, weight: .medium)).foregroundStyle(WatchColor.secondary)
                if let button {
                    Button { perform(button.action) } label: {
                        Text(button.title).font(.system(.callout, design: .rounded, weight: .bold)).foregroundStyle(WatchColor.ink)
                            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(WatchColor.accent, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    .padding(.top, 6)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private var icon: String {
        switch state {
        case .coming, .openPhone: "iphone"
        case .noWords, .emptySource: "tray.fill"
        case .sourceDeleted: "trash.fill"
        case .nothingWaiting, .nothingDifficult: "checkmark"
        }
    }

    private var title: LocalizedStringKey {
        switch state {
        case .coming: "Your words are on the way"
        case .openPhone: "Open Flipabulary on your iPhone"
        case .noWords, .emptySource: "No words yet"
        case .sourceDeleted: "This stack is gone"
        case .nothingWaiting: "All reviewed"
        case .nothingDifficult: "No difficult words"
        }
    }

    private var message: LocalizedStringKey {
        switch state {
        case .coming: "Keep your iPhone nearby. It takes a minute."
        case .openPhone: "Then your words appear here."
        case .noWords: "Add words on your iPhone."
        case .sourceDeleted, .emptySource: "Choose other words."
        case .nothingWaiting, .nothingDifficult: "You can look through the other words."
        }
    }

    private var button: (title: LocalizedStringKey, action: Action)? {
        switch state {
        case .coming, .openPhone, .noWords: nil
        case .sourceDeleted, .emptySource: ("Choose", .choose)
        case .nothingWaiting, .nothingDifficult: ("Show all", .showAll)
        }
    }
}
