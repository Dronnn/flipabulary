import SwiftUI

/// One text of a card with its name, its error and the letters that are left.
struct CardFieldBlock: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let placeholder: LocalizedStringKey
    let limit: Int
    var error: String?
    var isRequired = false
    /// Several lines.
    var isLong = false
    /// Phonetic notation is never a dictionary word.
    var isNotation = false
    /// The AI is writing it, or has written it.
    var isWaiting = false
    var isFilled = false
    /// Room for the buttons that lie over the end of the line.
    var trailing: CGFloat = 0
    var identifier = ""
    let field: CardText
    let focus: FocusState<CardText?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(AppFont.sectionLabel())
                .foregroundStyle(AppColor.textSecondary)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(isWaiting ? Color.clear : AppColor.textMuted), axis: isLong ? .vertical : .horizontal)
                .font(AppFont.font(17, isLong ? .regular : .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(isLong ? 2...5 : 1...1)
                .focused(focus, equals: field)
                .textInputAutocapitalization(.sentences)
                // Spelling check and autocorrection follow the learner's iOS keyboard settings.
                .autocorrectionDisabled(isNotation)
                .accessibilityLabel(Text(label))
                .accessibilityIdentifier(identifier)
                .padding(.trailing, max(trailing, isFilled ? 32 : 0))
                .overlay(alignment: .leading) {
                    if isWaiting { CardFillPlaceholder(isLong: isLong) }
                }
                .overlay(alignment: .topTrailing) {
                    if isFilled {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColor.accent)
                            .accessibilityLabel("Filled in by AI")
                    }
                }
            HStack {
                if let error {
                    Text(verbatim: error)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.danger)
                } else if isRequired {
                    Text("Required")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
                if text.count > limit / 2 {
                    Text("\(max(0, limit - text.count)) left")
                        .font(AppFont.caption())
                        .foregroundStyle(text.count > limit ? AppColor.danger : AppColor.textMuted)
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 72)
    }
}
