import SwiftUI
import SwiftData
import UIKit

/// Keeps a card swipe on the axis chosen when the gesture starts. Re-checking
/// the dominant axis on every update makes the card stall at the centre when
/// the swipe reverses direction.
struct SwipeAxisLock {
    /// The answer a finished swipe gives, or nil when the card should go back.
    static func grade(translation: CGSize, predictedWidth: CGFloat, threshold: CGFloat) -> ReviewGrade? {
        let actual = translation.width
        // Past the threshold the card already shows an answer. Pulling it back at the last moment must not
        // record the opposite one.
        if abs(actual) >= threshold, actual * predictedWidth < 0 { return nil }
        let width = abs(predictedWidth) > abs(actual) ? predictedWidth : actual
        guard abs(width) >= threshold, abs(width) > abs(translation.height) else { return nil }
        return width > 0 ? .good : .again
    }

    enum Axis {
        case horizontal, vertical
    }

    private(set) var axis: Axis?
    private let activationDistance: CGFloat = 8

    mutating func tracksHorizontal(_ translation: CGSize) -> Bool {
        if axis == nil {
            let horizontal = abs(translation.width)
            let vertical = abs(translation.height)
            guard horizontal >= activationDistance || vertical >= activationDistance else {
                return false
            }
            axis = horizontal > vertical ? .horizontal : .vertical
        }
        return axis == .horizontal
    }

    mutating func reset() {
        axis = nil
    }
}

private struct MissedWord: Identifiable {
    let id: UUID
    let word: String
    let translation: String
}

struct ReviewView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    let sessionID: UUID
    let onClose: () -> Void

    @State private var session: ReviewSession?
    @State private var card: VocabularyCard?
    @State private var loadError: String?
    /// Words of this stack still due after the review.
    @State private var openedMistake: EditorTarget?
    @State private var missed: [MissedWord] = []
    @State private var leftToday: Int?
    @State private var showEndConfirmation = false
    @State private var showSettings = false
    @State private var ratingLocked = false
    @State private var now = Date()
    @State private var reviewStarted = false
    @State private var dragOffset: CGSize = .zero
    @State private var swipeAxis = SwipeAxisLock()
    @State private var isThrowing = false
    @State private var throwTask: Task<Void, Never>?
    /// Saves the answer of a card that is still flying away.
    @State private var finishThrow: (() -> Void)?
    @State private var didCrossSwipeThreshold = false

    private let swipeThreshold: CGFloat = 120

    @AccessibilityFocusState private var answerFocused: Bool

    private var config: SessionConfig? { session?.config }

    var body: some View {
        ZStack {
            AppColor.page.ignoresSafeArea()
            if let session, let config {
                if session.status != .active {
                    summaryView(session)
                } else if session.currentPresentationID == nil {
                    waitingView(session, config: config)
                } else if let card {
                    GeometryReader { proxy in
                        let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
                        if mode == .compact || dynamicTypeSize.isAccessibilitySize {
                            compactReview(session, card: card, config: config)
                        } else {
                            expandedReview(session, card: card, config: config, mode: mode)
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
            finishThrow?()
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
        .onChange(of: session?.currentPresentationID) { _, _ in
            dragOffset = .zero
            swipeAxis.reset()
            didCrossSwipeThreshold = false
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
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            // The word on screen was deleted, moved or answered in another window: go on with the next one.
            guard let session, let card, session.status == .active else { return }
            guard card.modelContext == nil || !app.review.isCurrentAvailable(in: session) else {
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
            if phase != .active { finishThrow?() }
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
                guard let session else { return }
                app.haptics.warning()
                end(session)
                ratingLocked = false
            }
            Button("Continue learning", role: .cancel) {}
        } message: {
            Text("Completed ratings are kept. The ungraded card is discarded.")
        }
    }

    // MARK: Session loading

    private func loadSession() {
        guard !reviewStarted else { return }
        reviewStarted = true
        guard let loaded = app.review.session(id: sessionID) else {
            loadError = "This review session is no longer available."
            return
        }
        session = loaded
        NotificationInbox.shared.activeReviews[sessionID] = loaded.stackID
        app.review.repair(loaded)
        card = app.review.currentCard(for: loaded)
        now = Date()
        if loaded.status == .active {
            app.review.resume(loaded)
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-DebugReveal"), loaded.status == .active {
            _ = app.review.reveal(loaded)
        }
        #endif
    }

    // MARK: Compact layout

    private func compactReview(_ session: ReviewSession, card: VocabularyCard, config: SessionConfig) -> some View {
        VStack(spacing: 0) {
            topBar(session)
            VStack(spacing: 12) {
                progressHeader(session)
                ScrollView {
                    VStack(spacing: 12) {
                        reviewCard(session, card: card, config: config, expanded: false)
                        SessionProgressDots(
                            total: app.review.distinctCount(session),
                            current: session.distinctPosition
                        )
                        earlyRepeatHint(session, card: card)
                    }
                    .padding(.horizontal, 20)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.top, 6)
            actionArea(session, card: card, config: config)
        }
        .padding(.bottom, 4)
    }

    // MARK: Expanded layout

    private func expandedReview(
        _ session: ReviewSession,
        card: VocabularyCard,
        config: SessionConfig,
        mode: AppMetrics.LayoutMode
    ) -> some View {
        VStack(spacing: 0) {
            topBar(session)
            HStack(alignment: .top, spacing: mode.gap) {
                queueSidebar(session, config: config, width: mode == .duo ? 220 : 272)
                ScrollView {
                    VStack(spacing: 14) {
                        elapsedHeader(session)
                        reviewCard(session, card: card, config: config, expanded: true)
                        SessionProgressDots(
                            total: app.review.distinctCount(session),
                            current: session.distinctPosition
                        )
                        earlyRepeatHint(session, card: card)
                        actionArea(session, card: card, config: config)
                    }
                    .frame(maxWidth: mode == .pad ? 452 : 346)
                    .frame(maxWidth: .infinity)
                }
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
                if session.status == .active {
                    showEndConfirmation = true
                } else {
                    onClose()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close review")
            .accessibilityIdentifier("review.close")

            Spacer()

            if app.review.canUndoLastAnswer(in: session) {
                Button {
                    undo(session)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(isThrowing)
                .accessibilityLabel("Undo last answer")
                .accessibilityIdentifier("review.undo")
            }

            Button {
                finishThrow?()
                app.review.pause(session)
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Session settings")
            .accessibilityIdentifier("review.settings")
        }
        .overlay {
            if session.status == .active {
                let counter = session.progressCounter
                VStack(spacing: 1) {
                    Text("\(counter.position) of \(counter.total)")
                        .font(AppFont.font(14, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .monospacedDigit()
                    Text("cards")
                        .font(AppFont.font(9, .medium))
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
    }

    /// One word repeated before its time: the two answers do not weigh the same, so say it before the answer.
    @ViewBuilder
    private func earlyRepeatHint(_ session: ReviewSession, card: VocabularyCard) -> some View {
        let state = card.snapshot
        if session.singleCardID != nil, state.lifecycle != .new, !LearningEngine.isDue(state, at: now) {
            Text("This word is not due yet: Good keeps its schedule, Again starts it over.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("review.early")
        }
    }

    @ViewBuilder
    private func undoButton(_ session: ReviewSession) -> some View {
        if app.review.canUndoLastAnswer(in: session) {
            Button {
                undo(session)
            } label: {
                Label("Undo last answer", systemImage: "arrow.uturn.backward")
                    .font(AppFont.font(14, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review.undo")
        }
    }

    private func progressHeader(_ session: ReviewSession) -> some View {
        let counter = session.progressCounter
        return VStack(spacing: 6) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppColor.divider)
                    Capsule()
                        .fill(AppColor.accent)
                        .frame(width: proxy.size.width * progressFraction(session))
                }
            }
            .frame(height: 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Session progress")
            .accessibilityValue("\(counter.position) of \(counter.total)")
        }
        .padding(.horizontal, 20)
    }

    private func progressFraction(_ session: ReviewSession) -> Double {
        let total = max(1, app.review.distinctCount(session))
        return min(1, max(0, Double(session.distinctPosition - (session.currentPresentationID == nil ? 0 : 1)) / Double(total)))
    }

    private func elapsedHeader(_ session: ReviewSession) -> some View {
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { context in
            HStack {
                Text("Review in progress")
                    .font(AppFont.font(12, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
                Spacer()
                Label(elapsedText(app.review.elapsedSeconds(session, at: context.date)), systemImage: "clock")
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
                        let translationFirst = presentation.translationFirst ?? config.translationFirst
                        let prompt = promptText(card: queued, config: config, translationFirst: translationFirst)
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

    private func actionArea(_ session: ReviewSession, card: VocabularyCard, config: SessionConfig) -> some View {
        VStack(spacing: 8) {
            if !session.showingBack {
                PrimaryActionButton(title: "Show answer", systemImage: "eye", isEnabled: true) {
                    flip(session)
                }
                .padding(.horizontal, session.status == .active ? 20 : 0)
                .accessibilityIdentifier("review.reveal")
            } else {
                HStack(spacing: 16) {
                    Button {
                        app.haptics.impact(.rigid)
                        rate(session, grade: .again)
                    } label: {
                        VStack(spacing: 2) {
                            Text("Again")
                                .font(AppFont.primaryAction())
                            Text("reset")
                                .font(AppFont.font(10, .regular))
                                .opacity(0.8)
                        }
                        .foregroundStyle(AppColor.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(ratingLocked || isThrowing)
                    .accessibilityIdentifier("review.again")

                    Button {
                        app.haptics.impact(.medium)
                        rate(session, grade: .good)
                    } label: {
                        VStack(spacing: 2) {
                            Text("Good")
                                .font(AppFont.primaryAction())
                            Text("remembered")
                                .font(AppFont.font(10, .regular))
                        }
                        .foregroundStyle(AppColor.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(AppColor.accentStrong, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(ratingLocked || isThrowing)
                    .accessibilityIdentifier("review.good")
                }
                .padding(.horizontal, 20)
                .opacity(ratingLocked ? 0.72 : 1)
            }
            Button {
                showEndConfirmation = true
            } label: {
                Text("End session")
                    .font(AppFont.font(13, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(minHeight: 40)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review.end")
        }
        .padding(.top, 4)
    }

    // MARK: Review card

    private func reviewCard(
        _ session: ReviewSession,
        card: VocabularyCard,
        config: SessionConfig,
        expanded: Bool
    ) -> some View {
        let currentPresentation = session.currentPresentation()
        let state = card.learningState?.snapshot ?? .fresh
        let ladder = RepeatLadder(rules: config.rules, snapshot: state)
        let isRetry = currentPresentation?.isRetry ?? false
        let translationFirst = currentPresentation?.translationFirst ?? config.translationFirst
        let showingBack = session.showingBack
        let swipeProgress = min(1, abs(dragOffset.width) / swipeThreshold)
        let content = VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(LocalizedStringKey(isRetry ? "REPEAT · \(state.lifecycle.title.uppercased())" : state.lifecycle == .new ? "NEW CARD" : state.lifecycle.title.uppercased()))
                    .font(AppFont.font(9.5, .semibold))
                    .tracking(1.1)
                    .foregroundStyle(AppColor.accentInk)
                Spacer()
                Text("\(ladder.reached) / \(ladder.count) repeats")
                    .font(AppFont.font(10.5, .medium))
                    .foregroundStyle(AppColor.textPrimary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background(AppColor.accentSoft)

            Spacer(minLength: expanded ? 34 : 24)

            ZStack {
                frontContent(card: card, config: config, expanded: expanded, translationFirst: translationFirst)
                    .opacity(showingBack ? 0 : 1)
                    .rotation3DEffect(
                        .degrees(showingBack ? -180 : 0),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.55
                    )
                    .accessibilityHidden(true)
                backContent(card: card, config: config, expanded: expanded, translationFirst: translationFirst)
                    .opacity(showingBack ? 1 : 0)
                    .rotation3DEffect(
                        .degrees(showingBack ? 0 : 180),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.55
                    )
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: expanded ? 370 : 280)
            .animation(.easeInOut(duration: 0.46), value: showingBack)

            Spacer(minLength: expanded ? 34 : 24)

            HStack(spacing: 6) {
                Image(systemName: showingBack ? "arrow.triangle.2.circlepath" : "hand.tap")
                Text(LocalizedStringKey(showingBack ? "Tap to flip back · swipe left or right to rate" : "Tap the card or Show answer"))
            }
            .font(AppFont.font(11.5, .regular))
            .foregroundStyle(AppColor.textMuted)
            .padding(.bottom, 18)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: expanded ? 560 : 420)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
        .shadow(color: AppColor.shadow.opacity(app.preferences.preferences.appearance == .dark ? 0.4 : 0.08), radius: 14, x: 0, y: 8)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

        let cardLabel = showingBack
            ? backAccessibilityLabel(card: card, config: config, translationFirst: translationFirst)
            : frontAccessibilityLabel(card: card, config: config, translationFirst: translationFirst)

        return content
            .overlay(alignment: .topLeading) {
                swipeStamp(
                    text: "AGAIN",
                    color: AppColor.danger,
                    opacity: dragOffset.width < 0 ? swipeProgress : 0,
                    rotation: -11
                )
            }
            .overlay(alignment: .topTrailing) {
                swipeStamp(
                    text: "GOOD",
                    color: AppColor.success,
                    opacity: dragOffset.width > 0 ? swipeProgress : 0,
                    rotation: 11
                )
            }
            .offset(dragOffset)
            .rotationEffect(.degrees(max(-12, min(12, Double(dragOffset.width / 22)))))
            .scaleEffect(1 - min(abs(dragOffset.width) / 4_000, 0.04))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onTapGesture {
                flip(session)
            }
            .simultaneousGesture(cardDragGesture(session))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(cardLabel)
            .accessibilityHint(showingBack ? "Double tap to flip back. Use Again or Good to rate." : "Double tap to flip the card and show the answer.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                flip(session)
            }
            .accessibilityActions {
                if let recording = card.recording, !translationFirst || showingBack {
                    Button("Play recording") { app.toggleSound(recording, owner: card.id) }
                }
            }
            .accessibilityIdentifier("review.card")
    }

    private func swipeStamp(text: String, color: Color, opacity: Double, rotation: Double) -> some View {
        Text(LocalizedStringKey(text))
            .font(AppFont.font(19, .bold))
            .tracking(1.4)
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(color, lineWidth: 3)
            )
            .rotationEffect(.degrees(rotation))
            .opacity(opacity)
            .padding(22)
            .allowsHitTesting(false)
    }

    private func cardDragGesture(_ session: ReviewSession) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !ratingLocked, !isThrowing else { return }
                guard swipeAxis.tracksHorizontal(value.translation) else { return }
                dragOffset = CGSize(
                    width: value.translation.width,
                    height: value.translation.height * 0.25
                )
                let crossed = abs(value.translation.width) >= swipeThreshold
                if crossed && !didCrossSwipeThreshold {
                    didCrossSwipeThreshold = true
                    app.haptics.impact(value.translation.width > 0 ? .medium : .rigid)
                } else if !crossed {
                    didCrossSwipeThreshold = false
                }
            }
            .onEnded { value in
                let trackedHorizontally = swipeAxis.axis == .horizontal
                swipeAxis.reset()
                guard trackedHorizontally, !ratingLocked, !isThrowing else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        dragOffset = .zero
                    }
                    didCrossSwipeThreshold = false
                    return
                }
                guard let grade = SwipeAxisLock.grade(
                    translation: value.translation,
                    predictedWidth: value.predictedEndTranslation.width,
                    threshold: swipeThreshold
                ) else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        dragOffset = .zero
                    }
                    didCrossSwipeThreshold = false
                    return
                }
                throwCard(session, grade: grade)
            }
    }

    private func throwCard(_ session: ReviewSession, grade: ReviewGrade) {
        guard !ratingLocked, !isThrowing else { return }
        guard let presentationID = session.currentPresentationID else { return }
        isThrowing = true
        didCrossSwipeThreshold = false
        let direction: CGFloat = grade == .good ? 1 : -1
        withAnimation(.easeOut(duration: 0.28)) {
            dragOffset = CGSize(width: direction * 900, height: dragOffset.height)
        }
        finishThrow = {
            finishThrow = nil
            throwTask?.cancel()
            isThrowing = false
            rate(session, grade: grade, allowUnrevealed: true, expectedPresentationID: presentationID)
            dragOffset = .zero
        }
        throwTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            finishThrow?()
        }
    }

    private func frontContent(
        card: VocabularyCard,
        config: SessionConfig,
        expanded: Bool,
        translationFirst: Bool
    ) -> some View {
        let prompt = translationFirst ? card.translation : card.word
        let example = translationFirst ? card.translatedExample : card.sourceExample
        return VStack(spacing: 8) {
            if !translationFirst, let phonetic = card.phonetic, !phonetic.isEmpty {
                Text(phonetic)
                    .font(AppFont.font(13, .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            Text(prompt)
                .font(AppFont.frontWord())
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.55)
                .lineLimit(4)
                .padding(.horizontal, 20)
            if !translationFirst, let pos = card.partOfSpeech, expanded {
                partOfSpeechChips(pos)
            }
            if let example, !example.isEmpty {
                Text(example)
                    .font(AppFont.font(15, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 26)
                    .padding(.top, 4)
            }
            // Asked from the translation, the sound would give the answer away.
            if !translationFirst { soundButton(card) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityPrompt(prompt: prompt, phonetic: translationFirst ? nil : card.phonetic, example: example))
    }

    private func backContent(
        card: VocabularyCard,
        config: SessionConfig,
        expanded: Bool,
        translationFirst: Bool
    ) -> some View {
        let answer = translationFirst ? card.word : card.translation
        let answerExample = translationFirst ? card.sourceExample : card.translatedExample
        let prompt = translationFirst ? card.translation : card.word
        let promptExample = translationFirst ? card.translatedExample : card.sourceExample
        return VStack(spacing: 10) {
            Text(answer)
                .font(AppFont.backTranslation())
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.55)
                .lineLimit(4)
                .padding(.horizontal, 20)
                .accessibilityFocused($answerFocused)
            if let answerExample, !answerExample.isEmpty {
                Text(answerExample)
                    .font(AppFont.font(15, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 26)
            }
            if translationFirst { soundButton(card) }
            Rectangle()
                .fill(AppColor.divider)
                .frame(height: 1)
                .padding(.horizontal, 36)
                .padding(.vertical, 4)
            Text(prompt)
                .font(AppFont.font(17, .semibold))
                .foregroundStyle(AppColor.textPrimary)
            if !translationFirst, let phonetic = card.phonetic, !phonetic.isEmpty {
                Text(phonetic)
                    .font(AppFont.font(12, .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
            if let promptExample, !promptExample.isEmpty {
                Text(promptExample)
                    .font(AppFont.font(12.5, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 26)
            }
            if !translationFirst { soundButton(card) }
            if expanded, let pos = card.partOfSpeech {
                partOfSpeechChips(pos)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityPrompt(prompt: answer, phonetic: nil, example: answerExample))
    }

    /// Under the example of the word being learned, on both sides of the card.
    @ViewBuilder
    private func soundButton(_ card: VocabularyCard) -> some View {
        if let recording = card.recording {
            CardSoundButton(recording: recording, owner: card.id)
                .padding(.top, 6)
        }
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
        guard new.isVisible, app.preferences.preferences.playsRecordings,
              let session, let card = app.review.currentCard(for: session), let recording = card.recording else { return }
        let id = card.id
        Task { await app.sound.playUnasked(recording, owner: id) }
    }

    private func partOfSpeechChips(_ value: String) -> some View {
        let chips = value.split(separator: " ").flatMap { $0.split(separator: ",") }.map(String.init)
        return HStack(spacing: 6) {
            ForEach(chips, id: \.self) { chip in
                Text(chip)
                    .font(AppFont.font(10, .semibold))
                    .foregroundStyle(AppColor.accentInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppColor.accentSoft, in: Capsule())
            }
        }
    }

    // MARK: Summary / waiting / errors

    private func summaryView(_ session: ReviewSession) -> some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    closeSummary(session)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 12)

            ViewThatFits(in: .vertical) {
                summaryContent(session)
                ScrollView { summaryContent(session) }
            }
            .frame(maxHeight: .infinity)

            undoButton(session)
            if session.singleCardID == nil, app.review.totalReviewed(session) > 0 {
                Button {
                    let words = PracticeScope.words(session.queue().presentations.filter { $0.gradedAt != nil }.map(\.cardID))
                    app.router.afterClosing = { [app] in app.startPractice(words) }
                    onClose()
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
                    app.router.afterClosing = { [app] in app.startReview(scopeID: session.stackID) }
                    onClose()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .accessibilityIdentifier("review.continue")
            }
            PrimaryActionButton(title: "Done", systemImage: "checkmark") {
                closeSummary(session)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .accessibilityIdentifier("review.done")
        }
        .fullScreenCover(item: $openedMistake, onDismiss: { loadMissed(session) }) { target in
            CardEditorView(target: target, offersReview: false)
                .showsToasts(at: .top)
                .environment(app)
        }
        .task {
            loadMissed(session)
            guard session.singleCardID == nil else { return }
            leftToday = await app.library.computeDueCount(
                scopeID: session.stackID,
                rules: app.preferences.preferences.rules,
                now: app.maintenance.clock.now,
                calendar: app.maintenance.calendar
            )
        }
    }

    private func summaryContent(_ session: ReviewSession) -> some View {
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

            HStack(spacing: 10) {
                StatCard(count: app.review.totalReviewed(session), label: "Reviewed")
                    .accessibilityIdentifier("review.summary.reviewed")
                StatCard(count: session.goodCount, label: "Good")
                    .accessibilityIdentifier("review.summary.good")
                StatCard(count: session.againCount, label: "Again")
                    .accessibilityIdentifier("review.summary.again")
            }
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

    private func loadMissed(_ session: ReviewSession) {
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

    private func closeSummary(_ session: ReviewSession) {
        onClose()
        app.reviewSummaryDidClose(session)
    }

    private func waitingView(_ session: ReviewSession, config: SessionConfig) -> some View {
        let next = session.queue().nextRetryAt ?? Date()
        return VStack(spacing: 0) {
            topBar(session)
            Spacer()
            TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { context in
                VStack(spacing: 14) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(AppColor.accentStrong)
                    Text("Almost ready")
                        .font(AppFont.screenTitle())
                        .foregroundStyle(AppColor.textPrimary)
                    Text(countdownText(next.timeIntervalSince(context.date)))
                        .font(AppFont.font(34, .semibold))
                        .foregroundStyle(AppColor.accentStrong)
                        .monospacedDigit()
                        .accessibilityLabel("Next review in \(countdownText(next.timeIntervalSince(context.date)))")
                    Text("This pause is on purpose. Right after an answer the word is still fresh in your memory. Take a short break: recalling it after a pause works better.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .onChange(of: context.date) { _, date in
                    if date >= next {
                        if app.review.advanceIfPossible(session) {
                            refresh(session)
                        }
                    }
                }
            }
            Spacer()
            VStack(spacing: 8) {
                PrimaryActionButton(title: "End session", isEnabled: true) {
                    end(session)
                }
                .accessibilityIdentifier("review.waiting.end")
                Text("You can finish now. Ratings already saved are kept.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }

    private func missingCardView(_ session: ReviewSession) -> some View {
        VStack(spacing: 0) {
            topBar(session)
            Spacer()
            EmptyStateView(
                title: "This card is no longer available",
                message: "It was deleted or moved while the session was open.",
                actionTitle: "End session",
                action: { end(session) }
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

    private func flip(_ session: ReviewSession) {
        guard !ratingLocked, !isThrowing else { return }
        guard session.status == .active, session.currentPresentationID != nil else { return }
        app.haptics.impact(.light, intensity: 0.7)
        let target = !session.showingBack
        withAnimation(.easeInOut(duration: 0.46)) {
            _ = app.review.setShowingBack(session, showing: target)
        }
        now = Date()
        if target {
            answerFocused = true
            UIAccessibility.post(notification: .announcement, argument: app.localized("Answer shown"))
        } else {
            UIAccessibility.post(notification: .announcement, argument: app.localized("Question shown"))
        }
    }

    private func rate(_ session: ReviewSession, grade: ReviewGrade, allowUnrevealed: Bool = false, expectedPresentationID: UUID? = nil) {
        guard !ratingLocked, !isThrowing else { return }
        ratingLocked = true
        let result = app.review.grade(session, grade: grade, allowUnrevealed: allowUnrevealed, expectedPresentationID: expectedPresentationID)
        switch result {
        case .advanced:
            card = app.review.currentCard(for: session)
            now = Date()
            UIAccessibility.post(notification: .announcement, argument: app.localized(grade == .good ? "Good saved" : "Again saved"))
        case .completed:
            card = nil
            app.haptics.success()
            UIAccessibility.post(notification: .announcement, argument: app.localized("Session complete"))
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
        ratingLocked = false
    }

    private func undo(_ session: ReviewSession) {
        guard !ratingLocked, !isThrowing else { return }
        guard app.review.undoLastAnswer(in: session) else {
            app.router.showToast("The session could not be updated.")
            return
        }
        app.haptics.impact(.light)
        refresh(session)
        UIAccessibility.post(notification: .announcement, argument: app.localized("Answer undone"))
    }

    private func end(_ session: ReviewSession) {
        if !app.review.endSession(session) { app.router.showToast("The session could not be updated.") }
    }

    private func refresh(_ session: ReviewSession) {
        card = app.review.currentCard(for: session)
        now = Date()
    }

    private func promptText(card: VocabularyCard, config: SessionConfig, translationFirst: Bool) -> String {
        translationFirst ? card.translation : card.word
    }

    private func accessibilityPrompt(prompt: String, phonetic: String?, example: String?) -> String {
        var parts = [prompt]
        if let phonetic, !phonetic.isEmpty { parts.append(phonetic) }
        if let example, !example.isEmpty { parts.append(example) }
        return parts.joined(separator: ", ")
    }

    private func frontAccessibilityLabel(
        card: VocabularyCard,
        config: SessionConfig,
        translationFirst: Bool
    ) -> String {
        let prompt = translationFirst ? card.translation : card.word
        let example = translationFirst ? card.translatedExample : card.sourceExample
        return accessibilityPrompt(
            prompt: prompt,
            phonetic: translationFirst ? nil : card.phonetic,
            example: example
        )
    }

    private func backAccessibilityLabel(
        card: VocabularyCard,
        config: SessionConfig,
        translationFirst: Bool
    ) -> String {
        let answer = translationFirst ? card.word : card.translation
        let answerExample = translationFirst ? card.sourceExample : card.translatedExample
        let prompt = translationFirst ? card.translation : card.word
        let promptExample = translationFirst ? card.translatedExample : card.sourceExample
        let primary = accessibilityPrompt(prompt: answer, phonetic: nil, example: answerExample)
        let secondary = accessibilityPrompt(prompt: prompt, phonetic: nil, example: promptExample)
        return "\(primary), \(secondary)"
    }

    private func countdownText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func elapsedText(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
