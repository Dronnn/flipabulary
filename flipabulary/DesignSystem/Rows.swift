import SwiftUI

struct GroupedSurface<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(
            RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
                .fill(AppColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous))
    }
}

/// A group of rows under its title.
struct TitledGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title)
            GroupedSurface { content }
        }
    }
}

private struct RowTitle: View {
    let title: String
    let detail: String?
    var color = AppColor.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title))
                .font(AppFont.fieldValue())
                .foregroundStyle(color)
            if let detail {
                Text(LocalizedStringKey(detail))
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SettingsRow: View {
    let title: String
    var value: String?
    var detail: String?
    var showsChevron: Bool = true
    var isDestructive: Bool = false
    var action: (() -> Void)?

    var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    rowContent
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
            } else {
                rowContent.accessibilityElement(children: .combine)
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            AdaptiveRow(spacing: 12) {
                RowTitle(title: title, detail: detail, color: isDestructive ? AppColor.danger : AppColor.textPrimary)
                Spacer(minLength: 0)
                if let value {
                    Text(value)
                        .font(AppFont.font(14, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct SettingsDivider: View {
    var inset: CGFloat = 16
    var body: some View {
        Rectangle()
            .fill(AppColor.divider)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

/// A row that shows what is chosen and opens the choice.
struct MenuRow<Items: View>: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    let value: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 8) {
                AdaptiveRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(AppFont.fieldValue())
                            .foregroundStyle(AppColor.textPrimary)
                        if let detail {
                            Text(detail)
                                .font(AppFont.caption())
                                .foregroundStyle(AppColor.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(verbatim: value)
                        .font(AppFont.font(14, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: detail == nil ? 52 : 60)
            .contentShape(Rectangle())
        }
    }
}

/// A row of a group that does something.
struct ActionRow: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(AppColor.accentStrong)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SettingsToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    var accessibilityIdentifier: String?

    var body: some View {
        AdaptiveRow(spacing: 12) {
            RowTitle(title: title, detail: detail)
            Spacer(minLength: 0)
            Toggle(isOn: $isOn) {
                Text(LocalizedStringKey(title))
            }
                .labelsHidden()
                .toggleStyle(CompactToggleStyle())
                .accessibilityIdentifier(accessibilityIdentifier ?? "")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}
