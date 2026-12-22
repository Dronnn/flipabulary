import SwiftUI

/// Typing the word, or its translation.
struct PracticeTypingView<Panel: View>: View {
    let word: PracticeWord
    let side: PracticeSide
    let accepted: [String]
    let others: [String]
    let feedback: PracticeFeedback?
    let submit: PracticeSubmit
    @ViewBuilder var panel: Panel

    @State private var text = ""
    @State private var usedHint = false
    @FocusState private var isFocused: Bool

    private var language: String? { side == .word ? word.wordLanguage : word.translationLanguage }
    private var isEmpty: Bool { text.allSatisfy(\.isWhitespace) }

    var body: some View {
        PracticeLayout {
            VStack(alignment: .leading, spacing: 10) {
                PracticePrompt(word: word, side: side.other)
                    .padding(.bottom, 8)
                Text("Your answer")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                field
                if feedback == nil {
                    HStack(spacing: 12) {
                        SecondaryActionButton(title: "Don't know") { submit(.wrong, nil, nil) }
                            .accessibilityIdentifier("practice.dontKnow")
                        PracticeSoftButton(title: "Hint", action: hint)
                            .accessibilityIdentifier("practice.hint")
                    }
                    .padding(.top, 4)
                }
            }
        } bottom: {
            if feedback == nil {
                PrimaryActionButton(title: "Check", isEnabled: !isEmpty, action: check)
                    .accessibilityIdentifier("practice.check")
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(AppColor.page)
            } else {
                panel
            }
        }
        .onAppear { isFocused = true }
        .onChange(of: feedback) { _, feedback in
            if feedback != nil { isFocused = false }
        }
    }

    private var field: some View {
        let color: Color = switch feedback?.result {
        case nil: AppColor.accent
        case .wrong: AppColor.danger
        default: AppColor.success
        }
        return HStack {
            TextField("", text: $text)
                .font(AppFont.font(21, .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .focused($isFocused)
                // Suggestions and corrections would type the answer.
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit(check)
                .disabled(feedback != nil)
                .accessibilityLabel("Your answer")
                .accessibilityIdentifier("practice.answer")
            if let result = feedback?.result {
                Image(systemName: result.countsAsRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 58)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppColor.surface)
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).fill((feedback == nil ? .clear : color).opacity(0.14)) }
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(color, lineWidth: 1.5))
    }

    private func check() {
        guard feedback == nil else { return }
        // Return on an empty field keeps the keyboard.
        guard !isEmpty else { return isFocused = true }
        let result = AnswerCheck(typed: text, accepted: accepted, otherAnswers: others, language: language)
        switch result.verdict {
        case .right: submit(usedHint ? .helped : .right, nil, result.match)
        case .almost: submit(usedHint ? .helped : .almost, text, result.match)
        case .wrong: submit(.wrong, text, result.match)
        }
    }

    /// Keeps the right beginning and adds one letter.
    private func hint() {
        guard let answer = accepted.first.flatMap({ AnswerText.variants(of: $0).first }) else { return }
        let right = zip(text, answer).prefix {
            AnswerText.key(String($0), language: language) == AnswerText.key(String($1), language: language)
        }.count
        guard right < answer.count else { return }
        usedHint = true
        var next = answer.prefix(right + 1)
        // A space is no help.
        if next.last?.isWhitespace == true { next = answer.prefix(right + 2) }
        text = String(next)
        isFocused = true
    }
}
