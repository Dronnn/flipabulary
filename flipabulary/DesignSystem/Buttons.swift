import SwiftUI

struct CircleIconButton: View {
    let systemName: String
    let accessibilityLabel: String
    var filled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(filled ? AppColor.onAccent : AppColor.textPrimary)
                .frame(width: 44, height: 44)
                .background {
                    Circle()
                        .fill(filled ? AppColor.accentStrong : AppColor.surface)
                        .shadow(color: AppColor.shadow.opacity(0.08), radius: 12, y: 8)
                }
                .overlay {
                    if !filled {
                        Circle().stroke(AppColor.divider, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(accessibilityLabel)))
    }
}

struct PrimaryActionButton: View {
    let title: String
    var systemImage: String?
    var isEnabled: Bool = true
    var isWorking: Bool = false
    /// Out of work it keeps its place in the colours of the page.
    var isQuietWhenDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isWorking {
                    ProgressView().tint(AppColor.onAccent)
                } else if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(LocalizedStringKey(title))
            }
            .font(AppFont.primaryAction())
            .foregroundStyle(isQuiet ? AppColor.textSecondary : AppColor.onAccent)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: AppMetrics.actionHeight)
            .background(
                RoundedRectangle(cornerRadius: AppMetrics.primaryRadius, style: .continuous)
                    .fill(isEnabled ? AppColor.accentStrong : isQuiet ? AppColor.accentSoft : AppColor.textMuted.opacity(0.55))
                    .stroke(isQuiet ? AppColor.divider : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(ActionButtonStyle(dimsWhenDisabled: !isQuietWhenDisabled))
        .disabled(!isEnabled || isWorking)
    }

    private var isQuiet: Bool { isQuietWhenDisabled && !isEnabled && !isWorking }
}

/// Like the plain style, but a button with a disabled look of its own is not dimmed on top of it.
private struct ActionButtonStyle: ButtonStyle {
    let dimsWhenDisabled: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : isEnabled || !dimsWhenDisabled ? 1 : 0.5)
    }
}

/// A text or an icon as a button. All of its height answers to the finger, not only the letters.
struct TapAreaStyle: ButtonStyle {
    /// A coloured capsule with this space at the sides of the text.
    var pill: (color: Color, padding: CGFloat)?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, pill?.padding ?? 0)
            .frame(minHeight: pill == nil ? 44 : 40)
            .background(pill?.color ?? .clear, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : isEnabled ? 1 : 0.5)
    }
}

struct SecondaryActionButton: View {
    let title: String
    var systemImage: String?
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(LocalizedStringKey(title))
            }
            .font(AppFont.font(15, .semibold))
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            .foregroundStyle(isEnabled ? AppColor.textPrimary : AppColor.textMuted)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AppColor.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

struct TextLinkButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(14, .semibold))
                .foregroundStyle(AppColor.accentStrong)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
