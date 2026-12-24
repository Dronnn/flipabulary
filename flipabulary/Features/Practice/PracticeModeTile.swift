import SwiftUI

/// A mode to tick. One that cannot ask these words says what it needs.
struct PracticeModeTile: View {
    let mode: PracticeMode
    let isFitting: Bool
    let isChosen: Bool
    let action: () -> Void

    /// Two long words stand under each other, so that a word gets smaller before it is broken in the middle.
    private var title: String {
        let title = L10n.text(mode.title), words = title.split(separator: " ")
        return words.count == 2 && title.count > 14 ? words.joined(separator: "\n") : title
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: mode.systemImage)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isChosen ? AppColor.accentInk : AppColor.textSecondary)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(AppFont.font(14, isChosen ? .bold : .semibold))
                        .foregroundStyle(isFitting ? AppColor.textPrimary : AppColor.textSecondary)
                        // A soft hyphen marks where a very long word may be divided.
                        .lineLimit(title.split { $0.isWhitespace || $0 == "\u{AD}" }.count)
                        .minimumScaleFactor(0.4)
                    if !isFitting {
                        Text(LocalizedStringKey(mode.needs))
                            .font(AppFont.font(11, .regular))
                            .foregroundStyle(AppColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 2)
                Image(systemName: isChosen ? "checkmark.circle.fill" : isFitting ? "circle" : "questionmark.circle")
                    .font(.system(size: 20))
                    .foregroundStyle(isChosen ? AppColor.accentStrong : AppColor.textMuted.opacity(0.6))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 58, maxHeight: .infinity)
            .background(isChosen ? AppColor.accentSoft : AppColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isChosen ? AppColor.accent : AppColor.divider, lineWidth: isChosen ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityHint(isFitting ? Text(verbatim: "") : Text(LocalizedStringKey(mode.needs)))
        .accessibilityIdentifier("practice.mode.\(mode.rawValue)")
    }
}
