import SwiftUI

struct BingoBoard: View {
    let stage: GameStage
    @State var game: BingoGame
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When the word was called, in the time of the round.
    @State private var calledAt: TimeInterval = 0
    /// The ring stands while a line is celebrated or the next word is on its way.
    @State private var stoodAt: TimeInterval?
    @State private var shakes: [Int: Int] = [:]
    @State private var stamps: [Int: Int] = [:]
    @State private var glowing: [Int: Double] = [:]
    @State private var shown: Int?
    @State private var showsBingo = false
    @State private var hint = ""
    @State private var inARow = 0
    @State private var played: TimeInterval = 0

    private var palette: GamePalette { stage.palette }

    var body: some View {
        GameHead(stage: stage, progress: Double(game.number) / 16, onClose: onClose) {
            Text(verbatim: L10n.format("%lld of %lld", min(game.number + 1, 16), 16))
        } caption: { Text("words called") }
        call.padding(.top, 16)
        GeometryReader { box in
            let side = min(min(560, box.size.width) - 40, box.size.height - 24), gap: CGFloat = 9, tile = (side - gap * 3) / 4
            ZStack {
                ForEach(0..<16, id: \.self) { index in
                    self.tile(index, tile).position(x: tile / 2 + CGFloat(index % 4) * (tile + gap), y: tile / 2 + CGFloat(index / 4) * (tile + gap))
                }
                ForEach(game.nearLines, id: \.self) { NearLine(index: $0, side: side, tile: tile, color: palette.ink).transition(.opacity) }
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.gameFade, value: game.nearLines)
        }
        GameHint(text: hint.isEmpty ? L10n.text(stage.isCalm ? "Find the translation" : "Find the translation before the ring is empty") : hint, palette: palette)
            .padding(.bottom, 8)
            .task { await watch() }
            .onAppear { calledAt = stage.elapsed; sayCall() }
    }

    private func left(at date: Date = .now) -> TimeInterval { game.seconds - ((stoodAt ?? stage.elapsed(at: date)) - calledAt) }

    private var call: some View {
        let word = game.called.flatMap { stage.hall.words?.word($0) }
        return ZStack {
            HStack(spacing: 14) {
                if !stage.isCalm {
                    TimelineView(.animation(paused: stage.isPaused || stoodAt != nil)) { context in
                        let left = max(0, left(at: context.date))
                        ZStack {
                            Circle().stroke(palette.tile, lineWidth: 6)
                            Circle().trim(from: 0, to: left / game.seconds).stroke(left < 3 ? AppColor.danger : palette.ink, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text(verbatim: String(Int(left.rounded(.up)))).font(AppFont.font(20, .bold, upTo: 22)).foregroundStyle(palette.ink).monospacedDigit()
                        }
                        .padding(3)
                    }
                    .frame(width: 60, height: 60)
                    .accessibilityHidden(true)
                }
                Text(verbatim: word?.word ?? "")
                    .font(AppFont.font(27, .bold, upTo: 36))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .id(game.number)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                    .accessibilityIdentifier("bingo.call")
                if let id = word?.id, stage.hasRecording(id) {
                    Button { stage.say(id) } label: { Image(systemName: "speaker.wave.2").font(.system(size: 18, weight: .semibold)).foregroundStyle(palette.ink).frame(width: 44, height: 44) }
                        .accessibilityLabel("Listen")
                } else if !stage.isCalm { Color.clear.frame(width: 30, height: 1) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 96)
            .clipped()
            .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .pieceShadow(lifted: true)
            if showsBingo {
                Text("BINGO!")
                    .font(AppFont.font(40, .bold, upTo: 40))
                    .kerning(3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 12)
                    .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(palette.ink, lineWidth: 4) }
                    .pieceShadow(lifted: true)
                    .rotationEffect(.degrees(-7))
                    .transition(reduceMotion ? .opacity : .scale(scale: 1.9).combined(with: .opacity))
                    .accessibilityIdentifier("bingo.stamp")
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: 520)
    }

    private func tile(_ index: Int, _ side: CGFloat) -> some View {
        let id = game.board[index], text = stage.hall.words?.word(id)?.translation ?? ""
        let isStamped = game.stamped.contains(index), isClosed = game.closed.contains(index), isShown = shown == index, isInLine = glowing[index] != nil
        return Button { tap(index) } label: {
            VStack(spacing: 4) {
                if isStamped {
                    Image(systemName: "star.fill").font(.system(size: side * 0.27, weight: .bold)).foregroundStyle(isInLine ? GamePalette.onInk : palette.ink)
                        .rotationEffect(.degrees(Double(index * 37 % 20) - 10))
                        .transition(reduceMotion ? .opacity : .scale(scale: 2.4).combined(with: .opacity))
                }
                Text(verbatim: text)
                    .font(AppFont.font(13.5, .bold, upTo: 17))
                    .foregroundStyle(isInLine ? GamePalette.onInk : isStamped ? palette.text : AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .padding(5)
            .frame(width: side, height: side)
            .background(
                isInLine ? palette.ink : isStamped ? palette.tile : isClosed ? palette.tile.opacity(0.35) : GamePalette.piece,
                in: RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
            )
            .overlay { RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).stroke(isShown ? AppColor.success : AppColor.danger, lineWidth: 3).opacity(isShown || isClosed ? 1 : 0) }
            .overlay(alignment: .topTrailing) {
                if isClosed { SignBadge.wrong(22).offset(x: 6, y: -6).transition(.scale(scale: 0.3).combined(with: .opacity)) }
                if isShown { SignBadge.right(22).offset(x: 6, y: -6).transition(.scale(scale: 0.3).combined(with: .opacity)) }
            }
            .pieceShadow(!isStamped || isInLine, lifted: isInLine)
        }
        .buttonStyle(GamePressStyle())
        .animation(.gameMove.delay(glowing[index] ?? 0), value: isInLine)
        .shake(shakes[index] ?? 0)
        .hop(stamps[index] ?? 0, delay: glowing[index] ?? 0, to: 1.09)
        .dealt(index, of: 16)
        .accessibilityLabel(Text(verbatim: text))
        .accessibilityValue(isStamped ? Text("Found") : Text(verbatim: L10n.format("Row %lld, column %lld", index / 4 + 1, index % 4 + 1)))
        .accessibilityIdentifier("bingo.tile")
    }

    private func sayCall() {
        guard let id = game.called, let word = stage.hall.words?.word(id) else { return }
        stage.say(id)
        stage.announce(word.word)
    }

    private func tap(_ index: Int) {
        guard stage.isRunning, stoodAt == nil else { return }
        let called = game.called
        let event = withAnimation(.spring(response: 0.22, dampingFraction: 0.65)) { game.tap(index) }
        switch event {
        case .none: return
        case .wrong, .callLost:
            stage.act()
            inARow = 0
            stage.wrong()
            shakes[index, default: 0] += 1
            if let word = stage.hall.words?.word(game.board[index]) { hint = L10n.format("This is “%@”", word.word) }
            stage.announce(hint)
            if event == .callLost { lose() }
        case .stamped(let lines):
            stage.act()
            inARow += 1
            stoodAt = stage.elapsed
            played += stage.elapsed - calledAt
            stage.right(inARow)
            stage.after(0.06) { stage.app.haptics.impact(.medium) }
            stamps[index, default: 0] += 1
            hint = ""
            if let called, let word = stage.hall.words?.word(called) { stage.announce(L10n.format("Right, it is “%@”", word.translation)) }
            guard !lines.isEmpty else { return stage.after(0.5, nextCall) }
            stage.after(0.3) { celebrate(lines) }
        }
    }

    /// The tiles of the line light up one after the other, then the stamp comes down.
    private func celebrate(_ lines: [Int]) {
        for line in lines {
            for (index, tile) in BingoGame.lines[line].enumerated() {
                glowing[tile] = Double(index) * 0.06
                stamps[tile, default: 0] += 1
            }
        }
        let count = game.doneLines.count
        hint = count == lines.count ? L10n.text("The first line! The game goes on") : L10n.format("Lines: %lld", count)
        stage.after(0.35) {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.25, dampingFraction: 0.62)) { showsBingo = true }
            stage.stamp()
            stage.announce(L10n.text("BINGO!"))
        }
        stage.after(1.7) {
            withAnimation(.gameFade) { showsBingo = false }
            hint = ""
            nextCall()
        }
    }

    private func lose() {
        guard stoodAt == nil else { return }
        stoodAt = stage.elapsed
        played += stage.elapsed - calledAt
        inARow = 0
        withAnimation(.gameMove) { shown = game.place }
        if let called = game.called, let word = stage.hall.words?.word(called) { hint = "\(word.word) - \(word.translation)" }
        stage.announce(hint)
        stage.after(1.4) {
            withAnimation(.gameFade) { shown = nil }
            hint = ""
            nextCall()
        }
    }

    private func nextCall() {
        withAnimation(.easeInOut(duration: 0.22)) { game.nextCall() }
        guard !game.isOver else { return finish() }
        calledAt = stage.elapsed
        stoodAt = nil
        sayCall()
    }

    private func watch() async {
        guard !stage.isCalm else { return }
        while !Task.isCancelled, !game.isOver {
            // A tap just after the end still counts.
            if stoodAt == nil, !stage.isPaused, left() < -BingoGame.grace {
                stage.act()
                stage.wrong()
                lose()
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    private func finish() {
        let answers = game.answers
        stage.finish(
            size: 16, value: Double(game.atFirst), extra: Double(game.doneLines.count) * 10_000 - played, stars: game.stars,
            detail: L10n.format("of %lld at the first try", 16) + " · " + L10n.format("Lines: %lld", game.doneLines.count),
            answers: answers, lines: answers.map { ($0.wordID, $0.outcome == .known ? .right : .wrong) }
        )
    }
}

/// Three of the four are there: a dotted frame around the line.
private struct NearLine: View {
    let index: Int
    let side: CGFloat
    let tile: CGFloat
    let color: Color

    var body: some View {
        let step = (side + 9) / 4, isDiagonal = index > 7
        let length = isDiagonal ? side * 1.33 : side + 6
        RoundedRectangle(cornerRadius: isDiagonal ? tile * 0.3 : tile * 0.28, style: .continuous)
            .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 7]))
            .frame(width: length, height: isDiagonal ? tile * 0.62 : tile + 6)
            .rotationEffect(.degrees(index < 4 ? 0 : index < 8 ? 90 : index == 8 ? 45 : -45))
            .position(
                x: index < 4 || isDiagonal ? side / 2 : tile / 2 + CGFloat(index - 4) * step,
                y: index < 4 ? tile / 2 + CGFloat(index) * step : side / 2
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
