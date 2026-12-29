import SwiftUI

/// What the learner sees after an answer.
struct PracticeFeedback: Equatable {
    var result: PracticeResult
    let word: PracticeWord
    /// What was answered, when it was wrong or almost right.
    var given: String?
    /// The text the typed answer was closest to.
    var match: String?
    /// The whole sentence, when it was asked.
    var sentence: String?
    var isRepeat = false
}

/// Right or wrong, the full pair, what was answered.
struct PracticeFeedbackPanel: View {
    let feedback: PracticeFeedback
    let countAsRight: (() -> Void)?
    let next: () -> Void
    /// The window of the dictionary lies over the exercise.
    let covered: (Bool) -> Void
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var isFocused: Bool
    @State private var speechProblem: SpeechProblem?

    private var isRight: Bool { feedback.result.countsAsRight }
    private var color: Color { isRight ? AppColor.success : AppColor.danger }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Long texts in large type scroll; the buttons stay on the screen.
            ViewThatFits(in: .vertical) {
                verdict
                ScrollView { verdict }
            }
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)
            // Under the pair, in the space between the texts and the buttons.
            HStack(spacing: 8) {
                DictionaryButton(word: feedback.word.word, insets: EdgeInsets(top: -10, leading: 35, bottom: -10, trailing: 0), isOpenChanged: covered)
                Spacer(minLength: 0)
                if let heard { CardSoundButton(word: heard, problem: $speechProblem) }
            }
            if let countAsRight {
                SecondaryActionButton(title: "Count as right", action: countAsRight)
                    .accessibilityIdentifier("practice.countAsRight")
            }
            PrimaryActionButton(title: "Next", action: next)
                .accessibilityIdentifier("practice.continue")
        }
        .padding(20)
        .overlay(alignment: .top) {
            Capsule()
                .fill(AppColor.divider)
                .frame(width: 36, height: 4)
                .padding(.top, 8)
                .accessibilityHidden(true)
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(AppColor.surface)
                .stroke(AppColor.divider, lineWidth: 1)
                .shadow(color: AppColor.shadow.opacity(0.12), radius: 14, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .task { isFocused = true }
        .speechProblem($speechProblem)
        .onChange(of: speechProblem == nil) { _, isGone in covered(!isGone) }
        .onChange(of: app.voice.isHeard(feedback.word.id)) { _, isHeard in
            guard isHeard, !hasListened else { return }
            // Who listens goes on by hand.
            hasListened = true
            covered(true)
            covered(false)
        }
        .onDisappear { if app.voice.isHeard(feedback.word.id) { app.sound.stop() } }
    }

    @State private var hasListened = false

    /// After the answer the word can be heard, as on a card.
    private var heard: HeardWord? {
        guard let card = app.library.card(id: feedback.word.id) else { return nil }
        let word = app.heard(card)
        switch app.voice.source(of: word) {
        case .recording, .speech, .needsLanguage, .noVoice: return word
        case .silent, .nothing: return nil
        }
    }

    private var verdict: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 25))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.font(16, .bold))
                        .foregroundStyle(color)
                    Spacer(minLength: 8)
                    if let note {
                        Text(LocalizedStringKey(note))
                            .font(AppFont.font(11.5, .semibold))
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
                if let sentence = feedback.sentence {
                    Text(verbatim: sentence)
                        .font(AppFont.font(16, .semibold))
                        .foregroundStyle(isRight ? AppColor.textPrimary : AppColor.success)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(verbatim: pair)
                    .font(AppFont.font(14, isRight ? .medium : .semibold))
                    .foregroundStyle(isRight || feedback.sentence != nil ? AppColor.textPrimary : AppColor.success)
                    .fixedSize(horizontal: false, vertical: true)
                if feedback.result == .almost, let given = feedback.given, let match = feedback.match {
                    Rectangle()
                        .fill(AppColor.success.opacity(0.4))
                        .frame(height: 1)
                        .padding(.vertical, 5)
                    PracticeDifference(given: given, match: match)
                } else if feedback.result == .wrong, let given = feedback.given {
                    Text("Your answer: \(given)")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityFocused($isFocused)
        .accessibilityIdentifier("practice.feedback")
    }

    private var title: String {
        switch feedback.result {
        case .right, .helped: "Right!"
        case .almost: "Almost right"
        case .wrong: "Wrong"
        }
    }

    private var note: String? {
        switch feedback.result {
        case .right: feedback.isRepeat ? nil : "First try"
        case .almost, .helped: "Counted"
        case .wrong: "Comes back until it is right"
        }
    }

    private var pair: String {
        [feedback.word.word, feedback.word.shownPhonetic, "—", feedback.word.translation].compactMap { $0 }.joined(separator: " ")
    }
}

/// Both texts letter by letter in columns: what is missing leaves a gap, what is right instead is marked.
private struct PracticeDifference: View {
    typealias Column = (given: Character?, match: Character?, differs: Bool)

    let given: String
    let match: String
    private var marks: (typed: Set<Int>, saved: Set<Int>) { AnswerCheck.differences(typed: given, saved: match) }
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 24

    /// Letters that join or run from right to left would fall apart in tiles, and a long text would fill the screen.
    private var fitsTiles: Bool {
        max(given.count, match.count) <= 24 && !(given + match).unicodeScalars.contains {
            (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value)
        }
    }

    private var columns: [Column] {
        let marks = marks
        let given = Array(given), match = Array(match)
        var result: [Column] = []
        var i = 0, j = 0
        while i < given.count || j < match.count {
            let isExtra = marks.typed.contains(i), isMissing = marks.saved.contains(j)
            switch (isExtra, isMissing) {
            case (true, false): result.append((given[i], nil, true)); i += 1
            case (false, true): result.append((nil, match[j], true)); j += 1
            default:
                result.append((i < given.count ? given[i] : nil, j < match.count ? match[j] : nil, isExtra))
                i += 1
                j += 1
            }
        }
        return result
    }

    var body: some View {
        Group {
            if fitsTiles { tiles } else { lines }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text("You")): \(given). \(L10n.text("Right")): \(match)"))
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 6) {
            line("You", given, marks.typed, color: AppColor.danger)
            line("Right", match, marks.saved, color: AppColor.accentStrong)
        }
    }

    private func line(_ title: String, _ text: String, _ marked: Set<Int>, color: Color) -> some View {
        var letters = AttributedString()
        for (offset, letter) in text.enumerated() {
            var part = AttributedString(String(letter))
            if marked.contains(offset) {
                part.foregroundColor = color
                part.underlineStyle = .single
            }
            letters += part
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            label(title)
            Text(letters)
                .font(AppFont.font(16, .semibold))
                .foregroundStyle(AppColor.textPrimary)
        }
    }

    private var tiles: some View {
        let columns = columns
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                label("You")
                label("Right")
            }
            // A long text goes on in the next line, both rows together.
            FlowLayout(spacing: 2, lineSpacing: 8) {
                ForEach(columns.indices, id: \.self) { index in
                    let column = columns[index]
                    let differs = column.differs
                    VStack(spacing: 8) {
                        tile(column.given, fill: differs ? AppColor.accentSoft : AppColor.surface, ink: differs ? AppColor.accentInk : AppColor.textPrimary, isMarked: differs)
                        tile(column.match, fill: differs ? AppColor.accentStrong : AppColor.surface, ink: differs ? AppColor.onAccent : AppColor.textPrimary, isMarked: differs)
                    }
                }
            }
        }
    }

    private func label(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(AppFont.font(10.5, .semibold))
            .foregroundStyle(AppColor.textSecondary)
            .frame(minWidth: 36, minHeight: height, alignment: .leading)
    }

    private func tile(_ letter: Character?, fill: Color, ink: Color, isMarked: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Text(verbatim: letter.map(String.init) ?? "_")
            .font(AppFont.font(13.5, .bold))
            .foregroundStyle(letter == nil ? AppColor.accentInk : ink)
            .frame(width: width, height: height)
            .background(letter == nil ? AppColor.accentSoft : fill, in: shape)
            .overlay(shape.stroke(isMarked ? AppColor.accent : AppColor.divider, style: StrokeStyle(lineWidth: isMarked ? 1.5 : 1, dash: letter == nil ? [3, 2] : [])))
    }
}
