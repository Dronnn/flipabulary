import SwiftUI

struct StatCard: View {
    let count: Int
    let label: String
    var accessibilityIdentifier: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(count)")
                .font(AppFont.statCount())
                .foregroundStyle(AppColor.textPrimary)
                .monospacedDigit()
            Text(LocalizedStringKey(label))
                .font(AppFont.font(12, .medium))
                .foregroundStyle(AppColor.textSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 64, maxHeight: .infinity)
        .raisedSurface(radius: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text(label)), \(count)"))
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }
}

/// How much is done, from 0 to 1.
struct ProgressLine: View {
    let value: Double
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(AppColor.accent)
                .frame(width: proxy.size.width * min(1, max(0, value)))
        }
        .frame(height: height)
        .background(AppColor.divider, in: Capsule())
    }
}

struct EmptyStateView: View {
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(18, .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
            Text(LocalizedStringKey(message))
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                TextLinkButton(title: actionTitle, action: action)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
    }
}

struct InlineMessage: View {
    enum Kind { case error, info, success }

    let text: String
    var kind: Kind = .error

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
            Text(LocalizedStringKey(text))
                .font(AppFont.font(12, .regular))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(color)
        .padding(12)
        .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch kind {
        case .error: "exclamationmark.circle.fill"
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        }
    }

    private var color: Color {
        switch kind {
        case .error: AppColor.danger
        case .info: AppColor.textSecondary
        case .success: AppColor.success
        }
    }
}
