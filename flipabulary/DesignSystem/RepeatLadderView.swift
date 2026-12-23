import SwiftUI

/// Steps that grow from left to right: the learning steps, a gap, the long-term reviews.
/// More steps make thinner bars; when they would get too thin, the ladder scrolls.
struct RepeatLadderView: View {
    let title: String
    let ladder: RepeatLadder
    /// Shows the whole way instead of a place on it: the learning steps are coloured.
    var isOverview = false
    /// Makes the bars buttons: called with the number of intervals that are done now.
    var onMove: ((Int) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let height: CGFloat = 62
    private let gap: CGFloat = 18
    private var thinnest: CGFloat { onMove == nil ? 8 : 22 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title)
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
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: ladder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: spokenPosition))
        .accessibilityAdjustableAction { direction in
            guard let onMove else { return }
            let done = ladder.done + (direction == .increment ? 1 : -1)
            if (0...ladder.count).contains(done) { onMove(done) }
        }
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
        if index == ladder.current { return AppColor.accentStrong }
        return index < ladder.done ? AppColor.accent : AppColor.accent.opacity(0.2)
    }

    private var spokenPosition: String {
        guard !isOverview, let current = ladder.current else { return "" }
        return L10n.format("%lld of %lld", current + 1, ladder.count)
    }
}
