import SwiftUI

/// A word on the left, a translation on the right. The first attempt of a word counts; it stays until its pair is found.
/// Several words can have the same translation: any of them is right.
struct PracticePairsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.isPracticeCompact) private var isCompact
    let run: PracticeRun
    let question: PracticeQuestion
    let onError: (String) -> Void
    let onSolved: () -> Void

    @State private var translations: [UUID] = []
    @State private var word: UUID?
    @State private var translation: UUID?
    @State private var pairs = PracticePairs()
    @State private var missed: (word: UUID, translation: UUID)?

    private var isSolved: Bool { question.wordIDs.allSatisfy(pairs.found.contains) }

    var body: some View {
        PracticeLayout {
            VStack(spacing: isCompact ? 6 : 12) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .accessibilityHidden(true)
                    Text("Pairs found: \(question.wordIDs.filter(pairs.found.contains).count) of \(question.wordIDs.count)")
                        .font(AppFont.font(12, .semibold))
                }
                    .foregroundStyle(AppColor.success)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(AppColor.success.opacity(0.12), in: Capsule())
                    .overlay(Capsule().stroke(AppColor.success.opacity(0.4), lineWidth: 1))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("practice.pairs.found")
                Grid(horizontalSpacing: 10, verticalSpacing: isCompact ? 6 : 10) {
                    GridRow {
                        Text("Words").sectionLabelStyle().gridColumnAlignment(.leading)
                        Text("Translations").sectionLabelStyle().gridColumnAlignment(.leading)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    ForEach(Array(zip(question.wordIDs, rightColumn)), id: \.0) { left, right in
                        GridRow {
                            cell(left, .word)
                            cell(right, .translation)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        } bottom: {
            Group {
                if isSolved {
                    PrimaryActionButton(title: "Next") { run.next() }
                        .accessibilityIdentifier("practice.continue")
                } else {
                    Text("Tap a word, then its translation")
                        .font(AppFont.font(13.5, .semibold))
                        .foregroundStyle(AppColor.accentInk)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .padding(.horizontal, 12)
                        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .practiceBottomBar()
        }
        .onAppear {
            guard translations.isEmpty else { return }
            translations = question.wordIDs.shuffled()
            // Straight lines would give the answer away.
            if translations == question.wordIDs { translations.reverse() }
        }
        .onChange(of: isSolved) { _, isSolved in
            // Also when the last open word was deleted in another window.
            if isSolved { onSolved() }
        }
        .onChange(of: question.wordIDs) { before, after in
            for id in before where !after.contains(id) { pairs.remove(id, from: after) }
        }
    }

    /// Words deleted in another window leave both columns.
    private var rightColumn: [UUID] { translations.filter(question.wordIDs.contains) }

    private func cell(_ id: UUID, _ side: PracticeSide) -> some View {
        let isFound = side == .word ? pairs.found.contains(id) : pairs.isFound(translation: id)
        let isMissed = side == .word ? missed?.word == id : missed?.translation == id
        let isChosen = side == .word ? word == id : translation == id
        let text = run.pool.word(id)?.text(side) ?? ""
        let color: Color? = isFound ? AppColor.success : isMissed ? AppColor.danger : isChosen ? AppColor.accent : nil
        return Button {
            choose(id, side)
        } label: {
            HStack(spacing: 7) {
                if isFound || isMissed {
                    Image(systemName: isFound ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(color ?? AppColor.accent)
                } else if isChosen {
                    Circle().fill(AppColor.accent).frame(width: 8, height: 8)
                }
                Text(verbatim: text)
                    .font(AppFont.font(16, .semibold))
                    .foregroundStyle(isChosen && !isFound ? AppColor.accentInk : AppColor.textPrimary)
                    .multilineTextAlignment(.leading)
                    .keepingWhole(text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, isCompact ? 6 : 10)
            .frame(maxWidth: .infinity, minHeight: isCompact ? 44 : 60, maxHeight: .infinity)
            .practiceOption(
                color, tint: isFound || isMissed ? 0.14 : 0,
                fill: isChosen && !isFound && !isMissed ? AppColor.accentSoft : AppColor.surface, isRaised: !isFound
            )
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isFound)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityValue(isFound ? Text("Found") : Text(verbatim: ""))
        .accessibilityIdentifier("practice.pairs.\(side == .word ? "word" : "translation").\(run.pool.word(id)?.word ?? "")")
    }

    private func choose(_ id: UUID, _ side: PracticeSide) {
        missed = nil
        if side == .word { word = word == id ? nil : id } else { translation = translation == id ? nil : id }
        app.haptics.selection()
        guard let word, let translation else { return }
        let isRight = pairs.matches(word, translation, of: question.wordIDs, in: run.pool)
        self.word = nil
        self.translation = nil
        // The attempt belongs to the word. Later ones are not counted.
        if run.result(of: word) == nil {
            switch run.record(isRight ? .right : .wrong, for: word, in: question.id) {
            case .saved: break
            // The word was deleted in another window.
            case .ignored: return
            case .failure(let message): return onError(message)
            }
        }
        withAnimation(.easeOut(duration: 0.2)) {
            if isRight { pairs.take(translation, for: word, of: question.wordIDs) } else { missed = (word, translation) }
        }
        isRight ? app.haptics.success() : app.haptics.error()
        AccessibilityNotification.Announcement(L10n.text(isRight ? "Right!" : "Wrong")).post()
    }
}
