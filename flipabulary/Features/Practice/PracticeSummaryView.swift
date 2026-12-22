import SwiftUI

/// The end of a practice.
struct PracticeSummaryView: View {
    @Environment(AppEnvironment.self) private var app
    let run: PracticeRun
    let onAgain: (PracticeRun?) -> Void
    let onClose: () -> Void
    @State private var openedWord: EditorTarget?

    private var summary: PracticeRun.Summary { run.summary }
    private var share: Double { summary.words == 0 ? 0 : Double(summary.right) / Double(summary.words) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Round finished")
                    .sectionLabelStyle()
                    .padding(.top, 18)
                ring
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(24, .bold, relativeTo: .title2))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                facts
                if !summary.mistakes.isEmpty { mistakes }
                Text("Cram does not change when your cards come back.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textMuted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if !summary.mistakes.isEmpty {
                    SecondaryActionButton(title: "Only mistakes") { onAgain(run.onlyMistakes()) }
                        .accessibilityIdentifier("practice.onlyMistakes")
                }
                PrimaryActionButton(title: "Once more") { onAgain(run.again()) }
                    .accessibilityIdentifier("practice.again")
                Button(action: onClose) {
                    Text("Done")
                        .font(AppFont.font(15, .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("practice.done")
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(AppColor.page)
        }
        .fullScreenCover(item: $openedWord) { target in
            CardEditorView(target: target, offersReview: false)
                .showsToasts(at: .top)
                .environment(app)
        }
    }

    private var title: String {
        switch share {
        case 1...: "Perfect!"
        case 0.8...: "Almost perfect!"
        case 0.5...: "Good work!"
        default: "A good start!"
        }
    }

    private var ring: some View {
        ZStack {
            ProgressRing(progress: share, lineWidth: 12, size: 132, label: "Right at the first try")
            VStack(spacing: 2) {
                Text("\(summary.right) of \(summary.words)")
                    .font(AppFont.font(24, .bold, relativeTo: .title2))
                    .foregroundStyle(AppColor.textPrimary)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("at the first try")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .frame(width: 100)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practice.result")
    }

    private var facts: some View {
        HStack(spacing: 0) {
            fact("Accuracy", L10n.percent(share))
            Rectangle().fill(AppColor.divider).frame(width: 1, height: 40)
            fact("Mistakes", summary.mistakes.count.formatted(.number.locale(L10n.locale)))
            Rectangle().fill(AppColor.divider).frame(width: 1, height: 40)
            fact("Time", Duration.seconds(summary.seconds).formatted(.time(pattern: .minuteSecond)))
        }
        .padding(.vertical, 16)
        .raisedSurface()
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(LocalizedStringKey(title))
                .sectionLabelStyle()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(verbatim: value)
                .font(AppFont.font(20, .bold, relativeTo: .title3))
                .foregroundStyle(AppColor.textPrimary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var mistakes: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Mistakes")
            GroupedSurface {
                ForEach(Array(summary.mistakes.enumerated()), id: \.element) { index, id in
                    if let word = run.pool.word(id) {
                        if index > 0 { SettingsDivider(inset: 64) }
                        Button {
                            // Deleted meanwhile: there is nothing to open.
                            guard app.library.card(id: id) != nil else {
                                return app.router.showToast("That word is no longer in your library.")
                            }
                            openedWord = .edit(id)
                        } label: {
                            mistakeRow(word)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Text("Tap a word to open it")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
        }
        .padding(.top, 6)
    }

    private func mistakeRow(_ word: PracticeWord) -> some View {
        let mode = run.mode(of: word.id)
        return HStack(spacing: 12) {
            Image(systemName: mode?.systemImage ?? "circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 40, height: 40)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: word.word)
                    .font(AppFont.font(16, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(verbatim: word.translation)
                    .font(AppFont.rowTranslation())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let mode {
                Text(LocalizedStringKey(mode.title))
                    .font(AppFont.font(12, .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppColor.accentSoft, in: Capsule())
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
        }
        .padding(12)
        .contentShape(Rectangle())
    }
}
