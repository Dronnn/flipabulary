import SwiftUI

struct SprintBoard: View {
    let stage: GameStage
    @State var game: SprintGame
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var generator = SystemRandomNumberGenerator()
    @State private var drag = CGSize.zero
    @State private var isDragging = false
    @State private var leaving: [Leaving] = []
    /// The wrong answer whose right translation is shown.
    @State private var corrects = false
    @State private var isOver = false
    @State private var beats = 0
    @FocusState private var hasKeys: Bool

    private struct Leaving: Identifiable {
        let id: Int
        let question: SprintGame.Question
        let from: CGSize
        let isRight: Bool
        let isWell: Bool
    }

    private var palette: GamePalette { stage.palette }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let left = max(0, SprintGame.seconds - stage.elapsed(at: context.date))
            GameHead(
                stage: stage, progress: stage.isCalm ? Double(game.answered) / Double(SprintGame.calmQuestions) : left / SprintGame.seconds,
                isUrgent: !stage.isCalm && left <= 10, onClose: onClose
            ) {
                Text(verbatim: stage.isCalm ? L10n.format("%lld of %lld", min(game.answered + 1, SprintGame.calmQuestions), SprintGame.calmQuestions) : String(Int(left.rounded(.up))))
                    .foregroundStyle(!stage.isCalm && left <= 10 ? AppColor.danger : AppColor.textPrimary)
                    .hop(beats, to: 1.14)
            } caption: { Text(stage.isCalm ? "question" : "seconds") }
        }
        score.padding(.top, 10)
        GeometryReader { box in
            let size = CGSize(width: min(560, box.size.width) - 60, height: min(320, box.size.height - 40))
            ZStack {
                ForEach([2, 1], id: \.self) { index in
                    RoundedRectangle(cornerRadius: 34, style: .continuous).fill(GamePalette.piece.opacity(index == 1 ? 0.7 : 0.4))
                        .frame(width: size.width - CGFloat(index) * 30, height: size.height)
                        .offset(y: CGFloat(index) * 13)
                }
                card(game.question, size: size, corrects: corrects)
                    // Only here: the card that leaves is not read any more.
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sprint.card")
                    .accessibilityValue(DebugLaunch.has("-UITestInMemory") ? Text(verbatim: game.question.isRight ? "true" : "false") : Text(verbatim: ""))
                    .shake(game.wrong.count)
                    .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag.width / size.width) * 14))
                    .offset(x: drag.width, y: drag.height * 0.25)
                    .overlay { hintOfDrag(size) }
                    .gesture(swipe(size))
                    .id(game.question.id)
                    .transition(.asymmetric(insertion: .pop(0.95), removal: .identity))
                ForEach(leaving) { item in
                    LeavingCard(from: item.from, isRight: item.isRight, width: size.width) {
                        card(item.question, size: size, corrects: false)
                            .overlay(alignment: item.isRight ? .topTrailing : .topLeading) { if item.isWell { SignBadge.right(52).padding(14) } }
                    }
                    .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        HStack(spacing: 12) {
            answer(false)
            answer(true)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 600)
        GameHint(text: L10n.text("You can swipe the card: left is wrong, right is right"), palette: palette)
            .padding(.vertical, 8)
            .focusable()
            .focusEffectDisabled()
            .focused($hasKeys)
            .onKeyPress(.leftArrow) { reply(false); return .handled }
            .onKeyPress(.rightArrow) { reply(true); return .handled }
            .onAppear { hasKeys = true }
            .task { await watchTheClock() }
    }

    private var score: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill").font(.system(size: 14)).foregroundStyle(palette.ink)
                    Text(verbatim: game.points.formatted()).font(AppFont.font(16, .bold, upTo: 20)).foregroundStyle(AppColor.textPrimary)
                        .contentTransition(.numericText()).monospacedDigit()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(GamePalette.piece, in: Capsule())
                .hop(game.points, to: 1.12)
                if game.isDouble {
                    Text(verbatim: "×2").font(AppFont.font(16, .bold, upTo: 20)).foregroundStyle(GamePalette.onInk)
                        .padding(.horizontal, 13).padding(.vertical, 7)
                        .background(palette.ink, in: Capsule())
                        .transition(.pop(0.3))
                }
            }
            HStack(spacing: 5) {
                ForEach(0..<SprintGame.row, id: \.self) { index in
                    Capsule().fill(index < game.inARow ? palette.ink : GamePalette.piece).frame(width: 17, height: 6)
                }
            }
        }
        .animation(.gameMove, value: game.points)
        .animation(.gameMove, value: game.inARow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: L10n.format("%lld points", game.points)))
        .accessibilityIdentifier("sprint.points")
    }

    private func card(_ question: SprintGame.Question, size: CGSize, corrects: Bool) -> some View {
        VStack(spacing: 18) {
            Text(verbatim: question.word.word).written(in: question.word.wordLanguage).font(AppFont.font(32, .bold, upTo: 42)).foregroundStyle(AppColor.textPrimary)
                .lineLimit(3)
            Capsule().fill(palette.tile).frame(width: 40, height: 4)
            VStack(spacing: 8) {
                Text(verbatim: question.shown).written(in: question.word.translationLanguage).font(AppFont.font(21, .semibold, upTo: 30))
                    .foregroundStyle(corrects ? question.isRight ? AppColor.success : AppColor.danger : AppColor.textSecondary)
                    .strikethrough(corrects && !question.isRight)
                if corrects, !question.isRight {
                    Text(verbatim: question.word.translation).written(in: question.word.translationLanguage).font(AppFont.font(21, .bold, upTo: 30)).foregroundStyle(AppColor.success)
                }
            }
            .lineLimit(3)
        }
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(width: size.width, height: size.height)
        .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(AppColor.danger, lineWidth: 3).opacity(corrects ? 1 : 0) }
        .pieceShadow(lifted: true)
    }

    /// Which answer the card will give when it is let go now.
    @ViewBuilder
    private func hintOfDrag(_ size: CGSize) -> some View {
        let share = drag.width / (size.width * 0.3)
        if abs(share) > 0.25 {
            (share > 0 ? SignBadge.right(56) : SignBadge.wrong(56))
                .scaleEffect(min(1.1, 0.6 + abs(share) * 0.45))
                .opacity(min(1, abs(share)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: share > 0 ? .topTrailing : .topLeading)
                .padding(14)
                .offset(x: drag.width)
                .allowsHitTesting(false)
        }
    }

    /// A tap that was meant for the card before does not answer the new one.
    @State private var cameAt: TimeInterval = -1

    private func swipe(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard stage.isRunning, !corrects, isDragging || takesAnswer() else { return }
                isDragging = true
                drag = value.translation
            }
            .onEnded { value in
                isDragging = false
                guard !corrects else { return drag = .zero }
                if abs(value.translation.width) > size.width * 0.3 || abs(value.predictedEndTranslation.width) > size.width * 0.75 {
                    reply(value.predictedEndTranslation.width > 0, isSwipe: true)
                } else {
                    withAnimation(.gameMove) { drag = .zero }
                }
            }
    }

    private func answer(_ isRight: Bool) -> some View {
        Button { reply(isRight) } label: {
            VStack(spacing: 8) {
                Image(systemName: isRight ? "checkmark" : "xmark").font(.system(size: 24, weight: .bold))
                    .foregroundStyle(isRight ? AppColor.success : AppColor.danger)
                Text(isRight ? "Right" : "Wrong").font(AppFont.font(16, .bold, upTo: 24)).foregroundStyle(AppColor.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, minHeight: 96)
            .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .pieceShadow()
        }
        .buttonStyle(GamePressStyle())
        .accessibilityIdentifier(isRight ? "sprint.right" : "sprint.wrong")
    }

    private func reply(_ isRight: Bool, isSwipe: Bool = false) {
        guard stage.isRunning, !isOver, takesAnswer(isSwipe: isSwipe), isSwipe || stage.elapsed - cameAt > 0.15 else { return }
        // A tap while the right translation is shown goes on.
        if corrects { return goOn() }
        stage.act()
        let question = game.question
        if game.answer(isRight) != nil {
            stage.right(game.inARow)
            // The last card of the minute: the end follows at once.
            guard takesAnswer() else { return }
            fly(question, isRight, isWell: true)
            advance()
        } else {
            stage.wrong()
            stage.announce(L10n.format("Mistake. %@", question.word.translation))
            withAnimation(.gameMove) {
                drag = .zero
                corrects = true
            }
            let id = question.id
            stage.after(1) { if corrects, game.question.id == id { goOn() } }
        }
    }

    /// The minute can be over before the watch has seen it.
    private func takesAnswer(isSwipe: Bool = false) -> Bool { stage.isCalm || SprintGame.takesAnswer(at: stage.elapsed, isSwipe: isSwipe) }

    private func goOn() {
        fly(game.question, false, isWell: false)
        corrects = false
        advance()
    }

    private func fly(_ question: SprintGame.Question, _ isRight: Bool, isWell: Bool) {
        leaving.append(Leaving(id: question.id, question: question, from: drag, isRight: isRight, isWell: isWell))
        let id = question.id
        stage.after(0.35) { leaving.removeAll { $0.id == id } }
    }

    private func advance() {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { drag = .zero }
        if stage.isCalm, game.answered >= SprintGame.calmQuestions { return finish() }
        cameAt = stage.elapsed
        withAnimation(.gameMove) { game.next(using: &generator) }
    }

    private func watchTheClock() async {
        guard !stage.isCalm else { return }
        var last = Int(SprintGame.seconds)
        while !Task.isCancelled, !isOver {
            let left = SprintGame.seconds - stage.elapsed, now = Int(left.rounded(.up))
            if now < last {
                last = now
                if now <= 10, now > 0 { beats += 1 }
                if now <= 5, now > 0 { stage.play(.tick) }
            }
            if left <= 0 {
                if isDragging { await stage.wait(left + SprintGame.swipeGrace) }
                // Left while the card was still being held: that game does not count.
                return Task.isCancelled ? () : finish()
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    private func finish() {
        guard !isOver else { return }
        isOver = true
        let marks = game.wrong.map { ($0, GameEnd.Mark.wrong) } + game.answers.map { ($0.wordID, .right) }
        let corrected = game.corrected.compactMap { stage.words?.word($0)?.word }
        stage.finish(
            size: 0, value: Double(game.points), stars: stage.isCalm ? game.calmStars : game.stars,
            detail: L10n.text("points") + " · " + L10n.format("%lld right", game.right) + ", " + GameEnd.mistakes(game.wrong.count),
            note: corrected.isEmpty ? nil : L10n.format("Put right on the way: %@", corrected.joined(separator: ", ")),
            answers: game.answers, lines: marks, onlyMistakes: true
        )
    }
}

/// Flies off from where the finger left it.
private struct LeavingCard<Card: View>: View {
    let from: CGSize
    let isRight: Bool
    let width: CGFloat
    @ViewBuilder let card: Card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isGone = false

    var body: some View {
        card
            .rotationEffect(.degrees(reduceMotion ? 0 : isGone ? isRight ? 16 : -16 : Double(from.width / width) * 14))
            .offset(x: isGone && !reduceMotion ? (isRight ? 1 : -1) * width * 1.5 : from.width, y: from.height * 0.25)
            .opacity(isGone && reduceMotion ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { withAnimation(.easeOut(duration: 0.3)) { isGone = true } }
    }
}
