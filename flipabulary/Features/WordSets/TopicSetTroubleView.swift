import SwiftUI

struct TopicSetTroubleView: View {
    let error: TopicSetError
    let kind: TopicSetKind
    let close: () -> Void
    let retry: () -> Void
    let change: () -> Void
    let addWord: () -> Void

    private static let top: CGFloat = 100

    var body: some View {
        VStack(spacing: 0) {
            TopicSetHeader(close: close)
                .padding(.horizontal, 20)
                .frame(maxWidth: 560)
            notice
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var notice: some View {
        switch error {
        case .offline:
            TopicSetNotice(icon: "wifi.slash", title: "No internet", text: "A set needs the internet. Your request is kept, try again later.", top: Self.top) {
                again
            }
        case .notUnderstood:
            TopicSetNotice(
                icon: "questionmark.circle", title: kind == .words ? "No words were found" : "No phrases were found",
                text: "Describe the topic in other words, for example “food and cooking”. No set was used up.", top: Self.top
            ) {
                PrimaryActionButton(title: "Change the request", action: change)
                    .accessibilityIdentifier("topic.change")
            }
        case .monthOver, .freeSetsOver:
            TopicSetNotice(
                icon: "calendar", title: "100 sets in a month",
                text: L10n.format("This is the limit of the subscription. New sets come on %@.", L10n.dayOfMonth(nextMonth)), top: Self.top
            ) {
                PrimaryActionButton(title: "Got it", action: close)
                    .accessibilityIdentifier("topic.ok")
            }
        case .notOffered:
            TopicSetNotice(icon: "globe", title: "Not available here", text: "Words by topic are not offered in your country.", top: Self.top) {
                PrimaryActionButton(title: "Add a word myself", action: addWord)
            }
        case .unavailable, .gone:
            TopicSetNotice(
                icon: "exclamationmark.icloud", title: "The service does not answer",
                text: "No set was used up. Your request is kept, try again in a few minutes.", top: Self.top
            ) {
                again
            }
        }
    }

    @ViewBuilder
    private var again: some View {
        PrimaryActionButton(title: "Try again", action: retry)
            .accessibilityIdentifier("topic.retry")
        TextLinkButton(title: "Add a word myself", action: addWord)
            .accessibilityIdentifier("topic.addWord")
    }

    /// The service counts the months in UTC.
    private var nextMonth: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = calendar.dateInterval(of: .month, for: Date())?.end ?? Date()
        // Noon, so that the day is the same in the west.
        return start.addingTimeInterval(12 * 3_600)
    }
}
