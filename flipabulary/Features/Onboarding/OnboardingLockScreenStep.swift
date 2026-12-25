import SwiftUI

// MARK: - 5 On the Lock Screen

struct OnboardingLockScreenStep: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var wasUsed: Bool
    @State private var showsHelp = false

    var body: some View {
        VStack(spacing: 14) {
            LockScreenDemo(showsCard: !showsHelp) {
                app.haptics.selection()
                wasUsed = true
            }
            if !showsHelp { OnboardingCaption(title: "Live words", hint: "Tap the eye, then “Next”") }
            OnboardingHelp(
                title: "How to add a widget",
                steps: LockScreenHelpView.steps,
                isOpen: showsHelp
            ) {
                app.haptics.selection()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { showsHelp.toggle() }
            }
        }
    }
}

/// A Lock Screen with the sample words. Its card can be used.
struct LockScreenDemo: View {
    var showsCard = true
    var used: () -> Void = {}

    var body: some View {
        let snapshot = WidgetSnapshot.sample, cards = snapshot.stacks[0].cards
        VStack(spacing: 18) {
            LockScreenExample(
                line: LockWordTexts(cards[0], .init()).line, words: .words([cards[3]]), due: .due(12)
            )
            if showsCard { LiveWordsExample(snapshot: snapshot, settings: snapshot.lockScreen.live, used: used) }
        }
        .padding(.horizontal, 10)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: 360)
        .background(LockScreenWallpaper())
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

extension WidgetSnapshot {
    /// The words of the onboarding.
    static var sample: WidgetSnapshot {
        let cards = OnboardingSample.cards.enumerated().map { index, sample in
            WidgetCardSnapshot(
                id: UUID(uuidString: "BBBBBBBB-0000-0000-0000-00000000000\(index + 1)")!, word: sample.word,
                translation: sample.translation, lifecycle: "learning", repeatCount: 1, threshold: 13, dueAt: nil,
                createdAt: .distantPast
            )
        }
        let stack = WidgetStackSnapshot(
            id: UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000000")!, name: L10n.text("My words"), savedCount: cards.count,
            dueCount: 0, learnedCount: 0, learningCount: cards.count, newCount: 0, cards: cards
        )
        var snapshot = WidgetSnapshot.empty
        snapshot.stacks = [stack]
        snapshot.languageCode = L10n.locale.identifier
        snapshot.lockScreen.live.source = .stack(stack.id)
        snapshot.lockScreen.live.order = .inOrder
        return snapshot
    }
}
