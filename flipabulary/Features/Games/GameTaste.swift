import SwiftUI

/// Memory with six cards to touch, in the onboarding and in "What's New". Nothing is counted or kept.
struct GameTaste: View {
    var solved: () -> Void = {}

    @Environment(AppEnvironment.self) private var app
    @State private var game = GameTaste.deal()
    @State private var happy: [Int: Int] = [:]
    @State private var wave = 0
    @State private var round = 0
    @State private var delays: [Task<Void, Never>] = []

    private let palette = GameKind.memory.palette

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { box in
                let gap: CGFloat = 10, width = (box.size.width - gap * 2) / 3
                VStack(spacing: gap) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(0..<3, id: \.self) { column in card(row * 3 + column, CGSize(width: width, height: (box.size.height - gap) / 2)) }
                        }
                    }
                }
            }
            .frame(height: 216)
            .id(round)
            HStack(spacing: 10) {
                Image(systemName: game.isOver ? "checkmark.circle.fill" : "hand.tap.fill")
                    .foregroundStyle(game.isOver ? AppColor.success : palette.ink)
                    .accessibilityHidden(true)
                Text(game.isOver ? "All pairs found!" : "Turn two cards over: a word and its translation")
                    .foregroundStyle(AppColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("taste.hint")
                if game.isOver {
                    Spacer(minLength: 0)
                    Button("Once more", action: again)
                        .font(AppFont.font(14, .bold))
                        .foregroundStyle(palette.ink)
                        .buttonStyle(TapAreaStyle())
                        .accessibilityIdentifier("taste.again")
                }
            }
            .font(AppFont.body())
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .padding(16)
        .background(palette.ground, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .frame(maxWidth: 480)
        .onDisappear {
            stopDelays()
            game.close()
        }
    }

    private func card(_ index: Int, _ size: CGSize) -> some View {
        let card = game.cards[index], isFound = game.isFound(index), isOpen = isFound || game.open.contains(index)
        return Button { tap(index) } label: {
            MemoryCard(
                card: card, palette: palette, size: size, isOpen: isOpen, isFound: isFound, isWrong: game.open.count == 2 && game.open.contains(index)
            )
        }
        .buttonStyle(GamePressStyle())
        .hop(happy[index] ?? 0, to: 1.08)
        .hop(wave, delay: Double(index) * 0.04, to: 1.07)
        .zIndex(isOpen && !isFound ? 1 : 0)
        .accessibilityLabel(Text(verbatim: L10n.format("Card %lld", index + 1)))
        .accessibilityValue(isOpen ? Text(verbatim: card.text) : Text("Closed"))
        .accessibilityIdentifier("taste.card")
    }

    private func tap(_ index: Int) {
        let event = withAnimation(.easeInOut(duration: 0.32)) { game.tap(index) }
        guard event != .none else { return }
        AccessibilityNotification.Announcement(game.cards[index].text).post()
        let round = round, moves = game.moves
        switch event {
        case .none: break
        case .opened: app.haptics.selection()
        case .noPair:
            app.haptics.impact(.rigid, intensity: 0.45)
            after(1.4) {
                guard round == self.round, game.moves == moves, game.open.count == 2 else { return }
                withAnimation(.easeInOut(duration: 0.32)) { game.close() }
            }
        case .pair, .finished:
            let id = game.cards[index].wordID
            after(0.3) {
                guard round == self.round else { return }
                app.haptics.success()
                for card in game.cards where card.wordID == id { happy[card.id, default: 0] += 1 }
                if event == .finished { after(0.3) { wave += 1 } }
            }
            if event == .finished { solved() }
        }
    }

    private func after(_ seconds: Double, _ action: @escaping () -> Void) {
        delays.append(Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            action()
        })
    }

    private func stopDelays() {
        delays.forEach { $0.cancel() }
        delays = []
    }

    private func again() {
        stopDelays()
        withAnimation(.easeInOut(duration: 0.25)) {
            game = Self.deal()
            happy = [:]
            round += 1
        }
    }

    private static func deal() -> MemoryGame {
        var generator = SystemRandomNumberGenerator()
        let words = OnboardingSample.practice.shuffled().prefix(3).map { PracticeWord(id: UUID(), stackID: UUID(), word: $0.word, translation: $0.translation) }
        return MemoryGame(words: Array(words), using: &generator)
    }
}
