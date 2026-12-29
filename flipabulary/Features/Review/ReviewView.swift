import SwiftUI
import SwiftData

struct ReviewView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    let sessionID: UUID
    let onClose: () -> Void

    @State private var session: ReviewSession?
    @State private var card: VocabularyCard?
    @State private var loadError: String?
    /// Of the card on a wide screen.
    @State private var contentHeight = CGFloat.infinity
    @State private var showEndConfirmation = false
    @State private var showSettings = false
    /// The answer of a card that is still flying away.
    @State private var thrown: (presentationID: UUID, grade: ReviewGrade)?
    @AccessibilityFocusState private var cardFocused: Bool

    private var config: SessionConfig? { session?.config }

    var body: some View {
        ZStack {
            AppColor.page.ignoresSafeArea()
            if let session, let config {
                if session.status != .active {
                    ReviewSummaryView(session: session, undo: undo, onClose: onClose)
                } else if session.currentPresentationID == nil {
                    waitingView(session, config: config)
                } else if let card {
                    GeometryReader { proxy in
                        let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
                        if mode == .compact || dynamicTypeSize.isAccessibilitySize {
                            compactReview(session, card: card, config: config)
                        } else {
                            expandedReview(session, card: card, config: config, mode: mode, height: proxy.size.height)
                        }
                    }
                } else {
                    missingCardView(session)
                }
            } else if let loadError {
                errorView(loadError)
            } else {
                ProgressView()
                    .tint(AppColor.accent)
            }
        }
        .preferredColorScheme(app.preferences.preferences.appearance.colorScheme)
        .onAppear {
            NotificationInbox.shared.activeReviews[sessionID] = session?.stackID
        }
        .onDisappear {
            finishThrow()
            app.router.reviewIsCovered = false
            if let card { app.sound.stop(owner: card.id) }
            if let session, session.status == .active {
                app.review.pause(session)
            }
            NotificationInbox.shared.activeReviews[sessionID] = nil
        }
        .task {
            loadSession()
        }
        .task(id: thrown?.presentationID) {
            guard thrown != nil else { return }
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            finishThrow()
        }
        .onChange(of: spokenWord, initial: true) { old, new in
            wordChanged(from: old, to: new)
        }
        .sheet(isPresented: $showSettings) {
            if let session {
                NavigationStack {
                    StackSettingsView(stackID: session.stackID, showsClose: true)
                        .environment(app)
                }
            }
        }
        .onLibraryChange {
            // The word on screen was deleted, moved or answered in another window: go on with the next one.
            guard let session, session.status == .active else { return }
            guard let card else {
                if app.review.waitsForLostWord(session), app.review.advanceIfPossible(session) {
                    self.card = app.review.currentCard(for: session)
                }
                return
            }
            guard card.modelContext == nil || session.currentPresentationID == nil || !app.review.isCurrentAvailable(in: session) else {
                // The words still to come change as well.
                if app.isReviewOpenInAnotherWindow { app.review.repair(session) }
                return
            }
            self.card = nil
            Task {
                app.review.repair(session)
                self.card = app.review.currentCard(for: session)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // The app may be closed from the app switcher before the card has left the screen.
            if phase != .active { finishThrow() }
        }
        .onChange(of: showSettings) { _, isShowing in
            app.router.reviewIsCovered = isShowing
            if !isShowing, let session, session.status == .active {
                app.review.resume(session)
            }
        }
        .confirmationDialog(
            "End this session?",
            isPresented: $showEndConfirmation,
            titleVisibility: .visible
        ) {
            Button("End session", role: .destructive) {
                app.haptics.warning()
                end()
            }
            Button("Continue learning", role: .cancel) {}
        } message: {
            Text("Completed ratings are kept. The ungraded card is discarded.")
        }
    }

    // MARK: Session loading

    private func loadSession() {
        guard session == nil else { return }
        guard let loaded = app.review.session(id: sessionID) else {
            loadError = "This review session is no longer available."
            return
        }
        session = loaded
        NotificationInbox.shared.activeReviews[sessionID] = loaded.stackID
        app.review.repair(loaded)
        card = app.review.currentCard(for: loaded)
        if loaded.status == .active {
            app.review.resume(loaded)
        }
        if DebugLaunch.has("-DebugReveal"), loaded.status == .active {
            _ = app.review.setShowingBack(loaded, showing: true)
        }
    }

    // MARK: Compact layout

    private func compactReview(_ session: ReviewSession, card: VocabularyCard, config: SessionConfig) -> some View {
        VStack(spacing: 0) {
            topBar(session)
            VStack(spacing: 12) {
                progressHeader(session)
                ScrollView {
                    VStack(spacing: 12) {
                        reviewCard(session, card: card, config: config, size: .regular)
                        SessionProgressDots(total: session.distinctCount, current: session.distinctPosition)
                            // The line at the top already says it.
                            .accessibilityHidden(true)
                        earlyRepeatHint(session, card: card)
                    }
                    .padding(.horizontal, 20)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.top, 6)
            actionArea(session)
        }
        .padding(.bottom, 4)
    }

    // MARK: Expanded layout

    private func expandedReview(
        _ session: ReviewSession,
        card: VocabularyCard,
        config: SessionConfig,
        mode: AppMetrics.LayoutMode,
        height: CGFloat
    ) -> some View {
        // The buttons under the card stay in sight on a low screen: an open iPhone Duo or an iPad mini on its side.
        let size: ReviewCardView.Face.Size = height >= 780 ? .wide : height >= 650 ? .regular : .compact
        return VStack(spacing: 0) {
            topBar(session)
            HStack(alignment: .top, spacing: mode.gap) {
                queueSidebar(session, config: config, width: mode == .duo ? 220 : 272)
                VStack(spacing: 14) {
                    ScrollView {
                        VStack(spacing: 14) {
                            elapsedHeader(session)
                            reviewCard(session, card: card, config: config, size: size)
                            SessionProgressDots(total: session.distinctCount, current: session.distinctPosition)
                            earlyRepeatHint(session, card: card)
                        }
                        .padding(.bottom, 4)
                        .frame(maxWidth: mode == .pad ? 452 : 346)
                        .frame(maxWidth: .infinity)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    // No higher than the card: the buttons stand right under it, and never below the screen.
                    .frame(maxHeight: contentHeight)
                    actionArea(session)
                        .frame(maxWidth: mode == .pad ? 452 : 346)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: 820, alignment: .top)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, mode.inset)
            .padding(.bottom, 12)
        }
    }

    private func topBar(_ session: ReviewSession) -> some View {
        HStack(spacing: 8) {
            Button {
                showEndConfirmation = true
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close review")
            .accessibilityIdentifier("review.close")

            Spacer()

            if app.review.canUndoLastAnswer(in: session) {
                Button(action: undo) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(thrown != nil)
                .accessibilityLabel("Undo last answer")
                .accessibilityIdentifier("review.undo")
            }

            Button {
                finishThrow()
                app.review.pause(session)
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Session settings")
            .accessibilityIdentifier("review.settings")
        }
        .overlay {
            let counter = session.progressCounter
            let lines = L10n.format("%lld of %lld\ncards", counter.position, counter.total).components(separatedBy: "\n")
            VStack(spacing: 1) {
                Text(verbatim: lines[0])
                    .font(AppFont.font(14, .semibold, upTo: 22))
                    .foregroundStyle(AppColor.textPrimary)
                    .monospacedDigit()
                Text(verbatim: lines.last ?? "")
                    .font(AppFont.font(9, .medium, upTo: 15))
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
    }

    /// One word repeated before its time: the two answers do not weigh the same, so say it before the answer.
    @ViewBuilder
    private func earlyRepeatHint(_ session: ReviewSession, card: VocabularyCard) -> some View {
        let state = card.snapshot
        if session.singleCardID != nil, state.lifecycle != .new, !LearningEngine.isDue(state, at: Date()) {
            Text("This word is not due yet: Good keeps its schedule, Again starts it over.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("review.early")
        }
    }

    private func progressHeader(_ session: ReviewSession) -> some View {
        let counter = session.progressCounter
        return ProgressLine(value: .ratio(session.distinctPosition - 1, of: session.distinctCount), height: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Session progress")
        .accessibilityValue("\(counter.position) of \(counter.total)")
        .padding(.horizontal, 20)
    }

    private func elapsedHeader(_ session: ReviewSession) -> some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { context in
            HStack {
                Text("Review in progress")
                    .font(AppFont.font(12, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
                Spacer()
                Label(clockText(app.review.elapsedSeconds(session, at: context.date).rounded(.down)), systemImage: "clock")
                    .font(AppFont.font(12, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
            }
        }
    }

    private func queueSidebar(_ session: ReviewSession, config: SessionConfig, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Queue")
            let queue = session.queue()
            let upcoming = queue.presentations
                .filter { $0.gradedAt == nil && $0.id != session.currentPresentationID }
                .prefix(6)
            VStack(spacing: 6) {
                ForEach(Array(upcoming), id: \.id) { presentation in
                    if let queued = app.library.card(id: presentation.cardID) {
                        let prompt = presentation.translationFirst ?? config.translationFirst ? queued.translation : queued.word
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(presentation.isRetry ? AppColor.peach : AppColor.divider)
                                .frame(width: 3, height: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(prompt)
                                    .font(AppFont.font(12, .semibold))
                                    .foregroundStyle(AppColor.textPrimary)
                                    .lineLimit(1)
                                Text(LocalizedStringKey(presentation.isRetry ? "repeat" : "next"))
                                    .font(AppFont.font(9, .regular))
                                    .foregroundStyle(AppColor.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: L10n.format("Upcoming %@: %@", L10n.text(presentation.isRetry ? "repeat" : "card"), prompt)))
                    }
                }
                if upcoming.isEmpty {
                    Text("No cards waiting")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textMuted)
                        .padding(.vertical, 12)
                }
            }
            Spacer()
        }
        .frame(width: width, alignment: .leading)
        .padding(.top, 6)
    }

    private func actionArea(_ session: ReviewSession) -> some View {
        VStack(spacing: 8) {
            if session.showingBack {
                HStack(spacing: 16) {
                    gradeButton(.again)
                    gradeButton(.good)
                }
                .padding(.horizontal, 20)
                .disabled(thrown != nil)
            } else {
                PrimaryActionButton(title: "Show answer", systemImage: "eye", action: flip)
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("review.reveal")
            }
            Button {
                showEndConfirmation = true
            } label: {
                Text("End session")
                    .font(AppFont.font(13, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review.end")
        }
        .padding(.top, 4)
    }

    private func gradeButton(_ grade: ReviewGrade) -> some View {
        GradeButton(grade: grade) {
            app.haptics.impact(grade == .good ? .medium : .rigid)
            rate(grade)
        }
        .accessibilityIdentifier(grade == .good ? "review.good" : "review.again")
    }

    // MARK: Review card

    private func reviewCard(_ session: ReviewSession, card: VocabularyCard, config: SessionConfig, size: ReviewCardView.Face.Size) -> some View {
        let presentation = session.currentPresentation()
        return ReviewCardView(
            card: card,
            ladder: RepeatLadder(rules: config.rules, snapshot: card.snapshot),
            isRetry: presentation?.isRetry ?? false,
            translationFirst: presentation?.translationFirst ?? config.translationFirst,
            showsBack: session.showingBack,
            size: size,
            isThrown: thrown != nil,
            flip: flip,
            answer: { grade in
                guard let id = session.currentPresentationID else { return }
                thrown = (id, grade)
            },
            covered: { isCovered in
                app.router.reviewIsCovered = isCovered
                guard session.status == .active else { return }
                if isCovered { app.review.pause(session) } else { app.review.resume(session) }
            }
        )
        // A new word is a new card: it does not turn back over the answer of the next word.
        .id(session.currentPresentationID)
        .accessibilityFocused($cardFocused)
    }

    /// Changes when the word being learned comes into sight.
    private struct SpokenWord: Equatable {
        var presentationID: UUID?
        var isVisible = false
    }

    private var spokenWord: SpokenWord {
        guard let session, session.status == .active, let presentationID = session.currentPresentationID else { return SpokenWord() }
        let translationFirst = session.currentPresentation()?.translationFirst ?? config?.translationFirst ?? false
        return SpokenWord(presentationID: presentationID, isVisible: !translationFirst || session.showingBack)
    }

    private func wordChanged(from old: SpokenWord, to new: SpokenWord) {
        if old.presentationID != new.presentationID || !new.isVisible { app.sound.stopPlaying() }
        guard new.isVisible, let session, let card = app.review.currentCard(for: session) else { return }
        let word = app.heard(card), recordings = app.preferences.preferences.playsRecordings
        Task { await app.voice.playUnasked(word, recordings: recordings) }
    }

    // MARK: Waiting / errors

    private func waitingView(_ session: ReviewSession, config: SessionConfig) -> some View {
        let next = session.queue().nextRetryAt ?? Date()
        return VStack(spacing: 0) {
            topBar(session)
            TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { context in
                let text = waitingText(clockText(next.timeIntervalSince(context.date).rounded(.up)))
                ViewThatFits(in: .vertical) {
                    text
                    ScrollView { text }
                }
                .frame(maxHeight: .infinity)
                .onChange(of: context.date) { _, date in
                    if date >= next, app.review.advanceIfPossible(session) { self.card = app.review.currentCard(for: session) }
                }
            }
            VStack(spacing: 8) {
                PrimaryActionButton(title: "End session", action: end)
                    .accessibilityIdentifier("review.waiting.end")
                Text("You can finish now. Ratings already saved are kept.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    private func waitingText(_ left: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "clock.badge.checkmark")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(AppColor.accentStrong)
            Text("Almost ready")
                .font(AppFont.screenTitle())
                .foregroundStyle(AppColor.textPrimary)
            Text(verbatim: left)
                .font(AppFont.font(34, .semibold))
                .foregroundStyle(AppColor.accentStrong)
                .monospacedDigit()
                .accessibilityLabel("Next review in \(left)")
            Text("This pause is on purpose. Right after an answer the word is still fresh in your memory. Take a short break: recalling it after a pause works better.")
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity)
    }

    private func missingCardView(_ session: ReviewSession) -> some View {
        VStack(spacing: 0) {
            topBar(session)
            Spacer()
            EmptyStateView(
                title: "This card is no longer available",
                message: "It was deleted or moved while the session was open.",
                actionTitle: "End session",
                action: end
            )
            Spacer()
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34))
                .foregroundStyle(AppColor.accentStrong)
            Text(LocalizedStringKey(message))
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
            PrimaryActionButton(title: "Back to words") { onClose() }
                .frame(maxWidth: 280)
        }
        .padding(28)
    }

    // MARK: Actions

    private func flip() {
        guard thrown == nil, let session, session.status == .active, session.currentPresentationID != nil else { return }
        app.haptics.impact(.light, intensity: 0.7)
        let showsBack = !session.showingBack
        withAnimation(.easeInOut(duration: 0.46)) {
            _ = app.review.setShowingBack(session, showing: showsBack)
        }
        if showsBack { cardFocused = true }
        announce(showsBack ? "Answer shown" : "Question shown")
    }

    private func finishThrow() {
        guard let thrown else { return }
        self.thrown = nil
        rate(thrown.grade, allowUnrevealed: true, expectedPresentationID: thrown.presentationID)
    }

    private func rate(_ grade: ReviewGrade, allowUnrevealed: Bool = false, expectedPresentationID: UUID? = nil) {
        guard thrown == nil, let session else { return }
        let result = app.review.grade(session, grade: grade, allowUnrevealed: allowUnrevealed, expectedPresentationID: expectedPresentationID)
        switch result {
        case .advanced:
            card = app.review.currentCard(for: session)
            announce(grade == .good ? "Good saved" : "Again saved")
        case .completed:
            card = nil
            app.haptics.success()
            announce("Session complete")
        case .waiting:
            card = nil
        case .skipped(let reason):
            card = app.review.currentCard(for: session)
            if let reason { app.router.showToast(reason) }
        case .duplicate:
            break
        case .failure(let message):
            app.router.showToast(message)
        }
    }

    private func undo() {
        guard thrown == nil, let session else { return }
        guard app.review.undoLastAnswer(in: session) else {
            return app.router.showToast("The session could not be updated.")
        }
        app.haptics.impact(.light)
        card = app.review.currentCard(for: session)
        announce("Answer undone")
    }

    private func end() {
        guard let session, !app.review.endSession(session) else { return }
        app.router.showToast("The session could not be updated.")
    }

    private func announce(_ key: String) {
        AccessibilityNotification.Announcement(L10n.text(key)).post()
    }

    private func clockText(_ seconds: Double) -> String {
        let seconds = max(0, seconds)
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3_600 ? .hourMinuteSecond : .minuteSecond))
    }
}
