import SwiftUI

struct PairsBoard: View {
    let stage: GameStage
    @State var game: PairsGame
    let onClose: () -> Void
    @State private var lines: [UUID] = []
    @State private var wrong: [PairsGame.Tile: Int] = [:]
    @State private var red: Set<PairsGame.Tile> = []
    @State private var happy: [UUID: Int] = [:]
    @State private var inARow = 0
    @State private var penalties = 0
    /// Time between the boards does not count.
    @State private var stood: TimeInterval = 0
    @State private var stopped: TimeInterval?

    private var palette: GamePalette { stage.palette }
    private var board: PairsGame.Board { game.boards[game.board] }

    private func seconds(at date: Date = .now) -> TimeInterval {
        (stopped ?? stage.elapsed(at: date)) - stood + Double(penalties) * PairsGame.penalty
    }

    var body: some View {
        let record = stage.app.services.games.record(of: .pairs, size: game.pairs)
        GameHead(stage: stage, progress: Double(game.found.count) / Double(game.pairs), onClose: onClose) {
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                Text(verbatim: stage.isCalm ? "\(game.found.count)" : GameKind.tenths(seconds(at: context.date)))
            }
            .overlay(alignment: .trailing) { PenaltyFlight(count: penalties, text: L10n.format("+%lld sec", Int(PairsGame.penalty))).offset(x: 62) }
        } caption: {
            Text(verbatim: record.map { L10n.format("record %@", GameKind.tenths($0.value)) } ?? L10n.text("time"))
        }
        .animation(.gameMove, value: game.found.count)
        GeometryReader { box in
            let width = min(560, box.size.width) - 40, rows = board.words.count
            let gap: CGFloat = 12, middle = max(30, width * 0.12), tile = (width - middle) / 2
            let height = min(84, (box.size.height - 24 - gap * CGFloat(rows - 1)) / CGFloat(rows))
            let place = { (row: Int) in height / 2 + CGFloat(row) * (height + gap) }
            ZStack {
                ForEach(Array(board.words.enumerated()), id: \.element) { row, id in
                    if let other = board.translations.firstIndex(of: id) {
                        PairLine(from: CGPoint(x: tile, y: place(row)), to: CGPoint(x: tile + middle, y: place(other)))
                            .trim(from: 0, to: lines.contains(id) ? 1 : 0)
                            .stroke(palette.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .opacity(lines.contains(id) && !isFlat(id) ? 1 : 0)
                        button(.init(side: .word, id: id), row, CGSize(width: tile, height: height)).position(x: tile / 2, y: place(row))
                        button(.init(side: .translation, id: id), other, CGSize(width: tile, height: height))
                            .position(x: tile * 1.5 + middle, y: place(other))
                    }
                }
            }
            .frame(width: width, height: place(rows - 1) + height / 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(game.board)
            .transition(.opacity)
        }
        .padding(.top, 14)
        GameHint(text: hint, palette: palette).padding(.bottom, 8)
    }

    @State private var flat: Set<UUID> = []
    private func isFlat(_ id: UUID) -> Bool { flat.contains(id) }

    private var hint: String {
        if let betweenText { return betweenText }
        if inARow > 1 { return L10n.format("%lld in a row", inARow) }
        return L10n.text("Tap a word, then its translation")
    }

    @State private var betweenText: String?

    private func button(_ tile: PairsGame.Tile, _ row: Int, _ size: CGSize) -> some View {
        let word = stage.words?.word(tile.id)
        let text = tile.side == .word ? word?.word : word?.translation
        let isChosen = game.chosen == tile, isFound = game.found.contains(tile.id), isFlat = isFlat(tile.id), isRed = red.contains(tile)
        let isDark = isChosen || isFound && !isFlat
        return Button { tap(tile) } label: {
            Text(verbatim: text ?? "")
                .font(AppFont.font(16, .bold, upTo: 21))
                .foregroundStyle(isDark ? GamePalette.onInk : AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .frame(width: size.width, height: size.height)
                .background(isDark ? palette.ink : isFlat ? palette.tile.opacity(0.45) : GamePalette.piece, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(AppColor.danger, lineWidth: 3).opacity(isRed ? 1 : 0) }
                .overlay(alignment: tile.side == .word ? .topTrailing : .topLeading) {
                    let edge: CGFloat = tile.side == .word ? 6 : -6
                    if isRed { SignBadge.wrong().offset(x: edge, y: -6).transition(.pop(0.3)) }
                    if isFound { SignBadge.right(isFlat ? 20 : 24).offset(x: edge, y: -6).transition(.pop(0.3)) }
                }
                .scaleEffect(isChosen ? 1.04 : 1)
                .pieceShadow(!isFlat, lifted: isChosen)
        }
        .buttonStyle(GamePressStyle())
        .shake(wrong[tile] ?? 0)
        .hop(happy[tile.id] ?? 0, to: 1.05)
        .dealt(row, of: board.words.count)
        .accessibilityLabel(Text(verbatim: text ?? ""))
        .accessibilityValue(isFound ? Text("Pair found") : Text(verbatim: L10n.format("Row %lld, column %lld", row + 1, tile.side == .word ? 1 : 2)))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(tile.side == .word ? "pairs.word" : "pairs.translation")
    }

    private func tap(_ tile: PairsGame.Tile) {
        guard stage.isRunning, betweenText == nil else { return }
        let event = withAnimation(.gameMove) { game.tap(tile) }
        guard event != .none else { return }
        stage.act()
        switch event {
        case .none: break
        case .chosen, .put: stage.touch()
        case .noPair(let first, let second):
            inARow = 0
            stage.wrong()
            stage.announce(L10n.text("Not a pair"))
            if !stage.isCalm { penalties += 1 }
            for tile in [first, second] { wrong[tile, default: 0] += 1 }
            withAnimation(.gameFade) { red = [first, second] }
            let now = game.mistakes
            stage.after(0.55) { if game.mistakes == now { withAnimation(.gameFade) { red = [] } } }
        case .pair, .boardDone, .finished:
            inARow += 1
            stage.right(inARow)
            stage.announce(L10n.text("A pair"))
            withAnimation(.easeOut(duration: 0.2)) { lines.append(tile.id) }
            happy[tile.id, default: 0] += 1
            stage.after(0.55) { withAnimation(.easeOut(duration: 0.25)) { _ = flat.insert(tile.id) } }
            if event == .finished {
                stopped = stage.elapsed
                stage.after(0.9, finish)
            } else if event == .boardDone { changeBoard() }
        }
    }

    private func changeBoard() {
        let began = stage.elapsed
        stopped = began
        betweenText = L10n.text("The clock stands. The second board is coming.")
        stage.after(1.5) {
            withAnimation(.easeInOut(duration: 0.25)) { game.nextBoard() }
            stage.play(.go)
            stood += stage.elapsed - began
            stopped = nil
            betweenText = nil
        }
    }

    private func finish() {
        let time = seconds(), answers = game.answers
        let detail = GameEnd.mistakes(game.mistakes) + (game.mistakes == 0 || stage.isCalm ? "" : ", " + L10n.format("+%lld sec", penalties * Int(PairsGame.penalty)))
        stage.finish(
            size: game.pairs, value: time, stars: stage.isCalm ? game.mistakes <= 1 ? 3 : game.mistakes <= 3 ? 2 : 1 : game.stars(seconds: time),
            detail: detail, answers: answers, lines: answers.map { ($0.wordID, $0.outcome == .known ? .right : .wrong) }
        )
    }
}

/// Flies up beside the clock with every mistake.
struct PenaltyFlight: View {
    let count: Int
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(verbatim: text)
            .font(AppFont.font(12, .bold, upTo: 14))
            .foregroundStyle(GamePalette.onInk)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(AppColor.danger, in: Capsule())
            .fixedSize()
            .keyframeAnimator(initialValue: Flight(), trigger: count) { [reduceMotion] view, flight in
                view.opacity(flight.opacity).offset(y: reduceMotion ? 0 : flight.y)
            } keyframes: { _ in
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(1, duration: 0.08)
                    LinearKeyframe(1, duration: 0.6)
                    LinearKeyframe(0, duration: 0.25)
                }
                KeyframeTrack(\.y) {
                    LinearKeyframe(16, duration: 0.01)
                    SpringKeyframe(0, duration: 0.65)
                    CubicKeyframe(-10, duration: 0.25)
                }
            }
            .accessibilityHidden(true)
    }

    private struct Flight {
        var opacity = 0.0
        var y = 0.0
    }
}
