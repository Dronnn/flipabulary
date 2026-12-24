import SwiftUI

/// Answers, times and the place on the ladder of a saved word. What is changed here is saved at once.
struct WordStatisticsSection: View {
    @Environment(AppEnvironment.self) private var app
    let cardID: UUID
    let statistics: WordStatistics?
    /// Something was saved, or could not be saved for this reason.
    let onChange: (LibraryWriteError?) -> Void
    let showAnswers: () -> Void
    let showPractice: () -> Void
    @State private var asksToStartOver = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Statistics")
            GroupedSurface {
                if let statistics {
                    rows(statistics)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 96)
                }
            }
            Text("Changes in this section are saved at once.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .padding(.horizontal, 4)
        }
        .confirmationDialog("Start this word over?", isPresented: $asksToStartOver, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { setFullyLearned(false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The word returns to the first learning step. Its answer history stays.")
        }
    }

    private func rows(_ stats: WordStatistics) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                answerTile("Again", count: stats.againCount, systemImage: "arrow.left.circle.fill", tint: AppColor.danger, id: "again")
                answerTile("Good", count: stats.goodCount, systemImage: "arrow.right.circle.fill", tint: AppColor.success, id: "good")
            }
            .padding(14)
            divider
            difficultyRow(stats)
            row("Total reviews", "\(stats.totalGrades)", id: "total")
            row("Accuracy", L10n.percent(stats.accuracy), id: "accuracy")
            row("Total time", DurationFormatting.short(stats.totalSeconds), id: "totalTime")
            row("Average time", DurationFormatting.short(stats.averageSeconds), id: "averageTime")
            row("Front / back", "\(DurationFormatting.short(stats.frontSeconds)) / \(DurationFormatting.short(stats.backSeconds))", id: "faces")
            row("Last review", stats.lastReviewedAt.map(L10n.dateTime) ?? L10n.text("Never"), id: "last")
            row("Next review", stats.nextDueAt.map(L10n.dateTime) ?? (stats.isFullyMastered ? L10n.text("Fully learned") : "—"), id: "next")
            divider
            VStack(alignment: .leading, spacing: 10) {
                RepeatLadderView(title: ladderTitle, ladder: stats.ladder, onMove: move)
                    .accessibilityIdentifier("card.stats.ladder")
                Text("Tap a bar or slide along the bars: everything up to there counts as done. Tap the last done bar to step back.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            divider
            learnedRow(stats)
            if stats.totalGrades > 0 {
                row("Answer history", "\(stats.totalGrades)", id: "history", action: showAnswers)
            }
            if stats.practice.answers > 0 {
                row("Cram", stats.practice.countText, id: "practice", action: showPractice)
            }
        }
    }

    // MARK: Rows

    private var divider: some View { SettingsDivider(inset: 16) }

    private func answerTile(_ title: String, count: Int, systemImage: String, tint: Color, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(12, .semibold))
            }
            .foregroundStyle(tint)
            Text("\(count)")
                .font(AppFont.statCount())
                .foregroundStyle(AppColor.textPrimary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text(title)), \(count)"))
        .accessibilityIdentifier("card.stats.\(id)")
    }

    /// With an action it opens something.
    @ViewBuilder
    private func row(_ title: String, _ value: String, id: String, action: (() -> Void)? = nil) -> some View {
        divider
        let content = HStack(spacing: 12) {
            AdaptiveRow {
                Text(LocalizedStringKey(title))
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: value)
                    .font(AppFont.font(14, .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        Group {
            if let action {
                Button(action: action) { content }.buttonStyle(.plain)
            } else {
                content
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text(title)), \(value)"))
        .accessibilityAddTraits(action == nil ? [] : .isButton)
        .accessibilityIdentifier("card.stats.\(id)")
    }

    private func difficultyRow(_ stats: WordStatistics) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(stats.isDifficult ? AppColor.accentStrong : AppColor.textMuted)
                .frame(width: 28)
            AdaptiveRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Difficult words")
                        .font(AppFont.fieldValue())
                        .foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(stats.isDifficult ? "In Difficult words" : "Not in Difficult words"))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                Spacer(minLength: 0)
                Button(LocalizedStringKey(stats.isDifficult ? "Remove from Difficult" : "Mark as Difficult")) {
                    let marks = !stats.isDifficult
                    report(
                        app.library.setDifficult(cardID: cardID, isDifficult: marks),
                        toast: marks ? "Word marked as difficult." : "Word removed from Difficult."
                    )
                }
                .font(AppFont.font(12, .semibold))
                .foregroundStyle(AppColor.accentStrong)
                .buttonStyle(TapAreaStyle())
                .accessibilityIdentifier("card.difficultToggle")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
    }

    private func learnedRow(_ stats: WordStatistics) -> some View {
        Button {
            if stats.isFullyMastered, !app.library.canRestoreProgress(cardID: cardID) {
                asksToStartOver = true
            } else {
                setFullyLearned(!stats.isFullyMastered)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: stats.isFullyMastered ? "checkmark.seal.fill" : "checkmark.seal")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(stats.isFullyMastered ? AppColor.success : AppColor.accentStrong)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(stats.isFullyMastered ? "Fully learned" : "Mark fully learned"))
                        .font(AppFont.fieldValue())
                        .foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(stats.isFullyMastered
                        ? "Return to learning to review it again."
                        : "Complete every learning stage as if all answers were Good."))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if stats.isFullyMastered {
                    Image(systemName: "arrow.counterclockwise")
                        .foregroundStyle(AppColor.accentStrong)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("card.markMastered")
    }

    private func ladderTitle(_ ladder: RepeatLadder) -> String {
        if let interval = ladder.currentText { return L10n.format("Interval now: %@", interval) }
        return L10n.text(ladder.position == .finished ? "Fully learned" : "Not repeated yet")
    }

    // MARK: Changes

    private func move(to done: Int) {
        report(app.library.setLadder(cardID: cardID, done: done))
    }

    private func setFullyLearned(_ mastered: Bool) {
        let restores = !mastered && app.library.canRestoreProgress(cardID: cardID)
        report(
            app.library.setFullyLearned(cardID: cardID, mastered: mastered),
            toast: mastered ? "Word marked as fully learned."
                : restores ? "The mark is removed. Progress is back." : "Word returned to learning."
        )
    }

    private func report(_ result: Result<Void, LibraryWriteError>, toast: String? = nil) {
        guard case .failure(let error) = result else {
            app.haptics.selection()
            if let toast { app.router.showToast(toast) }
            return onChange(nil)
        }
        onChange(error)
    }
}
