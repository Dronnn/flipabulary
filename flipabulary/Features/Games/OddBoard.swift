import SwiftUI

struct OddBoard: View {
    let stage: GameStage
    @State var game: OddGame
    let onClose: () -> Void
    @State private var shakes: [UUID: Int] = [:]
    @State private var happy = 0
    @State private var inARow = 0

    private var palette: GamePalette { stage.palette }
    private var question: OddGame.Question { game.question }
    private var isAnswered: Bool { game.isAnswered }

    var body: some View {
        GameHead(stage: stage, onClose: onClose) {
            Text(verbatim: L10n.format("%lld of %lld", game.number + 1, game.questions.count))
        } caption: { Text("question") }
        row.padding(.top, 14)
        Text(verbatim: title)
            .font(AppFont.font(19, .bold, upTo: 28))
            .foregroundStyle(AppColor.textPrimary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .contentTransition(.opacity)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .accessibilityIdentifier("odd.title")
        // Whose translation the wrong one is.
        Text(verbatim: "\(question.owner.word) - \(question.owner.translation)")
            .font(AppFont.font(14, .medium, upTo: 20))
            .foregroundStyle(palette.text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 20)
            .opacity(isAnswered ? 1 : 0)
            .accessibilityHidden(!isAnswered)
        GeometryReader { box in
            let width = (min(560, box.size.width) - 52) / 2, height = min(210, (box.size.height - 40) / 2)
            VStack(spacing: 14) {
                ForEach([0, 2], id: \.self) { first in
                    HStack(spacing: 12) {
                        ForEach(first..<(first + 2), id: \.self) { index in tile(question.tiles[index], index, CGSize(width: width, height: height)) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(game.number)
            .transition(.asymmetric(insertion: .opacity, removal: .pop(0.96)))
        }
        ZStack {
            GameHint(text: hint, palette: palette).opacity(isAnswered ? 0 : 1)
            GameButton(title: game.isOver ? "Result" : "Next", palette: palette, action: goOn)
                .padding(.horizontal, 20)
                .frame(maxWidth: 600)
                .opacity(isAnswered ? 1 : 0)
                .disabled(!isAnswered)
                .accessibilityIdentifier("odd.next")
        }
        .padding(.bottom, 12)
    }

    /// Found at once, at the second try, shown.
    private var row: some View {
        HStack(spacing: 5) {
            ForEach(game.questions.indices, id: \.self) { index in
                let attempt = game.log.indices.contains(index) ? game.log[index] : nil
                Circle()
                    .fill(attempt == .first ? AppColor.success : attempt == .shown ? AppColor.danger : attempt == .second ? palette.tile : GamePalette.piece)
                    .overlay {
                        switch attempt {
                        case .first: Image(systemName: "checkmark").foregroundStyle(GamePalette.onInk)
                        case .second: Image(systemName: "checkmark").foregroundStyle(palette.text)
                        case .shown: Image(systemName: "xmark").foregroundStyle(GamePalette.onInk)
                        case nil: EmptyView()
                        }
                    }
                    .overlay { if attempt == nil, index == game.number { Circle().stroke(palette.ink, lineWidth: 2) } }
                    .font(.system(size: 9, weight: .heavy))
                    .frame(width: 20, height: 20)
            }
        }
        .animation(.gameMove, value: game.log.count)
        .accessibilityHidden(true)
    }

    private var title: String {
        guard isAnswered else { return L10n.text("Which translation is wrong?") }
        return L10n.format(game.log.last == .shown ? "Here it is: %@" : "Right, it is “%@”", question.right)
    }

    private var hint: String {
        if let missed = game.missedTiles.last, let tile = question.tiles.first(where: { $0.id == missed }) {
            return L10n.format("%@ - %@ is right. One more try", tile.word, tile.translation)
        }
        return L10n.text("Tap the card with the mistake")
    }

    private func tile(_ tile: OddGame.Tile, _ index: Int, _ size: CGSize) -> some View {
        let isOdd = isAnswered && tile.id == question.oddID, isMissed = game.missedTiles.contains(tile.id)
        let isPale = isAnswered && !isOdd || isMissed
        return Button { tap(tile) } label: {
            VStack(spacing: 10) {
                Text(verbatim: tile.word).font(AppFont.font(19, .bold, upTo: 27)).foregroundStyle(isOdd ? GamePalette.onInk : AppColor.textPrimary).lineLimit(2)
                Capsule().fill(palette.tile).frame(width: 34, height: 4)
                if isOdd {
                    Text(verbatim: question.right).font(AppFont.font(16, .bold, upTo: 23)).foregroundStyle(GamePalette.onInk).lineLimit(2)
                    Text(verbatim: tile.translation).font(AppFont.font(13, .medium, upTo: 18)).strikethrough().foregroundStyle(GamePalette.onInk.opacity(0.85)).lineLimit(1)
                } else {
                    Text(verbatim: tile.translation).font(AppFont.font(16, .medium, upTo: 23)).foregroundStyle(AppColor.textSecondary).lineLimit(3)
                }
            }
            .minimumScaleFactor(0.65)
            .multilineTextAlignment(.center)
            .padding(12)
            .frame(width: size.width, height: size.height)
            .background(isOdd ? palette.ink : isPale ? palette.tile.opacity(0.4) : GamePalette.piece, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isOdd || isMissed { SignBadge.right(isOdd ? 34 : 24).offset(x: 4, y: -6).transition(.pop(0.3)) }
            }
            .pieceShadow(!isPale, lifted: isOdd)
            .scaleEffect(isOdd && !UIAccessibility.isReduceMotionEnabled ? 1.03 : 1)
        }
        .buttonStyle(GamePressStyle())
        .disabled(isAnswered)
        .shake(shakes[tile.id] ?? 0)
        .hop(isOdd ? happy : 0, to: 1.06)
        .dealt(index, of: 4)
        .accessibilityLabel(Text(verbatim: tile.word + " - " + (isOdd ? question.right : tile.translation)))
        .accessibilityIdentifier("odd.tile")
        .accessibilityValue(DebugLaunch.has("-UITestInMemory") && tile.id == question.oddID ? Text(verbatim: "odd") : isMissed ? Text("Right") : Text(verbatim: ""))
    }

    private func tap(_ tile: OddGame.Tile) {
        guard stage.isRunning else { return }
        guard let isFound = withAnimation(.gameMove, { game.tap(tile.id) }) else { return }
        stage.act()
        if isFound {
            inARow = game.log.last == .first ? inARow + 1 : 0
            stage.right(max(1, inARow))
            happy += 1
        } else {
            inARow = 0
            stage.wrong()
            shakes[tile.id, default: 0] += 1
            if game.isAnswered { happy += 1 }
        }
        stage.announce(game.isAnswered ? title + ". " + L10n.format("%@ - %@", question.owner.word, question.owner.translation) : hint)
    }

    private func goOn() {
        guard stage.isRunning, isAnswered else { return }
        guard game.isOver else {
            stage.touch()
            return withAnimation(.easeInOut(duration: 0.22)) { game.next() }
        }
        let answers = game.answers
        stage.finish(
            size: game.questions.count, value: Double(game.atFirst), stars: game.stars,
            detail: L10n.format("of %lld at the first try", game.questions.count), answers: answers,
            lines: zip(game.questions, game.log).map { ($0.oddID, $1 == .first ? .right : .wrong) }
        )
    }
}
