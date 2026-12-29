import SwiftUI

/// The end of a review: what was answered, the mistakes and where to go on.
struct ReviewSummaryView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    let session: ReviewSession
    let undo: () -> Void
    let onClose: () -> Void

    @State private var openedMistake: EditorTarget?
    @State private var missed: [MissedWord] = []
    /// Words of this stack still due after the review.
    @State private var leftToday: Int?

    private struct MissedWord: Identifiable {
        let id: UUID
        let word: String
        let translation: String
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 12)

            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
            .frame(maxHeight: .infinity)

            if app.review.canUndoLastAnswer(in: session) {
                Button(action: undo) {
                    Label("Undo last answer", systemImage: "arrow.uturn.backward")
                        .font(AppFont.font(14, .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("review.undo")
            }
            if session.singleCardID == nil, app.review.totalReviewed(session) > 0 {
                Button {
                    let words = PracticeScope.words(session.queue().presentations.filter { $0.gradedAt != nil }.map(\.cardID))
                    goOn { [app] in app.startPractice(words) }
                } label: {
                    Text("Cram these words")
                        .font(AppFont.font(15, .semibold))
                        .foregroundStyle(AppColor.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .accessibilityIdentifier("review.practice")
            }
            if let leftToday, leftToday > 0 {
                SecondaryActionButton(title: "Continue review") {
                    goOn { [app] in app.startReview(scopeID: session.stackID) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .accessibilityIdentifier("review.continue")
            }
            if leftToday == 0, app.offersMoreWords(for: session.stackID) {
                MoreWordsButton(isRow: false) {
                    goOn { [app] in app.openMoreWords(for: session.stackID) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .accessibilityIdentifier("review.more")
            }
            PrimaryActionButton(title: "Done", systemImage: "checkmark") {
                close()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .accessibilityIdentifier("review.done")
        }
        .fullScreenCover(item: $openedMistake, onDismiss: { loadMissed() }) { target in
            CardEditorView(target: target, offersReview: false)
                .showsToasts(at: .top)
                .environment(app)
        }
        .task {
            loadMissed()
            guard session.singleCardID == nil else { return }
            leftToday = app.maintenance.dueCount(scopeID: session.stackID)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                Image(systemName: "checkmark")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(AppColor.onAccent)
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(AppColor.accentStrong))
                Text("Session complete")
                    .font(AppFont.screenTitle())
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Completed answers are saved. Unfinished cards stay in your library.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            let tiles = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            tiles {
                StatCard(count: app.review.totalReviewed(session), label: "Reviewed")
                    .accessibilityIdentifier("review.summary.reviewed")
                StatCard(count: session.goodCount, label: "Good")
                    .accessibilityIdentifier("review.summary.good")
                StatCard(count: session.againCount, label: "Again")
                    .accessibilityIdentifier("review.summary.again")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20)
            .padding(.top, 24)

            if let leftToday, leftToday > 0 {
                Text("Left for today: \(leftToday)")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .padding(.top, 16)
                    .accessibilityIdentifier("review.summary.left")
            }

            mistakes
        }
        .padding(.vertical, 12)
    }

    private func loadMissed() {
        missed = app.review.missedCardIDs(session).compactMap { id in
            app.library.card(id: id).map { MissedWord(id: id, word: $0.word, translation: $0.translation) }
        }
    }

    /// Words answered "Again" at least once, in the order they were asked.
    @ViewBuilder
    private var mistakes: some View {
        if !missed.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Mistakes", note: L10n.format("%lld words", missed.count))
                GroupedSurface {
                    ForEach(Array(missed.enumerated()), id: \.element.id) { index, card in
                        if index > 0 { SettingsDivider(inset: 64) }
                        Button { openedMistake = .edit(card.id) } label: {
                            HStack(spacing: 12) {
                                InitialTile(word: card.word, id: card.id, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: card.word)
                                        .font(AppFont.font(16, .semibold))
                                        .foregroundStyle(AppColor.textPrimary)
                                    Text(verbatim: card.translation)
                                        .font(AppFont.rowTranslation())
                                        .foregroundStyle(AppColor.textSecondary)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(AppColor.textMuted)
                            }
                            .padding(12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("review.mistake")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
        }
    }

    private func goOn(with next: @escaping @MainActor @Sendable () -> Void) {
        // Nothing can be taken back any more.
        app.review.undoableAnswers[session.id] = nil
        app.router.afterClosing = next
        onClose()
    }

    private func close() {
        onClose()
        app.reviewSummaryDidClose(session)
    }
}
