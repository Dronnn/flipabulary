import SwiftUI

struct FallBoard: View {
    let stage: GameStage
    @State var game: FallGame
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var generator = SystemRandomNumberGenerator()
    /// The way that is behind the word, and when it was measured.
    @State private var way = (share: 0.0, at: TimeInterval(0))
    @State private var width: CGFloat = 170
    @State private var flight: Flight?
    @State private var showsFaster = false
    @State private var answerAt: [UUID: CGPoint] = [:]
    @State private var sky = CGSize.zero
    @State private var lost: PracticeWord?
    @State private var shakes: [UUID: Int] = [:]
    @State private var happy: UUID?
    @State private var heartBeat = 0

    private struct Flight: Identifiable {
        let id = UUID()
        let word: PracticeWord
        let from: CGPoint
        let to: CGPoint
        let turn: Double
    }

    private var palette: GamePalette { stage.palette }
    /// The word stands and a bar gets shorter.
    private var isStill: Bool { reduceMotion || stage.isCalm }

    var body: some View {
        GameHead(stage: stage, onClose: onClose) {
            Text(verbatim: game.caught.formatted()).contentTransition(.numericText()).animation(.gameMove, value: game.caught)
        } caption: {
            HStack(spacing: 6) {
                ForEach(0..<FallGame.hearts, id: \.self) { index in
                    Image(systemName: index < game.hearts ? "heart.fill" : "heart")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(index < game.hearts ? AppColor.danger : palette.ink.opacity(0.5))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .hop(heartBeat, to: 1.25)
            .padding(.top, 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: L10n.format("%lld hearts", game.hearts)))
        }
        VStack(spacing: 0) {
            GeometryReader { box in
                ZStack {
                    if !isStill { Clouds(color: GamePalette.piece.opacity(0.55)) }
                    if showsFaster {
                        Text("Faster!").font(AppFont.font(16, .bold, upTo: 20)).foregroundStyle(GamePalette.onInk)
                            .padding(.horizontal, 28).padding(.vertical, 9)
                            .background(palette.ink, in: Capsule())
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 10)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if flight == nil { falling }
                    if let flight {
                        FlyingWord(from: flight.from, to: flight.to, turn: flight.turn, isQuiet: isStill) { slip(flight.word, .success) }.id(flight.id)
                    }
                }
                .onAppear { sky = box.size }
                .onChange(of: box.size) { _, size in sky = size }
            }
            .clipped()
            .zIndex(1)
            answers
        }
        .coordinateSpace(.named("fall"))
        .padding(.top, 8)
        .task { await watch() }
        .onAppear { way = (0, stage.elapsed) }
    }

    // MARK: The word

    private func share(at date: Date = .now) -> Double {
        if game.isLanded { return lost == nil ? way.share : 1 }
        return min(1, way.share + (stage.elapsed(at: date) - way.at) / game.drop.seconds)
    }

    private func place(_ share: Double) -> CGPoint {
        // Every word comes at another place, never over the edge.
        let free = max(0, sky.width - width - 40), column = Double((game.drop.id * 5 + 2) % 7) / 6
        return CGPoint(x: 20 + width / 2 + free * column, y: isStill ? sky.height / 2 : -30 + (sky.height - 14) * share)
    }

    private var falling: some View {
        TimelineView(.animation(paused: stage.isPaused || stage.isCalm || game.isLanded)) { context in
            let share = share(at: context.date), point = place(share)
            VStack(spacing: 12) {
                if let lost {
                    Text(verbatim: lost.translation).font(AppFont.font(16, .bold, upTo: 22)).foregroundStyle(GamePalette.onInk)
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                        .padding(.horizontal, 24).padding(.vertical, 9)
                        .background(AppColor.success, in: Capsule())
                        .transition(.pop(0.6))
                } else if !isStill {
                    HStack(alignment: .bottom, spacing: 12) {
                        ForEach([44, 60, 40], id: \.self) { Capsule().fill(palette.ink.opacity(0.22)).frame(width: 4, height: $0) }
                    }
                }
                slip(game.drop.word, lost == nil ? nil : .danger)
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
                if isStill, !stage.isCalm {
                    Capsule().fill(GamePalette.piece).overlay(alignment: .leading) { Capsule().fill(palette.ink).scaleEffect(x: 1 - share, anchor: .leading) }
                        .frame(width: 180, height: 8)
                }
            }
            .rotationEffect(.degrees(isStill || lost != nil ? 0 : sin(share * 9) * 3), anchor: .bottom)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: sky.width - 40)
            .alignmentGuide(VerticalAlignment.center) { $0[.bottom] - 34 }
            .position(x: point.x, y: point.y - 36)
            .opacity(sky == .zero ? 0 : 1)
        }
        .id(game.drop.id)
    }

    private enum Edge { case success, danger }

    private func slip(_ word: PracticeWord, _ edge: Edge?) -> some View {
        Text(verbatim: word.word).written(in: word.wordLanguage)
            .font(AppFont.font(25, .bold, upTo: 33))
            .foregroundStyle(AppColor.textPrimary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 28)
            .frame(minWidth: 120, minHeight: 72)
            .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                if let edge { RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(edge == .success ? AppColor.success : AppColor.danger, lineWidth: 3) }
            }
            .pieceShadow(lifted: true)
            .accessibilityIdentifier("fall.word")
    }

    // MARK: Answers

    private var answers: some View {
        VStack(spacing: 12) {
            ForEach([0, 2], id: \.self) { first in
                HStack(spacing: 12) {
                    ForEach(first..<(first + 2), id: \.self) { index in
                        if game.drop.options.indices.contains(index) { answer(game.drop.options[index]) }
                    }
                }
            }
        }
        .id(game.drop.id)
        .transition(.opacity)
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 20)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background { Rectangle().fill(palette.tile).overlay(alignment: .top) { palette.ink.opacity(0.4).frame(height: 3) }.ignoresSafeArea(edges: [.horizontal, .bottom]) }
    }

    private func answer(_ option: PracticeWord) -> some View {
        let isClosed = game.closed.contains(option.id), isRight = option.id == game.drop.word.id, isCaught = happy == option.id
        return Button { tap(option) } label: {
            Text(verbatim: option.translation).written(in: option.translationLanguage)
                .font(AppFont.font(16, .bold, upTo: 23))
                .foregroundStyle(isCaught ? GamePalette.onInk : AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 78)
                .background(isCaught ? palette.ink : isClosed ? palette.ground : GamePalette.piece, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(isClosed ? AppColor.danger : AppColor.success, lineWidth: 3)
                        .opacity(isClosed || lost != nil && isRight ? 1 : 0)
                }
                .overlay(alignment: .topTrailing) {
                    if isClosed { SignBadge.wrong().offset(x: 4, y: -6).transition(.pop(0.3)) }
                    if lost != nil, isRight { SignBadge.right().offset(x: 4, y: -6).transition(.pop(0.3)) }
                }
                .pieceShadow(!isClosed)
        }
        .buttonStyle(GamePressStyle())
        .shake(shakes[option.id] ?? 0)
        .hop(isCaught, delay: 0.16, to: 1.07)
        .onGeometryChange(for: CGPoint.self, of: { box in
            let frame = box.frame(in: .named("fall"))
            return CGPoint(x: frame.midX, y: frame.midY)
        }) { answerAt[option.id] = $0 }
        .accessibilityIdentifier("fall.answer")
        .accessibilityValue(isClosed ? Text("Wrong") : Text(verbatim: ""))
    }

    @State private var cameAt: TimeInterval = -1

    private func tap(_ option: PracticeWord) {
        // The answers have just been changed: this tap was meant for the ones before.
        guard stage.isRunning, stage.elapsed - cameAt > 0.15 else { return }
        let now = share(), before = game.level
        guard stage.isCalm || now < 1 else { return land() }
        let event = withAnimation(.gameMove) { game.tap(option.id) }
        guard event != .none else { return }
        stage.act()
        switch event {
        case .none: break
        case .wrong:
            stage.wrong()
            shakes[option.id, default: 0] += 1
            stage.announce(L10n.text("Wrong"))
            // A third of the way that is left is gone.
            way = (now + (1 - now) / 3, stage.elapsed)
        case .lost:
            shakes[option.id, default: 0] += 1
            miss()
        case .caught(let mends):
            stage.right(game.inARow)
            let from = place(now)
            flight = Flight(word: game.drop.word, from: CGPoint(x: from.x, y: from.y - 36), to: answerAt[option.id] ?? from, turn: sin(now * 9) * 3)
            withAnimation(.gameFade) { happy = option.id }
            if mends {
                heartBeat += 1
                stage.announce(L10n.text("A heart is back"))
            }
            if game.level > before, !stage.isCalm {
                withAnimation(.gameMove) { showsFaster = true }
                stage.after(1.3) { withAnimation(.gameFade) { showsFaster = false } }
            }
            stage.after(0.5, advance)
        }
    }

    /// The word is on the ground.
    private func land() {
        guard !game.isLanded else { return }
        stage.act()
        withAnimation(.gameMove) { game.land() }
        miss()
    }

    private func miss() {
        stage.wrong()
        heartBeat += 1
        withAnimation(.gameMove) { lost = game.drop.word }
        stage.announce(L10n.format("Missed. %@", game.drop.word.translation))
        stage.after(1.4, advance)
    }

    private func advance() {
        guard !game.isOver, !(stage.isCalm && game.caught >= FallGame.calmCatches) else { return finish() }
        withAnimation(.easeOut(duration: 0.16)) {
            flight = nil
            happy = nil
            lost = nil
            shakes = [:]
            way = (0, stage.elapsed)
            cameAt = stage.elapsed
            if !game.next(using: &generator) { finish() }
        }
        stage.announce(game.drop.word.word)
    }

    private func watch() async {
        guard !stage.isCalm else { return }
        while !Task.isCancelled {
            if !stage.isPaused, share() >= 1 { land() }
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    private func finish() {
        let marks = game.answers.map { ($0.wordID, $0.outcome == .known ? GameEnd.Mark.right : .wrong) }.sorted { $0.1 == .wrong && $1.1 != .wrong }
        stage.finish(
            size: 0, value: Double(game.caught), stars: stage.isCalm ? game.calmStars : game.stars,
            detail: L10n.text("words caught") + " · " + L10n.format("%lld missed", game.missed.count) + " · " + L10n.format("longest row %lld", game.longestRow),
            answers: game.answers, lines: marks, onlyMistakes: true
        )
    }
}

/// From where it was caught into its answer.
private struct FlyingWord<Slip: View>: View {
    let from: CGPoint
    let to: CGPoint
    let turn: Double
    let isQuiet: Bool
    @ViewBuilder let slip: Slip
    @State private var isThere = false

    var body: some View {
        slip
            .fixedSize()
            .scaleEffect(isThere && !isQuiet ? 0.45 : 1)
            .rotationEffect(.degrees(isThere || isQuiet ? 0 : turn))
            .opacity(isThere ? 0 : 1)
            .position(isThere && !isQuiet ? to : from)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { withAnimation(.easeIn(duration: 0.26)) { isThere = true } }
    }
}

private struct Clouds: View {
    let color: Color

    var body: some View {
        GeometryReader { box in
            ForEach(Array([(0.78, 0.1, 1.0), (0.17, 0.27, 0.85), (0.74, 0.68, 1.1), (0.12, 0.83, 0.75)].enumerated()), id: \.offset) { _, cloud in
                ZStack {
                    Capsule().frame(width: 104, height: 26)
                    Capsule().frame(width: 52, height: 28).offset(x: -8, y: -13)
                }
                .foregroundStyle(color)
                .compositingGroup()
                .scaleEffect(cloud.2)
                .position(x: box.size.width * cloud.0, y: box.size.height * cloud.1)
            }
        }
        .accessibilityHidden(true)
    }
}
