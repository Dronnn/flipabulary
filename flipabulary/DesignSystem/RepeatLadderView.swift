import SwiftUI

/// Steps that grow from left to right: the learning steps, a gap, the long-term reviews.
/// More steps make thinner bars; when they would get too thin, the ladder scrolls.
struct RepeatLadderView: View {
    let title: (RepeatLadder) -> String
    let ladder: RepeatLadder
    /// Shows the whole way instead of a place on it: the learning steps are coloured.
    var isOverview = false
    /// Makes the bars buttons that a finger can also slide along: called with the number of intervals that are done now.
    var onMove: ((Int) -> Void)?
    /// Under the finger while it slides.
    @State private var slidTo: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let height: CGFloat = 62
    private let gap: CGFloat = 18
    private var thinnest: CGFloat { onMove == nil ? 8 : 22 }
    private var shown: RepeatLadder { slidTo.map(ladder.moved) ?? ladder }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title(shown))
                .font(AppFont.font(14, .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            GeometryReader { proxy in
                // A place for a bar with the space after it.
                let slot = max(thinnest, (proxy.size.width - gap) / CGFloat(ladder.count))
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .bottom, spacing: gap) {
                            part(0..<ladder.steps.count, slot: slot, label: "Learn it")
                            part(ladder.steps.count..<ladder.count, slot: slot, label: "Keep it")
                        }
                        .contentShape(Rectangle())
                        // A ladder that scrolls keeps the slide for scrolling.
                        .gesture(HorizontalPan(
                            isEnabled: onMove != nil && slot > thinnest,
                            onMove: { slide(to: done(at: $0, slot: slot)) },
                            onEnd: endSlide
                        ))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDisabled(slot > thinnest)
                    .onChange(of: ladder, initial: true) { _, ladder in
                        reader.scrollTo(ladder.current ?? (ladder.position == .finished ? ladder.count - 1 : 0), anchor: .center)
                    }
                }
            }
            .frame(height: height + 28)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: shown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title(shown)))
        .accessibilityValue(Text(verbatim: spokenPosition))
        .accessibilityAdjustableAction { direction in
            guard let onMove else { return }
            let done = ladder.done + (direction == .increment ? 1 : -1)
            if (0...ladder.count).contains(done) { onMove(done) }
        }
    }

    /// The bar under the finger is the last done one; left of the first bar nothing is done.
    private func done(at x: CGFloat, slot: CGFloat) -> Int {
        let short = CGFloat(ladder.steps.count) * slot
        if x < 0 { return 0 }
        if x < short { return Int(x / slot) + 1 }
        return min(ladder.count, ladder.steps.count + max(0, Int(((x - short - gap) / slot).rounded(.down)) + 1))
    }

    private func slide(to done: Int) {
        guard done != shown.done else { return }
        slidTo = done
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Saved once, when the finger is lifted. Nil when the slide was interrupted.
    private func endSlide(_ isDone: Bool) {
        if isDone, let slidTo, slidTo != ladder.done { onMove?(slidTo) }
        slidTo = nil
    }

    private func part(_ range: Range<Int>, slot: CGFloat, label: String) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(range, id: \.self) { index in
                    let width = slot * 0.76
                    RoundedRectangle(cornerRadius: min(5, width / 2), style: .continuous)
                        .fill(color(index))
                        .frame(width: width, height: 12 + (height - 12) * CGFloat(index) / CGFloat(max(1, ladder.count - 1)))
                        .frame(width: slot, height: height, alignment: .bottom)
                        .contentShape(Rectangle())
                        // The last done bar goes back, any other one becomes the last done.
                        .onTapGesture { onMove?(index + 1 == ladder.done ? index : index + 1) }
                        .allowsHitTesting(onMove != nil)
                        .id(index)
                }
            }
            Text(LocalizedStringKey(label))
                .font(AppFont.font(11, .regular, upTo: 16))
                .foregroundStyle(AppColor.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: slot * CGFloat(range.count), height: 20)
        }
    }

    private func color(_ index: Int) -> Color {
        if isOverview { return index < ladder.steps.count ? AppColor.accent : AppColor.accent.opacity(0.2) }
        if index == shown.current { return AppColor.accentStrong }
        return index < shown.done ? AppColor.accent : AppColor.accent.opacity(0.2)
    }

    private var spokenPosition: String {
        guard !isOverview, let current = shown.current else { return "" }
        return L10n.format("%lld of %lld", current + 1, ladder.count)
    }
}

/// A finger that moves sideways. One that moves up or down scrolls the screen.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onMove: (CGFloat) -> Void
    /// False when something interrupted it.
    let onEnd: (Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onMove(context.converter.localLocation.x)
        case .ended: onEnd(true)
        case .cancelled, .failed: onEnd(false)
        default: break
        }
    }
}
