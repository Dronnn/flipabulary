import SwiftUI
#if !os(watchOS)
import UIKit
#endif

/// The cards of the watch app one beside the other. A tap turns the card, a swipe goes on or back.
struct WatchCardPager: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The card before, this one and the next.
    let cards: [(step: Int, card: WidgetCardSnapshot)]
    let step: Int
    let turns: Int
    let examples: [UUID: String]
    var translationFirst = false
    var isDimmed = false
    @Binding var isMoving: Bool
    let turn: () -> Void
    let goOn: () -> Void
    let goBack: () -> Void

    /// How far the cards are pulled aside.
    @State private var pull: CGFloat = 0
    /// The step from which `pull` counts, while a card leaves. When the next word becomes the current one,
    /// no card changes its place: there is nothing that could be seen moving once more.
    @State private var origin: Int?

    private static let gap: CGFloat = 10

    private struct Place: Hashable {
        let cardID: UUID
        let isCurrent: Bool
    }

    private var canGoBack: Bool { step > 0 }

    var body: some View {
        GeometryReader { room in pager(width: room.size.width) }
    }

    private func pager(width: CGFloat) -> some View {
        ZStack {
            ForEach(cards, id: \.step) { step, card in
                let isCurrent = step == self.step
                WatchCardView(
                    card: card, example: examples[card.id], translationFirst: translationFirst, turns: isCurrent ? turns : 0, isDimmed: isDimmed
                )
                // Another word in the same place does not turn, it is simply there.
                // A turned card that was swiped away does not turn back in sight either: beside the current one it is a new card.
                .id(Place(cardID: card.id, isCurrent: isCurrent))
                .geometryGroup()
                .offset(x: CGFloat(step - (origin ?? self.step)) * (width + Self.gap) + pull)
                .accessibilityHidden(!isCurrent)
            }
        }
        .frame(width: width)
        // The same places, counted from the new word.
        .onChange(of: step) { (origin, pull) = (nil, 0) }
        .contentShape(.rect)
        .onTapGesture { if !isMoving { turn() } }
        .sidewaysSwipe { pulled(by: $0) } ended: { released(by: $0, goal: $1, width: width) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { turn() }
        .accessibilityAction(named: "Next") { goOn() }
        .accessibilityAction(named: "Previous") { if canGoBack { goBack() } }
    }

    private func pulled(by way: CGFloat) {
        // Before the first card there is nothing: it gives way only a little.
        if !isMoving { pull = way > 0 && !canGoBack ? way / 4 : way }
    }

    private func released(by way: CGFloat, goal predicted: CGFloat, width: CGFloat) {
        guard !isMoving, pull != 0 else { return }
        let goal = abs(predicted) > width * 0.4 ? predicted : way
        if goal < -width * 0.25 { move(by: 1, width: width) } else if goal > width * 0.25, canGoBack { move(by: -1, width: width) } else { letGo() }
    }

    private func letGo() {
        if pull != 0 { withAnimation(.snappy(duration: 0.2)) { pull = 0 } }
    }

    private func move(by step: Int, width: CGFloat) {
        isMoving = true
        origin = self.step
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            pull = -CGFloat(step) * (width + Self.gap)
        } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                if step > 0 { goOn() } else { goBack() }
                isMoving = false
            }
        }
    }
}

private extension View {
    /// Tells how far a finger went to the side, and at the end where it was heading.
    func sidewaysSwipe(changed: @escaping (CGFloat) -> Void, ended: @escaping (_ way: CGFloat, _ goal: CGFloat) -> Void) -> some View {
        #if os(watchOS)
        simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { if abs($0.translation.width) > abs($0.translation.height) { changed($0.translation.width) } }
                .onEnded { ended($0.translation.width, $0.predictedEndTranslation.width) }
        )
        #else
        gesture(SidewaysSwipe(changed: changed, ended: ended))
        #endif
    }
}

#if !os(watchOS)
/// On the phone the card lies in pages that scroll in both directions: only a swipe to the side is for the card, and then it is for nothing else.
private struct SidewaysSwipe: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let speed = (gesture as? UIPanGestureRecognizer)?.velocity(in: gesture.view) else { return false }
            return abs(speed.x) > abs(speed.y)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let way = pan.translation(in: pan.view).x
        switch pan.state {
        case .changed: changed(way)
        case .ended: ended(way, way + pan.velocity(in: pan.view).x * 0.2)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }
}
#endif

/// Both sides of a card. It turns like the card in the widget of the phone.
struct WatchCardView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let card: WidgetCardSnapshot
    let example: String?
    let translationFirst: Bool
    let turns: Int
    let isDimmed: Bool

    private var showsBack: Bool { turns % 2 == 1 }

    var body: some View {
        GeometryReader { room in
            ZStack {
                front(room.size).opacity(showsBack ? 0 : 1)
                    .animation(reduceMotion ? .easeInOut(duration: 0.3) : .linear(duration: 0.01).delay(0.3), value: turns)
                back(room.size)
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (0, 1, 0))
                    .opacity(showsBack ? 1 : 0)
                    .animation(reduceMotion ? .easeInOut(duration: 0.3) : .linear(duration: 0.01).delay(0.3), value: turns)
                    .allowsHitTesting(showsBack)
            }
            .frame(width: room.size.width, height: room.size.height)
            .background(isDimmed ? WatchColor.ink : WatchColor.tile(card.id), in: .rect(cornerRadius: 26, style: .continuous))
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
        }
        .foregroundStyle(isDimmed ? WatchColor.secondary : WatchColor.ink)
        .rotation3DEffect(.degrees(reduceMotion ? 0 : Double(turns) * 180), axis: (0, 1, 0), perspective: 0.4)
        .animation(.easeInOut(duration: 0.6), value: turns)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    private var question: String { translationFirst ? card.translation : card.word }
    private var answer: String { translationFirst ? card.word : card.translation }

    private var spoken: String {
        showsBack ? [question, answer, card.phonetic.flatMap { $0.isEmpty ? nil : $0 }, example].compactMap(\.self).joined(separator: ", ") : question
    }

    private func front(_ room: CGSize) -> some View {
        fitting(room) { title(question, 27, .bold, room) }
    }

    private func back(_ room: CGSize) -> some View {
        fitting(room) {
            VStack(spacing: 3) {
                title(question, 17, .semibold, room).opacity(0.8)
                title(answer, 27, .bold, room)
                if let phonetic = card.phonetic, !phonetic.isEmpty {
                    Text(verbatim: phonetic).font(scaled(13, .medium)).opacity(0.8)
                }
                if let example {
                    Text(verbatim: example).font(scaled(14, .medium)).opacity(0.92)
                }
            }
        }
    }

    private func title(_ text: String, _ size: CGFloat, _ weight: Font.Weight, _ room: CGSize) -> some View {
        let hyphenated = text.hyphenated(context: example)
        // Without a place for a hyphen a word had better become smaller than lose its last letter.
        let smallest = size * (hyphenated == text ? 0.6 : 0.8)
        let fitting = WatchFont.size(for: text, largest: size * textScale, smallest: smallest, width: room.width - 24)
        return Text(verbatim: hyphenated).font(WatchFont.font(fitting, weight))
    }

    /// Stands in the middle, or scrolls with the crown when it is too long.
    private func fitting(_ room: CGSize, @ViewBuilder content: () -> some View) -> some View {
        let text = content().multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 10).frame(width: room.width)
        return ViewThatFits(in: .vertical) {
            text.fixedSize(horizontal: false, vertical: true)
            ScrollView { text }
        }
        .frame(width: room.width, height: room.height)
    }

    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    private func scaled(_ size: CGFloat, _ weight: Font.Weight) -> Font { WatchFont.font(size * textScale, weight) }
}

/// A word in the list. The translation is covered until it is asked for.
struct WatchWordRow: View {
    let card: WidgetCardSnapshot
    let translationFirst: Bool
    let isOpen: Bool

    private var question: String { translationFirst ? card.translation : card.word }
    private var answer: String { translationFirst ? card.word : card.translation }

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(WatchColor.tile(card.id)).frame(width: 4, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: question.hyphenated(from: 9)).font(.system(.body, design: .rounded, weight: .bold)).foregroundStyle(WatchColor.text)
                Text(verbatim: answer).font(.system(.footnote, design: .rounded, weight: .medium)).foregroundStyle(WatchColor.secondary)
                    .opacity(isOpen ? 1 : 0)
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18)).frame(width: 84, height: 9).opacity(isOpen ? 0 : 1)
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(WatchColor.row, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: isOpen ? "\(question), \(answer)" : question))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("list.row")
    }
}

/// The round button that uncovers all translations.
struct WatchEye: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: isOpen ? "eye.slash.fill" : "eye.fill")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(WatchColor.ink)
            .frame(width: 42, height: 42)
            .background(WatchColor.accent, in: .circle)
    }
}

/// One line of the choice of words.
struct WatchChoiceRow: View {
    let title: Text
    let count: Int?
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                title.font(.system(.callout, design: .rounded, weight: .semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isChosen {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                } else if let count {
                    Text(verbatim: "\(count)").font(.system(.footnote, design: .rounded)).foregroundStyle(WatchColor.secondary)
                }
            }
            .foregroundStyle(isChosen ? WatchColor.ink : WatchColor.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(isChosen ? WatchColor.accent : WatchColor.row, in: .rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
