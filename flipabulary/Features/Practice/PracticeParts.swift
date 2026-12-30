import SwiftUI

extension PracticeWord {
    /// In brackets, as in a dictionary.
    var shownPhonetic: String? {
        phonetic.map { "[" + $0.trimmingCharacters(in: CharacterSet(charactersIn: "[]/ ")) + "]" }
    }

    /// Letters stand in the direction of the word, whatever the language of the app.
    var direction: LayoutDirection {
        let language = wordLanguage.map(Locale.Language.init(identifier:))
        let isRightToLeft = language?.characterDirection == .rightToLeft
            || word.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) }
        return isRightToLeft ? .rightToLeft : .leftToRight
    }
}

/// A small line over a part of the question.
struct PracticeCaption: View {
    let title: String
    var value = ""

    var body: some View {
        HStack {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(12.5, .semibold))
            Spacer()
            Text(verbatim: value)
                .font(AppFont.font(11.5, .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(AppColor.textSecondary)
    }
}

extension EnvironmentValues {
    /// The exercise shares the screen with something else, as in the onboarding.
    @Entry var isPracticeCompact = false
    /// The question is higher than the screen.
    @Entry var practiceScrolls = false
}

/// The question as a card: its text, a label when it is not clear which side it is, the phonetic of the word.
struct PracticePrompt: View {
    let word: PracticeWord
    let side: PracticeSide
    /// Off where the question alone says what is shown.
    var showsLabel = true
    var isAnswered = false
    @Environment(\.isPracticeCompact) private var isCompact

    private var size: CGFloat { isCompact || showsLabel ? 28 : isAnswered ? 30 : 36 }

    var body: some View {
        VStack(spacing: isCompact ? 2 : 6) {
            if showsLabel {
                Text(LocalizedStringKey(side == .word ? "Word" : "Translation"))
                    .sectionLabelStyle()
            }
            Text(verbatim: word.text(side)).written(in: word.language(side))
                .font(AppFont.font(size, size > 30 ? .semibold : .bold, relativeTo: .title))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .keepingWhole(word.text(side))
                .fixedSize(horizontal: false, vertical: true)
            if side == .word, let phonetic = word.shownPhonetic {
                Text(verbatim: phonetic)
                    .font(AppFont.font(15, .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isCompact ? 8 : isAnswered ? 14 : showsLabel ? 18 : 22)
        .frame(maxWidth: .infinity)
        .raisedSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practice.prompt")
    }
}

/// Scrolls when there is no room, otherwise fills the height; the buttons stay at the bottom.
struct PracticeLayout<Content: View, Bottom: View>: View {
    /// With less height than this, as over the keyboard of a small iPhone, the question becomes compact.
    var compactBelow: CGFloat = 0
    @ViewBuilder var content: Content
    @ViewBuilder var bottom: Bottom
    @State private var height: CGFloat = 0
    @Environment(\.isPracticeCompact) private var isCompact

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .environment(\.isPracticeCompact, isCompact || proxy.size.height < compactBelow)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .frame(minHeight: proxy.size.height, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .environment(\.practiceScrolls, height > proxy.size.height + 1)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.never)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
    }
}

/// Over the field; it gives its place away when there is little.
struct PracticeAnswerCaption: View {
    @Environment(\.isPracticeCompact) private var isCompact

    var body: some View {
        if !isCompact { PracticeCaption(title: "Your answer").padding(.top, 8) }
    }
}

struct PracticeHelpButtons: View {
    let dontKnow: () -> Void
    let hint: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SecondaryActionButton(title: "Don't know", action: dontKnow)
                .accessibilityIdentifier("practice.dontKnow")
            Button(action: hint) {
                Text("Hint")
                    .font(AppFont.font(15, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(AppColor.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("practice.hint")
        }
    }
}

struct PracticeCheckButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        PrimaryActionButton(title: "Check", isEnabled: isEnabled, isQuietWhenDisabled: true, action: action)
            .accessibilityIdentifier("practice.check")
    }
}

/// Under an answer that is put together.
struct PracticeBoardButtons: View {
    let isFull: Bool
    let dontKnow: () -> Void
    let hint: () -> Void
    let check: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            PracticeHelpButtons(dontKnow: dontKnow, hint: hint)
            PracticeCheckButton(isEnabled: isFull, action: check)
        }
        .practiceBottomBar()
    }
}

extension View {
    /// The buttons under the question.
    func practiceBottomBar(vertical: CGFloat = 12) -> some View {
        padding(.horizontal, 20)
            .padding(.vertical, vertical)
            .background(AppColor.page)
    }

    /// An option to choose. With a colour it is judged, or chosen.
    func practiceOption(_ color: Color?, tint: Double = 0.14, fill: Color = AppColor.surface, isRaised: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return background {
            shape.fill(fill)
                .overlay { shape.fill((color ?? .clear).opacity(tint)) }
                .shadow(color: AppColor.shadow.opacity(isRaised ? 0.06 : 0), radius: 8, y: 4)
        }
        .overlay(shape.stroke(color ?? AppColor.divider, lineWidth: color == nil ? 1 : 1.5))
        .contentShape(shape)
    }
}
