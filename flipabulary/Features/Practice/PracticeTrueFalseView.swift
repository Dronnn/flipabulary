import SwiftUI

/// A word with a translation that is right or not.
struct PracticeTrueFalseView<Panel: View>: View {
    let word: PracticeWord
    let statement: PracticeChoice
    let feedback: PracticeFeedback?
    let submit: PracticeSubmit
    @ViewBuilder var panel: Panel
    @State private var chosen: Bool?

    var body: some View {
        PracticeLayout {
            VStack(spacing: 12) {
                VStack(spacing: 10) {
                    Text(verbatim: word.word).written(in: word.wordLanguage)
                        .font(AppFont.font(36, .semibold, relativeTo: .title))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(verbatim: statement.text).written(in: word.translationLanguage)
                        .font(AppFont.font(24, .semibold, relativeTo: .title2))
                        .foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 26)
                .frame(maxWidth: .infinity)
                .raisedSurface()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("practice.prompt")
                Spacer(minLength: 16)
                HStack(spacing: 14) {
                    answer(false)
                    answer(true)
                }
            }
        } bottom: {
            if feedback != nil { panel }
        }
    }

    private func answer(_ value: Bool) -> some View {
        let isAnswered = feedback != nil
        let isRight = value == statement.isRight
        let color: Color? = !isAnswered ? nil : isRight ? AppColor.success : chosen == value ? AppColor.danger : nil
        return Button {
            guard !isAnswered else { return }
            chosen = value
            submit(isRight ? .right : .wrong, isRight ? nil : L10n.text(value ? "Yes" : "No"), nil)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: value ? "checkmark" : "xmark")
                    .font(.system(size: 17, weight: .bold))
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(value ? "Yes" : "No"))
                    .font(AppFont.font(19, .bold))
            }
            .foregroundStyle(isAnswered && color == nil ? AppColor.textSecondary : AppColor.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 84)
            .practiceOption(color, isRaised: !isAnswered)
            .overlay(alignment: .topTrailing) {
                if let color {
                    Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(color)
                        .padding(10)
                }
            }
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isAnswered)
        .accessibilityIdentifier(isRight ? "practice.choice.right" : "practice.choice.wrong")
    }
}
