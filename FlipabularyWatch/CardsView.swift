import SwiftUI

/// One word at a time. A tap turns the card, a swipe goes on or back.
struct CardsView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let choose: () -> Void

    /// How far the cards are pulled aside.
    @State private var pull: CGFloat = 0
    @State private var isMoving = false

    private static let gap: CGFloat = 10

    var body: some View {
        GeometryReader { room in
            VStack(spacing: 8) {
                cards(width: room.size.width)
                chip
            }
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

    private func cards(width: CGFloat) -> some View {
        ZStack {
            ForEach(model.neighbours, id: \.step) { step, card in
                let isCurrent = step == model.step
                CardView(
                    card: card, example: model.words?.examples[card.id], translationFirst: model.choice.translationFirst,
                    turns: isCurrent ? model.turns : 0, isDimmed: isDimmed
                )
                // Another word in the same place does not turn, it is simply there.
                .id(card.id)
                .offset(x: CGFloat(step - model.step) * (width + Self.gap) + pull)
                .accessibilityHidden(!isCurrent)
            }
        }
        .frame(width: width)
        .contentShape(.rect)
        .onTapGesture { if !isMoving { model.turn() } }
        .simultaneousGesture(swipe(width: width))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.turn() }
        .accessibilityAction(named: "Next") { model.goOn() }
        .accessibilityAction(named: "Previous") { model.goBack() }
        .accessibilityIdentifier("cards.card")
    }

    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { drag in
                guard !isMoving, abs(drag.translation.width) > abs(drag.translation.height) else { return }
                let distance = drag.translation.width
                // Before the first card there is nothing: it gives way only a little.
                pull = distance > 0 && !model.canGoBack ? distance / 4 : distance
            }
            .onEnded { drag in
                guard !isMoving, pull != 0 else { return }
                let goal = abs(drag.predictedEndTranslation.width) > width * 0.4 ? drag.predictedEndTranslation.width : drag.translation.width
                if goal < -width * 0.25 { move(by: 1, width: width) } else if goal > width * 0.25, model.canGoBack { move(by: -1, width: width) } else {
                    withAnimation(.snappy(duration: 0.2)) { pull = 0 }
                }
            }
    }

    private func move(by step: Int, width: CGFloat) {
        isMoving = true
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            pull = -CGFloat(step) * (width + Self.gap)
        } completion: {
            if step > 0 { model.goOn() } else { model.goBack() }
            pull = 0
            isMoving = false
        }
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

/// Both sides of a card. It turns like the card in the widget of the phone.
struct CardView: View {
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
