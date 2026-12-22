import SwiftUI

/// The word with holes; what is typed fills them one after another.
struct PracticeMissingLettersView<Panel: View>: View {
    let word: PracticeWord
    let letters: MissingLetters
    let feedback: PracticeFeedback?
    let submit: PracticeSubmit
    @ViewBuilder var panel: Panel

    @State private var text = ""
    @State private var usedHint = false
    @FocusState private var isFocused: Bool

    private var isAnswered: Bool { feedback != nil }
    private var filled: Int { letters.hidden.filter { letters.letter(at: $0, typed: text) != nil }.count }

    var body: some View {
        PracticeLayout {
            VStack(alignment: .leading, spacing: 10) {
                PracticePrompt(word: word, side: .translation)
                    .padding(.bottom, 8)
                PracticeCaption(title: "Word", value: L10n.format("%lld of %lld", filled, letters.hidden.count))
                places
                    .environment(\.layoutDirection, word.direction)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: spoken))
                    .accessibilityIdentifier("practice.places")
                if !isAnswered {
                    PracticeCaption(title: "Your answer")
                        .padding(.top, 8)
                    PracticeAnswerField(text: $text, result: nil, label: "Missing letters", onSubmit: check)
                        .focused($isFocused)
                    HStack(spacing: 12) {
                        SecondaryActionButton(title: "Don't know") { submit(.wrong, nil, nil) }
                            .accessibilityIdentifier("practice.dontKnow")
                        PracticeSoftButton(title: "Hint") {
                            usedHint = true
                            text = letters.hint(typed: text, language: word.wordLanguage)
                            isFocused = true
                        }
                        .accessibilityIdentifier("practice.hint")
                    }
                    .padding(.top, 4)
                }
            }
        } bottom: {
            if isAnswered {
                panel
            } else {
                PrimaryActionButton(title: "Check", isEnabled: letters.canBeChecked(text), isQuietWhenDisabled: true, action: check)
                    .accessibilityIdentifier("practice.check")
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(AppColor.page)
            }
        }
        .onAppear { isFocused = true }
    }

    @ViewBuilder
    private var places: some View {
        if letters.letters.count <= 12 {
            HStack(spacing: 4) {
                ForEach(letters.letters.indices, id: \.self) { place($0).frame(maxWidth: 46) }
            }
        } else {
            FlowLayout(spacing: 4, lineSpacing: 6) {
                ForEach(letters.letters.indices, id: \.self) { place($0).frame(width: 32) }
            }
        }
    }

    private func place(_ index: Int) -> some View {
        let isHidden = letters.hidden.contains(index)
        let letter = letters.letter(at: index, typed: text)
        let isActive = !isAnswered && isHidden && letters.hidden.first { letters.letter(at: $0, typed: text) == nil } == index
        // "Don't know" judges nothing.
        let isWrong = feedback?.given != nil && isHidden && !letters.isRight(at: index, typed: text, language: word.wordLanguage)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return shape
            .fill(isWrong ? AppColor.danger.opacity(0.14) : letter == nil && !isActive ? .clear : AppColor.accentSoft)
            .overlay {
                shape.stroke(
                    isWrong ? AppColor.danger : isActive || letter != nil ? AppColor.accent : AppColor.divider,
                    style: StrokeStyle(lineWidth: isActive ? 2.5 : 1.5, dash: letter == nil && !isActive ? [5, 4] : [])
                )
            }
            .overlay {
                Text(verbatim: letter.map(String.init) ?? "_")
                    .font(AppFont.font(21, .bold))
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(letter != nil ? AppColor.textPrimary : isActive ? AppColor.accentInk : AppColor.textMuted)
            }
            .overlay(alignment: .topTrailing) {
                if isWrong {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(AppColor.surface, AppColor.danger)
                        .offset(x: 5, y: -7)
                }
            }
            .frame(height: 50)
    }

    /// Letter by letter, with the holes.
    private var spoken: String {
        letters.letters.indices
            .map { letters.letter(at: $0, typed: text).map(String.init) ?? L10n.text("empty") }
            .joined(separator: ", ")
    }

    private func check() {
        guard !isAnswered else { return }
        guard letters.canBeChecked(text) else { return isFocused = true }
        isFocused = false
        switch letters.verdict(typed: text, language: word.wordLanguage) {
        case .right: submit(usedHint ? .helped : .right, nil, nil)
        case .almost: submit(usedHint ? .helped : .almost, letters.text(typed: text), word.word)
        case .wrong: submit(.wrong, letters.text(typed: text), nil)
        }
    }
}
