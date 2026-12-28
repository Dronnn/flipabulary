import SwiftUI

/// One word at a time. A tap turns the card, a swipe goes on or back.
struct CardsView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed
    let choose: () -> Void

    @State private var isMoving = false

    var body: some View {
        VStack(spacing: 8) {
            cards
            chip
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 14)
        .ignoresSafeArea(edges: .bottom)
        .background { fingerTap }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Word list", systemImage: "list.bullet") { model.showsList = true }
                    .opacity(isDimmed ? 0 : 1)
                    .accessibilityIdentifier("cards.list")
            }
        }
        // Whoever looks at the watch next sees the question again, not the answer.
        .onChange(of: isDimmed) { if isDimmed { model.cover() } }
    }

    private var cards: some View {
        WatchCardPager(
            cards: model.neighbours, step: model.step, turns: model.turns, examples: model.words?.examples ?? [:],
            translationFirst: model.choice.translationFirst, isDimmed: isDimmed, isMoving: $isMoving,
            turn: model.turn, goOn: model.goOn, goBack: model.goBack
        )
        .accessibilityIdentifier("cards.card")
    }

    private var chip: some View {
        Button(action: choose) {
            HStack(spacing: 6) {
                name.lineLimit(1)
                Text(verbatim: "\(model.position)/\(model.count)").monospacedDigit().fixedSize()
            }
            .font(WatchFont.font(13, .semibold))
            .foregroundStyle(WatchColor.text)
            .padding(.horizontal, 11)
            .frame(minWidth: 100, minHeight: 28)
            .background(.white.opacity(0.13), in: .capsule)
            .padding(.horizontal, 8)
        }
        .buttonStyle(.plain)
        .opacity(isDimmed ? 0 : 1)
        .accessibilityHint("Choose words")
        .accessibilityIdentifier("cards.choice")
    }

    private var name: Text {
        if let name = model.words?.snapshot.name(of: model.choice.source) { return Text(verbatim: name) }
        return Text(LocalizedStringKey(model.choice.words.title))
    }

    /// Two fingers tapped together: turn the card, then go on. Behind the cards, only the gesture reaches it.
    private var fingerTap: some View {
        Button { if !isMoving { model.doNext() } } label: { Color.clear }
            .buttonStyle(.plain)
            .handGestureShortcut(.primaryAction)
            .accessibilityHidden(true)
    }
}
