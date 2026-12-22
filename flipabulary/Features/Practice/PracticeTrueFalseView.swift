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
                    Text(verbatim: word.word)
                        .font(AppFont.font(32, .semibold, relativeTo: .title))
                        .foregroundStyle(AppColor.textPrimary)
                    if let phonetic = word.phonetic {
                        Text(verbatim: phonetic)
                            .font(AppFont.font(14, .regular))
                            .foregroundStyle(AppColor.textSecondary)
                    }
                    Text(verbatim: statement.text)
                        .font(AppFont.font(22, .medium, relativeTo: .title2))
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
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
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
            .background {
                shape.fill(AppColor.surface)
                    .overlay { shape.fill((color ?? .clear).opacity(0.14)) }
                    .shadow(color: AppColor.shadow.opacity(isAnswered ? 0 : 0.06), radius: 8, y: 4)
            }
            .overlay(shape.stroke(color ?? AppColor.divider, lineWidth: color == nil ? 1 : 1.5))
            .overlay(alignment: .topTrailing) {
                if let color {
                    Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(color)
                        .padding(10)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isAnswered)
        .accessibilityIdentifier(isRight ? "practice.choice.right" : "practice.choice.wrong")
    }
}
