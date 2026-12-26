import SwiftUI

/// The end of a practice.
struct PracticeSummaryView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
                Text(verbatim: L10n.format("%lld of %lld words at the first try", summary.right, summary.words)
                    + " · " + L10n.inLine("Accuracy") + " " + L10n.percent(share))
                    .font(AppFont.font(13, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, -8)
                facts
                if summary.mistakes.isEmpty { clean } else { mistakes }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                Text("The schedule of your cards has not changed")
                    .font(AppFont.font(13, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                if !summary.mistakes.isEmpty {
                    SecondaryActionButton(title: "Only mistakes") { onAgain(run.onlyMistakes()) }
                        .accessibilityIdentifier("practice.onlyMistakes")
                }
                PrimaryActionButton(title: "Once more") { onAgain(run.again()) }
                    .accessibilityIdentifier("practice.again")
                Button(action: onClose) {
                    Text("Done")
                        .font(AppFont.font(15, .semibold))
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
        let lines = L10n.format("%lld of %lld\nwords", summary.right, summary.words).components(separatedBy: "\n")
        return ZStack {
            ProgressRing(progress: share, lineWidth: 12, size: 132, label: "Right at the first try", color: AppColor.accentStrong)
            VStack(spacing: 2) {
                Text(verbatim: lines[0])
                    .font(AppFont.font(26, .bold, relativeTo: .title2))
                    .foregroundStyle(AppColor.textPrimary)
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                if summary.words > 1 {
                    Text(verbatim: lines.last ?? "")
                        .font(AppFont.font(12.5, .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
            }
            .frame(width: 96, height: 90)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practice.result")
    }

    private var facts: some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            fact("Right at once", L10n.format("%lld of %lld", summary.right, summary.words))
            factDivider
            fact("Mistakes", summary.mistakes.count.formatted(.number.locale(L10n.locale)))
            factDivider
            fact("Time", Duration.seconds(summary.seconds).formatted(.time(pattern: .minuteSecond)))
        }
        .padding(.vertical, 16)
        .raisedSurface()
    }

    @ViewBuilder
    private var factDivider: some View {
        if !dynamicTypeSize.isAccessibilitySize { Rectangle().fill(AppColor.divider).frame(width: 1, height: 40) }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(LocalizedStringKey(title))
                .sectionLabelStyle()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(verbatim: value)
                .font(AppFont.font(22, .bold, relativeTo: .title3))
                .foregroundStyle(AppColor.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var clean: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Mistakes")
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(AppColor.success)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("No mistakes")
                        .font(AppFont.font(16, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("All words were right at the first try")
                        .font(AppFont.rowTranslation())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(16)
            .raisedSurface()
            .accessibilityElement(children: .combine)
        }
        .padding(.top, 6)
    }

    private var mistakes: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Mistakes", note: L10n.format("%lld words", summary.mistakes.count))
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
        let mode = run.missedMode(of: word.id)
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
