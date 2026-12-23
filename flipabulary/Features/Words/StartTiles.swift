import SwiftUI

/// The two ways to work with the words of the list, side by side: the review of today and Cram.
struct StartTiles: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let due: Int
    /// Set when one review brings fewer words than are due.
    let perSession: Int?

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 11))
            : AnyLayout(HStackLayout(spacing: 11))
        layout {
            StartTile(
                title: "Review",
                systemImage: due > 0 ? "play.fill" : "checkmark",
                details: due > 0
                    ? [L10n.format("%lld due today", due), perSession.map { L10n.format("%lld per session", $0) }].compactMap { $0 }
                    : [L10n.text("All caught up")],
                isFilled: due > 0
            ) {
                app.startReview(scopeID: app.selectedStackID)
            }
            .accessibilityIdentifier("words.review")
            StartTile(
                title: "Cram",
                systemImage: "bolt.fill",
                details: [L10n.text(app.services.practiceAccess.badge ?? "Quiz, pairs, letters and more")]
            ) {
                app.startPractice()
            }
            .accessibilityIdentifier("words.practice")
        }
        // Both as high as the higher one.
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct StartTile: View {
    let title: String
    let systemImage: String
    let details: [String]
    var isFilled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isFilled ? AppColor.onAccent : AppColor.accentInk)
                    Text(LocalizedStringKey(title))
                        .font(AppFont.font(17, .bold))
                        .foregroundStyle(isFilled ? AppColor.onAccent : AppColor.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                ForEach(details, id: \.self) { line in
                    Text(verbatim: line)
                        .font(AppFont.caption())
                        .foregroundStyle(isFilled ? AppColor.onAccent : AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: .infinity, alignment: .leading)
            .raisedSurface(radius: 16, fill: isFilled ? AppColor.accentStrong : AppColor.surface, border: !isFilled)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
