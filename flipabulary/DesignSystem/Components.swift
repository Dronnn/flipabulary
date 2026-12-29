import SwiftUI

// MARK: - Layout shells

struct PageBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(AppColor.page.ignoresSafeArea())
    }
}

extension View {
    func pageBackground() -> some View { modifier(PageBackground()) }
}

/// Side by side; with the largest text sizes under each other, so that words are not cut or broken.
struct AdaptiveRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var alignment = VerticalAlignment.center
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// One word gets smaller before it is broken in the middle. Several words, and very long ones, take more lines.
    func keepingWhole(_ text: String) -> some View {
        // Chinese and Japanese (three bytes a sign) may break anywhere.
        let isOneWord = text.count <= 20 && text.utf8.count <= 40 && !text.contains(where: \.isWhitespace)
        return lineLimit(isOneWord ? 1 : nil).minimumScaleFactor(isOneWord ? 0.35 : 0.6)
    }
}

struct SectionHeader: View {
    let title: String
    /// At the end of the line, shown as it is.
    var note: String?

    var body: some View {
        HStack {
            Text(LocalizedStringKey(title))
                .sectionLabelStyle()
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(verbatim: note)
                    .font(AppFont.font(12, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
    }
}

// MARK: - Buttons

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

// MARK: - Controls

struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    var accessibilityIdentifier: String = "words.search"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppColor.textSecondary)
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            TextField("", text: $text, prompt: Text(LocalizedStringKey(placeholder)).foregroundStyle(AppColor.textMuted))
                .font(AppFont.font(15, .regular))
                .foregroundStyle(AppColor.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier(accessibilityIdentifier)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppColor.textMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .frame(height: 44)
        .background(
            RoundedRectangle(cornerRadius: AppMetrics.fieldRadius, style: .continuous)
                .fill(AppColor.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppMetrics.fieldRadius, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        )
    }
}

struct FilterChip: View {
    let title: String
    var count: Int?
    let isSelected: Bool
    let action: () -> Void
    var accessibilityIdentifier: String?

    var body: some View {
        Button(action: action) {
            (Text(LocalizedStringKey(title)) + (count.map { Text(verbatim: " \($0)") } ?? Text(verbatim: "")))
                .font(AppFont.font(13, .medium))
                .foregroundStyle(isSelected ? AppColor.onAccent : AppColor.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 32)
            .background(
                Capsule()
                    .fill(isSelected ? AppColor.accentInk : AppColor.surface)
            )
            .overlay(
                Capsule().stroke(isSelected ? .clear : AppColor.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityIdentifier ?? "words.filter.\(title.lowercased())")
    }
}

struct CompactToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            ZStack {
                Capsule()
                    .fill(configuration.isOn ? AppColor.accent : AppColor.divider)
                    .frame(width: 51, height: 31)
                Circle()
                    .fill(configuration.isOn ? AppColor.surface : AppColor.knobOff)
                    .frame(width: 27, height: 27)
                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    .offset(x: configuration.isOn ? 10 : -10)
            }
            .frame(width: 51, height: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(
                isOn: Binding(
                    get: { configuration.isOn },
                    set: { configuration.isOn = $0 }
                )
            ) {
                configuration.label
            }
        }
    }
}

struct StepperCapsule: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var accessibilityIdentifier: String?

    var body: some View {
        HStack(spacing: 0) {
            Button {
                value = max(range.lowerBound, value - 1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(value <= range.lowerBound)
            .accessibilityLabel(Text(verbatim: L10n.format("Decrease %@", L10n.text(label))))

            Text("\(value)")
                .font(AppFont.font(15, .semibold, upTo: 20))
                .monospacedDigit()
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(minWidth: 24)
                .accessibilityHidden(true)

            Button {
                value = min(range.upperBound, value + 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(value >= range.upperBound)
            .accessibilityLabel(Text(verbatim: L10n.format("Increase %@", L10n.text(label))))
        }
        .foregroundStyle(AppColor.textPrimary)
        .background(
            Capsule()
                .fill(AppColor.accentSoft)
                .frame(height: 31)
        )
        .overlay(
            Capsule().stroke(AppColor.divider, lineWidth: 1).frame(height: 31)
        )
        .frame(width: 112, height: 44)
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(value)")
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }
}

/// One of a few choices, all of them in sight.
struct ChoiceBar<Choice: Hashable>: View {
    let choices: [Choice]
    let selection: Choice
    let title: (Choice) -> String
    let accessibilityIdentifier: (Choice) -> String
    /// Smaller for long names.
    var fontSize: CGFloat = 13
    let select: (Choice) -> Void

    var body: some View {
        AdaptiveRow(spacing: 4) {
            ForEach(choices, id: \.self) { choice in
                let isSelected = choice == selection
                Button { select(choice) } label: {
                    Text(LocalizedStringKey(title(choice)))
                        .font(AppFont.font(fontSize, .semibold))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 6)
                        .foregroundStyle(isSelected ? AppColor.onAccent : AppColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(isSelected ? AppColor.accentStrong : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(accessibilityIdentifier(choice))
            }
        }
        .padding(4)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppColor.surface)
                .stroke(AppColor.divider, lineWidth: 1)
        }
    }
}

// MARK: - Surfaces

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

// MARK: - Word presentation

struct WordProgressBadge: View {
    let count: Int
    let threshold: Int

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text("\(count) / \(threshold)")
                .font(AppFont.font(11, .semibold))
                .foregroundStyle(AppColor.textSecondary)
                .monospacedDigit()
            RepeatBars(count: count, threshold: threshold)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of \(threshold) repeats")
    }
}

struct WordRow: View {
    let card: CardDisplayModel
    var showsChevron: Bool = true
    var longPressAction: (() -> Void)?
    var action: (() -> Void)?

    var body: some View {
        Group {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(.plain)
                    // Simultaneous: the button would swallow a plain long press inside a List.
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in longPressAction?() })
            } else {
                content
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text("Review")) {
            longPressAction?()
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            InitialTile(word: card.word, id: card.id)
            AdaptiveRow {
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.word)
                        .font(AppFont.rowWord())
                        .foregroundStyle(AppColor.textPrimary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(card.translation)
                        .font(AppFont.rowTranslation())
                        .foregroundStyle(AppColor.textSecondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                WordProgressBadge(count: card.repeatCount, threshold: card.threshold)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .frame(minHeight: 76)
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
    }

    private var accessibilityLabel: String {
        var parts = [
            card.word,
            card.translation,
            L10n.text(card.lifecycle.title),
            L10n.format("%lld of %lld repeats", card.repeatCount, card.threshold)
        ]
        if card.isDifficult { parts.append(L10n.text("Difficult")) }
        return parts.joined(separator: ", ")
    }
}

struct CategoryTile: View {
    let filter: CardFilter
    let count: Int
    let total: Int
    let isSelected: Bool
    let action: () -> Void

    private var tint: Color {
        switch filter {
        case .new: AppColor.blue
        case .learning: AppColor.sand
        case .learned: AppColor.mint
        case .difficult: AppColor.peach
        case .all: AppColor.accentSoft
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(LocalizedStringKey(filter.title))
                        .font(AppFont.font(13, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Text("\(count)")
                        .font(AppFont.statCount())
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: true, vertical: true)
                }
                Text("\(count) / \(total)")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                ProgressLine(value: .ratio(count, of: total), height: 4)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? AppColor.accent : .clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text(filter.title)), \(L10n.format("%lld of %lld", count, total))"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct DueHero: View {
    let due: Int
    let total: Int
    let label: String
    var ringSize: CGFloat = 110

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                ProgressRing(
                    progress: .ratio(total - due, of: total),
                    lineWidth: max(8, ringSize * 0.08),
                    size: ringSize,
                    label: "\(due) due"
                )
                VStack(spacing: 0) {
                    Text("\(due)")
                        .font(AppFont.font(ringSize * 0.27, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .monospacedDigit()
                    Text("due")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(label)
                    .font(AppFont.font(20, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("\(total) saved words")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .raisedSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(due) due, \(total) saved")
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

extension Binding {
    /// For alerts and dialogs about something: open while it is there, closing takes it away.
    func isPresent<Item>() -> Binding<Bool> where Value == Item? {
        Binding<Bool>(get: { wrappedValue != nil }, set: { if !$0 { wrappedValue = nil } })
    }
}

/// Seven round days. One always stays: switching everything off has a switch of its own.
struct WeekdayPicker: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiates
    let weekdays: Set<Int>
    let choose: (Set<Int>) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Days")
                .font(AppFont.fieldValue())
                .foregroundStyle(AppColor.textPrimary)
            HStack(spacing: 0) {
                ForEach(L10n.weekdays, id: \.self) { weekday in
                    let isChosen = weekdays.contains(weekday)
                    Button {
                        guard !isChosen || weekdays.count > 1 else { return app.haptics.selection() }
                        choose(weekdays.symmetricDifference([weekday]))
                    } label: {
                        Text(verbatim: L10n.calendar.veryShortWeekdaySymbols[weekday - 1])
                            .font(AppFont.font(11, .semibold))
                            .foregroundStyle(isChosen ? AppColor.onAccent : AppColor.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background {
                                Circle()
                                    .fill(isChosen ? AppColor.accentStrong : AppColor.accentSoft)
                                    .frame(width: 36, height: 36)
                            }
                            // Not by the colour alone.
                            .overlay(alignment: .bottom) {
                                if isChosen, differentiates { Capsule().fill(AppColor.accentStrong).frame(width: 14, height: 3) }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.calendar.weekdaySymbols[weekday - 1])
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .padding(16)
    }
}
