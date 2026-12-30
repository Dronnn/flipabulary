import SwiftUI

/// The word card as it is seen in a review and in the onboarding: two sides, the state and the place on the ladder.
struct CardFace<Sound: View>: View {
    struct Side {
        var text: String
        var example: String?
        var phonetic: String?
        var language: String?

        /// For VoiceOver.
        func spoken(phonetic: Bool = false) -> String {
            [text, phonetic ? self.phonetic : nil, example].compactMap(\.nonBlank).joined(separator: ", ")
        }
    }

    enum Size {
        case compact, regular, wide

        var height: CGFloat { self == .compact ? 288 : self == .regular ? 420 : 560 }
        var sideHeight: CGFloat { self == .compact ? 150 : self == .regular ? 280 : 370 }
        var gap: CGFloat { self == .compact ? 7 : self == .regular ? 24 : 34 }
    }

    let front: Side
    let back: Side
    /// Shown on the front only when it does not give the answer away.
    let translationFirst: Bool
    let stateTitle: String
    let ladder: RepeatLadder
    let showsBack: Bool
    var partOfSpeech: String?
    let size: Size
    /// Under the example of the word being learned, on both sides of the card.
    @ViewBuilder let sound: Sound
    /// On the side with the answer.
    var lookUp: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            Spacer(minLength: size.gap)
            ZStack {
                turned(frontContent, away: showsBack ? -180 : 0)
                turned(backContent, away: showsBack ? 0 : 180)
            }
            .frame(maxWidth: .infinity, minHeight: size.sideHeight)
            .animation(.easeInOut(duration: 0.46), value: showsBack)
            Spacer(minLength: size.gap)
            HStack(spacing: 6) {
                Image(systemName: showsBack ? "arrow.triangle.2.circlepath" : "hand.tap")
                Text(LocalizedStringKey(showsBack ? "Tap to flip back · swipe left or right to rate" : "Tap the card or Show answer"))
            }
            .font(AppFont.font(size == .compact && showsBack ? 10.5 : 11.5, .regular))
            .foregroundStyle(AppColor.textMuted)
            .padding(.horizontal, 12)
            .padding(.bottom, size == .compact ? 12 : 18)
        }
        .frame(maxWidth: .infinity, minHeight: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .raisedSurface(radius: 24)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var header: some View {
        AdaptiveRow {
            Text(LocalizedStringKey(stateTitle))
                .font(AppFont.font(9.5, .semibold))
                .tracking(1.1)
                .foregroundStyle(AppColor.accentInk)
            Spacer(minLength: 0)
            Text("\(ladder.reached) / \(ladder.count) repeats")
                .font(AppFont.font(10.5, .medium))
                .foregroundStyle(AppColor.textPrimary)
                .monospacedDigit()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .background(AppColor.accentSoft)
    }

    /// With Reduce Motion the sides fade into each other.
    private func turned(_ content: some View, away degrees: Double) -> some View {
        content
            .opacity(degrees == 0 ? 1 : 0)
            .rotation3DEffect(.degrees(reduceMotion ? 0 : degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
    }

    private var frontContent: some View {
        VStack(spacing: 8) {
            phonetic(front, size: 13)
            title(front, font: AppFont.frontWord())
            if !translationFirst { partOfSpeechChips }
            example(front, size: 15)
                .padding(.top, 4)
            // Asked from the translation, the sound would give the answer away.
            if !translationFirst { soundRow }
        }
    }

    private var backContent: some View {
        VStack(spacing: size == .compact ? 5 : 10) {
            title(back, font: size == .compact ? AppFont.font(32, .semibold, relativeTo: .title) : AppFont.backTranslation())
            example(back, size: 15)
            if translationFirst { answerRow }
            Rectangle()
                .fill(AppColor.divider)
                .frame(height: 1)
                .padding(.horizontal, 36)
                .padding(.vertical, 4)
            Text(verbatim: front.text).written(in: front.language)
                .font(AppFont.font(17, .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 20)
            phonetic(front, size: 12)
            example(front, size: 12.5)
            if !translationFirst { answerRow }
            partOfSpeechChips
        }
    }

    private var answerRow: some View {
        HStack(spacing: 14) {
            sound
            if let lookUp {
                Button(action: lookUp) { RoundSoundIcon(systemImage: "book") }.buttonStyle(.plain)
            }
        }
        .padding(.top, size == .compact ? 2 : 6)
    }

    private var soundRow: some View {
        sound.padding(.top, size == .compact ? 2 : 6)
    }

    /// All of it is shown: a long phrase, or one with a long word in it, in smaller letters.
    private func title(_ side: Side, font: Font) -> some View {
        let words = side.text.split(whereSeparator: \.isWhitespace)
        let isLong = side.text.count > 50 || words.count > 1 && words.contains { $0.count > 12 }
        return Text(verbatim: side.text).written(in: side.language)
            .font(isLong ? AppFont.font(26, .semibold, relativeTo: .title) : font)
            .foregroundStyle(AppColor.textPrimary)
            .multilineTextAlignment(.center)
            .keepingWhole(side.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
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
            Text(verbatim: example).written(in: side.language)
                .font(AppFont.font(size, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 26)
        }
    }

    @ViewBuilder
    private var partOfSpeechChips: some View {
        if size == .wide, let partOfSpeech {
            HStack(spacing: 6) {
                ForEach(partOfSpeech.split { " ,".contains($0) }.map(String.init), id: \.self) { chip in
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
}

extension View {
    /// A card that follows the finger, with the answer it is about to give.
    func swiped(by offset: CGSize, threshold: CGFloat) -> some View {
        overlay(alignment: .topLeading) {
            SwipeStamp(text: "AGAIN", color: AppColor.danger, rotation: -11, progress: -offset.width / threshold)
        }
        .overlay(alignment: .topTrailing) {
            SwipeStamp(text: "GOOD", color: AppColor.success, rotation: 11, progress: offset.width / threshold)
        }
        .offset(offset)
        .rotationEffect(.degrees(max(-12, min(12, Double(offset.width / 22)))))
        .scaleEffect(1 - min(abs(offset.width) / 4_000, 0.04))
    }
}

private struct SwipeStamp: View {
    let text: LocalizedStringKey
    let color: Color
    let rotation: Double
    let progress: Double

    var body: some View {
        Text(text)
            .font(AppFont.font(19, .bold))
            .tracking(1.4)
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(color, lineWidth: 3))
            .rotationEffect(.degrees(rotation))
            .opacity(min(1, max(0, progress)))
            .padding(22)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct GradeButton: View {
    let grade: ReviewGrade
    let action: () -> Void

    var body: some View {
        let isGood = grade == .good
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: action) {
            VStack(spacing: 2) {
                Text(LocalizedStringKey(isGood ? "Good" : "Again"))
                    .font(AppFont.primaryAction())
                Text(LocalizedStringKey(isGood ? "remembered" : "reset"))
                    .font(AppFont.font(10, .regular))
                    .opacity(isGood ? 1 : 0.8)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 8)
            .foregroundStyle(isGood ? AppColor.onAccent : AppColor.danger)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isGood ? AppColor.accentStrong : AppColor.surface, in: shape)
            .overlay(shape.stroke(isGood ? .clear : AppColor.divider, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
