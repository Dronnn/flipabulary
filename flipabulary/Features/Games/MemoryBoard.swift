import SwiftUI

struct MemoryBoard: View {
    let stage: GameStage
    @State var game: MemoryGame
    let onClose: () -> Void
    @State private var happy: [Int: Int] = [:]
    @State private var wave = 0
    @State private var inARow = 0

    private var palette: GamePalette { stage.palette }

    var body: some View {
        GameHead(stage: stage, progress: Double(game.found.count * 2) / Double(game.cards.count), onClose: onClose) {
            Text(verbatim: game.moves.formatted()).contentTransition(.numericText()).animation(.gameMove, value: game.moves)
        } caption: {
            Text(verbatim: L10n.format("moves (%lld)", game.moves))
        }
        .animation(.gameMove, value: game.found.count)
        GeometryReader { box in
            let room = GameRoom(width: min(560, box.size.width) - 40, height: box.size.height - 20)
            let table = room.cards(game.cards.count), rows = game.cards.count / table.columns
            VStack(spacing: 11) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 11) {
                        ForEach(0..<table.columns, id: \.self) { column in card(row * table.columns + column, table.size) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        GameHint(text: L10n.format("Pairs found: %lld of %lld", game.found.count, game.cards.count / 2), palette: palette)
            .padding(.bottom, 8)
    }

    private func card(_ index: Int, _ size: CGSize) -> some View {
        let card = game.cards[index], isFound = game.isFound(index), isOpen = isFound || game.open.contains(index)
        let isWrong = game.open.count == 2 && game.open.contains(index)
        return Button { tap(index) } label: {
            MemoryCard(card: card, palette: palette, size: size, isOpen: isOpen, isFound: isFound, isWrong: isWrong)
        }
        .buttonStyle(GamePressStyle())
        .hop(happy[index] ?? 0, to: 1.08)
        .hop(wave, delay: Double(index) * 0.025, to: 1.07)
        .dealt(index, of: game.cards.count)
        .zIndex(isOpen && !isFound ? 1 : 0)
        .accessibilityLabel(Text(verbatim: L10n.format("Card %lld", index + 1)))
        .accessibilityValue(isOpen ? Text(verbatim: card.text) : Text("Closed"))
        .accessibilityHint(isFound ? Text("Pair found") : Text(verbatim: ""))
        .accessibilityIdentifier("memory.card")
    }

    private func tap(_ index: Int) {
        guard stage.isRunning else { return }
        if game.isFound(index) {
            let id = game.cards[index].wordID
            for card in game.cards where card.wordID == id { happy[card.id, default: 0] += 1 }
            return stage.say(id)
        }
        let event = withAnimation(.easeInOut(duration: 0.32)) { game.tap(index) }
        guard event != .none else { return }
        stage.act()
        stage.announce(game.cards[index].text)
        switch event {
        case .none: break
        case .opened:
            stage.play(.flip)
            stage.touch()
        case .noPair:
            stage.play(.flip)
            stage.app.haptics.impact(.rigid, intensity: 0.45)
            inARow = 0
            let moves = game.moves
            stage.announce(L10n.text("Not a pair"))
            stage.after(1.4) {
                // The next tap has closed them already.
                guard game.moves == moves, game.open.count == 2 else { return }
                withAnimation(.easeInOut(duration: 0.32)) { game.close() }
            }
        case .pair, .finished:
            inARow += 1
            stage.play(.flip)
            stage.announce(L10n.text("A pair"))
            let id = game.cards[index].wordID, isLast = event == .finished
            stage.after(0.3) {
                stage.right(inARow)
                for card in game.cards where card.wordID == id { happy[card.id, default: 0] += 1 }
                guard isLast else { return }
                stage.after(0.35) { wave += 1 }
                stage.after(1.1, finish)
            }
        }
    }

    private func finish() {
        let answers = game.answers
        stage.finish(
            size: game.cards.count, value: Double(game.moves), stars: game.stars,
            detail: L10n.format("moves (%lld)", game.moves) + " · " + GameEnd.mistakes(game.mistakes), answers: answers, lines: answers.map { ($0.wordID, .right) }
        )
    }
}

private struct MemoryCard: View {
    let card: MemoryGame.Card
    let palette: GamePalette
    let size: CGSize
    let isOpen: Bool
    let isFound: Bool
    let isWrong: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if reduceMotion {
                face.opacity(isOpen ? 1 : 0)
                back.opacity(isOpen ? 0 : 1)
            } else {
                Color.clear.modifier(Turn(angle: isOpen ? 180 : 0, front: AnyView(face), back: AnyView(back)))
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topTrailing) {
            if isWrong { SignBadge.wrong(22).offset(x: 7, y: -7).transition(.scale(scale: 0.3).combined(with: .opacity).animation(.gameMove.delay(0.28))) }
            if isFound { SignBadge.right(22).offset(x: 5, y: -5).transition(.scale(scale: 0.3).combined(with: .opacity).animation(.gameMove.delay(0.3))) }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size.width * 0.17, style: .continuous) }

    private var back: some View {
        shape.fill(palette.ink)
            .overlay { shape.inset(by: 5).stroke(palette.tile.opacity(0.6), lineWidth: 1) }
            .overlay { CardsSign(color: palette.tile, size: size.width * 0.46) }
            .pieceShadow()
    }

    private var face: some View {
        shape.fill(isFound ? palette.tile.opacity(0.5) : GamePalette.piece)
            .overlay {
                Text(verbatim: card.text)
                    .font(AppFont.font(min(18, size.width * 0.185), .bold, upTo: min(18, size.width * 0.185) * 1.2))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 6)
            }
            .overlay(alignment: card.isWord ? .top : .bottom) {
                // It is seen which side is still missing.
                Capsule().fill(palette.tile).frame(width: size.width * 0.34, height: 4).padding(8)
            }
            .pieceShadow(!isFound, lifted: true)
    }
}

/// Turns in space. The picture is changed when the card stands on its edge.
private struct Turn: ViewModifier, Animatable {
    var angle: Double
    let front: AnyView
    let back: AnyView
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let lift = sin(angle * .pi / 180)
        ZStack {
            back.opacity(angle < 90 ? 1 : 0)
            front.scaleEffect(x: -1).opacity(angle < 90 ? 0 : 1)
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .scaleEffect(1 + lift * 0.07)
        .offset(y: -lift * 4)
    }
}
