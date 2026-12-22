import SwiftUI

typealias PracticeSubmit = (_ result: PracticeResult, _ given: String?, _ match: String?) -> Void

/// Quiz, Reverse quiz and the gap in a sentence: one tap is the answer.
struct PracticeChoiceView<Panel: View>: View {
    let mode: PracticeMode
    let word: PracticeWord
    let choices: [PracticeChoice]
    let feedback: PracticeFeedback?
    let submit: PracticeSubmit
    @ViewBuilder var panel: Panel
    @Environment(\.isPracticeCompact) private var isCompact
    @State private var chosen: UUID?

    var body: some View {
        PracticeLayout {
            VStack(spacing: isCompact ? 6 : feedback == nil ? 12 : 10) {
                if mode == .gap {
                    PracticeGapCard(word: word, isAnswered: feedback != nil)
                } else {
                    PracticePrompt(
                        word: word, side: mode == .reverseQuiz ? .translation : .word,
                        showsLabel: mode == .reverseQuiz, isAnswered: feedback != nil
                    )
                }
                Spacer(minLength: isCompact ? 0 : 16)
                ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                    option(choice, number: index + 1)
                }
            }
        } bottom: {
            if feedback == nil {
                SecondaryActionButton(title: "Don't know") { submit(.wrong, nil, nil) }
                    .accessibilityIdentifier("practice.dontKnow")
                    .padding(.horizontal, 20)
                    .padding(.vertical, isCompact ? 6 : 12)
                    .background(AppColor.page)
            } else {
                panel
            }
        }
    }

    private func option(_ choice: PracticeChoice, number: Int) -> some View {
        let isAnswered = feedback != nil
        let isWrongPick = isAnswered && chosen == choice.id && !choice.isRight
        let isRight = isAnswered && choice.isRight
        let color: Color? = isRight ? AppColor.success : isWrongPick ? AppColor.danger : nil
        return Button {
            guard !isAnswered else { return }
            chosen = choice.id
            submit(choice.isRight ? .right : .wrong, choice.isRight ? nil : choice.text, nil)
        } label: {
            HStack(spacing: 12) {
                Text(verbatim: "\(number)")
                    .font(AppFont.font(11.5, .bold))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(isAnswered ? AppColor.surface : AppColor.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
                    .accessibilityHidden(true)
                Text(verbatim: choice.text)
                    .font(AppFont.font(isCompact ? 16 : 17, .semibold))
                    .foregroundStyle(isAnswered && color == nil ? AppColor.textMuted : AppColor.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let color {
                    Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(color)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, isCompact ? 6 : 12)
            .frame(maxWidth: .infinity, minHeight: isCompact ? 44 : 58)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isAnswered && color == nil ? AppColor.page : AppColor.surface)
                    .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).fill((color ?? .clear).opacity(0.14)) }
                    .shadow(color: AppColor.shadow.opacity(isAnswered ? 0 : 0.06), radius: 8, y: 4)
            }
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(color ?? AppColor.divider, lineWidth: color == nil ? 1 : 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        // Not `disabled`: that would fade the answer.
        .allowsHitTesting(!isAnswered)
        .accessibilityIdentifier(choice.isRight ? "practice.choice.right" : "practice.choice.wrong")
    }
}

/// The example without the word; with it after the answer.
private struct PracticeGapCard: View {
    let word: PracticeWord
    let isAnswered: Bool
    @Environment(\.isPracticeCompact) private var isCompact

    var body: some View {
        VStack(spacing: 14) {
            sentence
                .font(AppFont.font(isCompact ? 21 : 24, .bold, relativeTo: .title2))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(verbatim: spoken))
            Rectangle().fill(AppColor.divider).frame(height: 1)
            VStack(spacing: 5) {
                Text("Translation").sectionLabelStyle()
                Text(verbatim: translation)
                    .font(AppFont.font(isCompact ? 16 : 17, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, isCompact ? 14 : 22)
        .frame(maxWidth: .infinity)
        .raisedSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practice.prompt")
    }

    private var gap: (line: String, ranges: [Range<String.Index>])? { PracticePool.gap(in: word) }

    /// Without a translated example only the word tells which of the options is meant.
    private var translation: String {
        gap.flatMap { PracticePool.gapTranslation(of: word, line: $0.line) } ?? word.translation
    }

    /// Underscores can be skipped by VoiceOver.
    private var spoken: String {
        guard let gap, !isAnswered else { return gap?.line ?? "" }
        return gap.ranges.reversed().reduce(into: gap.line) { $0.replaceSubrange($1, with: L10n.text("blank")) }
    }

    private var sentence: Text {
        guard let gap else { return Text(verbatim: "") }
        var result = Text(verbatim: "")
        var start = gap.line.startIndex
        for range in gap.ranges {
            result = result + Text(verbatim: String(gap.line[start..<range.lowerBound]))
                + (isAnswered ? Text(verbatim: String(gap.line[range])).foregroundColor(AppColor.success) : Text(verbatim: "______"))
            start = range.upperBound
        }
        return result + Text(verbatim: String(gap.line[start...]))
    }
}
