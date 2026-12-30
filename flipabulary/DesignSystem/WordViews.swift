import SwiftUI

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

extension Text {
    /// Chinese and Japanese share signs but draw them differently. Unless told, the system takes the shape by the languages of the phone.
    func written(in language: String?) -> Text {
        let own = language.map { Locale.Language(identifier: $0) }
        return typesettingLanguage(own ?? .init(identifier: "en"), isEnabled: ["zh", "yue", "ja"].contains(own?.languageCode?.identifier ?? ""))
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
                    Text(card.word).written(in: card.wordLanguage)
                        .font(AppFont.rowWord())
                        .foregroundStyle(AppColor.textPrimary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(card.translation).written(in: card.translationLanguage)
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
