import SwiftUI

/// Keeps a card swipe on the axis chosen when the gesture starts. Re-checking
/// the dominant axis on every update makes the card stall at the centre when
/// the swipe reverses direction.
struct SwipeAxisLock {
    /// The answer a finished swipe gives, or nil when the card should go back.
    static func grade(translation: CGSize, predictedWidth: CGFloat, threshold: CGFloat) -> ReviewGrade? {
        let actual = translation.width
        // Past the threshold the card already shows an answer. Pulling it back at the last moment must not
        // record the opposite one.
        if abs(actual) >= threshold, actual * predictedWidth < 0 { return nil }
        let width = abs(predictedWidth) > abs(actual) ? predictedWidth : actual
        guard abs(width) >= threshold, abs(width) > abs(translation.height) else { return nil }
        return width > 0 ? .good : .again
    }

    enum Axis {
        case horizontal, vertical
    }

    private(set) var axis: Axis?
    private let activationDistance: CGFloat = 8

    mutating func tracksHorizontal(_ translation: CGSize) -> Bool {
        if axis == nil {
            let horizontal = abs(translation.width)
            let vertical = abs(translation.height)
            guard horizontal >= activationDistance || vertical >= activationDistance else {
                return false
            }
            axis = horizontal > vertical ? .horizontal : .vertical
        }
        return axis == .horizontal
    }

    mutating func reset() {
        axis = nil
    }
}

/// The card of a review: a tap turns it, a swipe to the side answers it.
struct ReviewCardView: View {
    @Environment(AppEnvironment.self) private var app
    let card: VocabularyCard
    let ladder: RepeatLadder
    let isRetry: Bool
    let translationFirst: Bool
    let showsBack: Bool
    let isExpanded: Bool
    /// An answer is on its way: the card flies off. When the answer could not be saved, it comes back.
    let isThrown: Bool
    let flip: () -> Void
    let answer: (ReviewGrade) -> Void

    @State private var offset: CGSize = .zero
    @State private var axis = SwipeAxisLock()
    @State private var isPastThreshold = false

    private let threshold: CGFloat = 120
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    private struct Side {
        var text: String
        var example: String?
        var phonetic: String?

        var spoken: String { [text, phonetic, example].compactMap(\.nonBlank).joined(separator: ", ") }
    }

    private var wordSide: Side { Side(text: card.word, example: card.sourceExample, phonetic: card.phonetic) }
    private var translationSide: Side { Side(text: card.translation, example: card.translatedExample) }
    private var front: Side { translationFirst ? translationSide : wordSide }
    private var back: Side { translationFirst ? wordSide : translationSide }

    var body: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: isExpanded ? 34 : 24)
            ZStack {
                turned(frontContent, away: showsBack ? -180 : 0)
                turned(backContent, away: showsBack ? 0 : 180)
            }
            .frame(maxWidth: .infinity, minHeight: isExpanded ? 370 : 280)
            .animation(.easeInOut(duration: 0.46), value: showsBack)
            Spacer(minLength: isExpanded ? 34 : 24)
            HStack(spacing: 6) {
                Image(systemName: showsBack ? "arrow.triangle.2.circlepath" : "hand.tap")
                Text(LocalizedStringKey(showsBack ? "Tap to flip back · swipe left or right to rate" : "Tap the card or Show answer"))
            }
            .font(AppFont.font(11.5, .regular))
            .foregroundStyle(AppColor.textMuted)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, minHeight: isExpanded ? 560 : 420)
        .background(AppColor.surface, in: shape)
        .overlay(shape.stroke(AppColor.divider, lineWidth: 1))
        .shadow(color: AppColor.shadow.opacity(app.preferences.preferences.appearance == .dark ? 0.4 : 0.08), radius: 14, x: 0, y: 8)
        .clipShape(shape)
        .overlay(alignment: .topLeading) { stamp("AGAIN", color: AppColor.danger, progress: -offset.width, rotation: -11) }
        .overlay(alignment: .topTrailing) { stamp("GOOD", color: AppColor.success, progress: offset.width, rotation: 11) }
        .offset(offset)
        .rotationEffect(.degrees(max(-12, min(12, Double(offset.width / 22)))))
        .scaleEffect(1 - min(abs(offset.width) / 4_000, 0.04))
        .contentShape(shape)
        .onTapGesture(perform: flip)
        .simultaneousGesture(drag)
        .onChange(of: isThrown) { _, isThrown in
            if !isThrown { offset = .zero }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: showsBack
            ? "\(Side(text: back.text, example: back.example).spoken), \(Side(text: front.text, example: front.example).spoken)"
            : front.spoken))
        .accessibilityHint(showsBack ? "Double tap to flip back. Use Again or Good to rate." : "Double tap to flip the card and show the answer.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, flip)
        .accessibilityActions {
            if let recording = card.recording, !translationFirst || showsBack {
                Button("Play recording") { app.toggleSound(recording, owner: card.id) }
            }
        }
        .accessibilityIdentifier("review.card")
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            Text(LocalizedStringKey(stateTitle))
                .font(AppFont.font(9.5, .semibold))
                .tracking(1.1)
                .foregroundStyle(AppColor.accentInk)
            Spacer()
            Text("\(ladder.reached) / \(ladder.count) repeats")
                .font(AppFont.font(10.5, .medium))
                .foregroundStyle(AppColor.textPrimary)
                .monospacedDigit()
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(AppColor.accentSoft)
    }

    private var stateTitle: String {
        switch card.snapshot.lifecycle {
        case .new: isRetry ? "REPEAT · NEW" : "NEW CARD"
        case .learning: isRetry ? "REPEAT · LEARNING" : "LEARNING"
        case .learned: isRetry ? "REPEAT · LEARNED" : "LEARNED"
        }
    }

    private func turned(_ content: some View, away degrees: Double) -> some View {
        content
            .opacity(degrees == 0 ? 1 : 0)
            .rotation3DEffect(.degrees(degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
    }

    private var frontContent: some View {
        VStack(spacing: 8) {
            phonetic(front, size: 13)
            Text(verbatim: front.text)
                .font(AppFont.frontWord())
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.55)
                .lineLimit(4)
                .padding(.horizontal, 20)
            if !translationFirst { partOfSpeech }
            example(front, size: 15)
                .padding(.top, 4)
            // Asked from the translation, the sound would give the answer away.
            if !translationFirst { sound }
        }
    }

    private var backContent: some View {
        VStack(spacing: 10) {
            Text(verbatim: back.text)
                .font(AppFont.backTranslation())
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.55)
                .lineLimit(4)
                .padding(.horizontal, 20)
            example(back, size: 15)
            if translationFirst { sound }
            Rectangle()
                .fill(AppColor.divider)
                .frame(height: 1)
                .padding(.horizontal, 36)
                .padding(.vertical, 4)
            Text(verbatim: front.text)
                .font(AppFont.font(17, .semibold))
                .foregroundStyle(AppColor.textPrimary)
            phonetic(front, size: 12)
            example(front, size: 12.5)
            if !translationFirst { sound }
            partOfSpeech
        }
    }

    @ViewBuilder
    private func phonetic(_ side: Side, size: CGFloat) -> some View {
        if let phonetic = side.phonetic.nonBlank {
            Text(verbatim: phonetic)
                .font(AppFont.font(size, .regular))
                .foregroundStyle(AppColor.textSecondary)
        }
    }

    @ViewBuilder
    private func example(_ side: Side, size: CGFloat) -> some View {
        if let example = side.example.nonBlank {
            Text(verbatim: example)
                .font(AppFont.font(size, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 26)
        }
    }

    /// Under the example of the word being learned, on both sides of the card.
    @ViewBuilder
    private var sound: some View {
        if let recording = card.recording {
            CardSoundButton(recording: recording, owner: card.id)
                .padding(.top, 6)
        }
    }

    @ViewBuilder
    private var partOfSpeech: some View {
        if isExpanded, let value = card.partOfSpeech {
            HStack(spacing: 6) {
                ForEach(value.split { " ,".contains($0) }.map(String.init), id: \.self) { chip in
                    Text(verbatim: chip)
                        .font(AppFont.font(10, .semibold))
                        .foregroundStyle(AppColor.accentInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AppColor.accentSoft, in: Capsule())
                }
            }
        }
    }

    private func stamp(_ text: String, color: Color, progress: CGFloat, rotation: Double) -> some View {
        Text(LocalizedStringKey(text))
            .font(AppFont.font(19, .bold))
            .tracking(1.4)
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(color, lineWidth: 3))
            .rotationEffect(.degrees(rotation))
            .opacity(min(1, max(0, progress / threshold)))
            .padding(22)
            .allowsHitTesting(false)
    }

    // MARK: Swipe

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !isThrown, axis.tracksHorizontal(value.translation) else { return }
                offset = CGSize(width: value.translation.width, height: value.translation.height * 0.25)
                let isPast = abs(value.translation.width) >= threshold
                if isPast, !isPastThreshold { app.haptics.impact(value.translation.width > 0 ? .medium : .rigid) }
                isPastThreshold = isPast
            }
            .onEnded { value in
                let wasSideways = axis.axis == .horizontal
                axis.reset()
                isPastThreshold = false
                guard !isThrown else { return }
                guard wasSideways, let grade = SwipeAxisLock.grade(
                    translation: value.translation,
                    predictedWidth: value.predictedEndTranslation.width,
                    threshold: threshold
                ) else {
                    return withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { offset = .zero }
                }
                withAnimation(.easeOut(duration: 0.28)) { offset.width = grade == .good ? 900 : -900 }
                answer(grade)
            }
    }
}
