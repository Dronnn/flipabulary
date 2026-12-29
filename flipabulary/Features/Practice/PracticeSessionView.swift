import SwiftUI

/// The questions of a practice, one after another, and its end.
struct PracticeSessionView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    /// A single question inside the onboarding: no header, no end screen.
    let isDemo: Bool
    let onClose: () -> Void
    @State private var run: PracticeRun
    @State private var feedback: PracticeFeedback?
    @State private var advanceTask: Task<Void, Never>?
    /// Waits for the purchase.
    @State private var lockedRun: PracticeRun?
    @State private var isStarting = false
    @State private var asksToStop = false
    /// The question behind "Stop here?" is done and moves on when the learner stays.
    @State private var waitsToGoOn = false
    /// The app is not in use: an answer stays on the screen.
    @State private var isAway = false
    /// The dictionary lies over the question.
    @State private var isCovered = false
    @State private var unlockedRun: PracticeRun?

    init(run: PracticeRun, isDemo: Bool = false, onClose: @escaping () -> Void) {
        self.isDemo = isDemo
        _run = State(initialValue: run)
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            AppColor.page.ignoresSafeArea()
            if let question = run.current {
                VStack(spacing: 0) {
                    if isDemo { task(question).padding(.bottom, 8) } else { header(question) }
                    answerArea(question)
                        .id(question.id)
                }
                .frame(maxWidth: 560)
            } else if !isDemo {
                PracticeSummaryView(run: run, onAgain: again, onClose: onClose)
            }
        }
        .onChange(of: run.current?.id) { _, _ in
            advanceTask?.cancel()
            feedback = nil
            waitsToGoOn = false
        }
        .onChange(of: run.isFinished, initial: true) { _, isFinished in
            // Nothing was answered: nothing to sum up.
            if isFinished, isDemo || run.summary.words == 0 { onClose() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !asksToStop, !isCovered { run.resume() } else { run.pause() }
            isAway = phase != .active
            // The time to look at the answer begins anew.
            guard !isAway, !asksToStop, waitsToGoOn else { return }
            waitsToGoOn = false
            advance()
        }
        .fullScreenCover(item: $lockedRun, onDismiss: {
            guard let next = unlockedRun else { return }
            unlockedRun = nil
            Task { if await app.services.practiceAccess.canStart() { show(next) } }
        }) { next in
            PracticePurchaseView(startsPractice: true) { unlockedRun = next }
                .environment(app)
        }
        .alert("Stop here?", isPresented: $asksToStop) {
            if run.queue.hasNextMode {
                Button("Skip this mode") { withAnimation(.easeInOut(duration: 0.2)) { run.skipMode() } }
            }
            Button("End Cram", role: .destructive) { run.finish() }
            Button("Continue", role: .cancel) {}
        } message: {
            Text("Your answers are kept.")
        }
        .onChange(of: asksToStop) { _, asks in
            if asks { return run.pause() }
            run.resume()
            if waitsToGoOn { run.next() }
        }
        .onDisappear {
            advanceTask?.cancel()
            run.finish()
        }
    }

    // MARK: Header

    private func header(_ question: PracticeQuestion) -> some View {
        let total = run.total
        return VStack(spacing: 10) {
            ZStack {
                HStack {
                    CircleIconButton(systemName: "xmark", accessibilityLabel: "Close") {
                        asksToStop = true
                    }
                    .accessibilityIdentifier("practice.close")
                    Spacer()
                    PracticeModeRing(modes: PracticeMode.allCases.filter(run.modes.contains), current: question.mode)
                        .frame(width: 44, height: 44)
                }
                VStack(spacing: 1) {
                    Group {
                        if question.repeatNumber > 0 {
                            Text("Repeat")
                        } else {
                            Text("\(run.position) of \(total)")
                        }
                    }
                    .font(AppFont.font(12, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
                    Text(LocalizedStringKey(question.mode.title))
                        .font(AppFont.font(15, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 52)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("practice.position")
            }
            ProgressLine(value: .ratio(run.answered, of: total), height: 4)
                .accessibilityHidden(true)
            task(question)
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private func task(_ question: PracticeQuestion) -> some View {
        Text(LocalizedStringKey(question.mode.task(question.side)))
            .font(AppFont.font(14, .medium))
            .foregroundStyle(AppColor.textSecondary)
            .multilineTextAlignment(.center)
    }

    // MARK: Question

    @ViewBuilder
    private func answerArea(_ question: PracticeQuestion) -> some View {
        if question.mode == .pairs {
            PracticePairsView(run: run, question: question, onError: showError) { advance() }
        } else if let word = question.wordIDs.first.flatMap(run.pool.word) {
            switch question.mode {
            case .letters, .mixedLetters:
                PracticeLettersView(
                    word: word, isMixed: question.mode == .mixedLetters, letters: run.letters,
                    feedback: feedback, submit: submit(to: question.id)
                ) { panel }
            case .missingLetters:
                if let letters = run.missingLetters {
                    PracticeMissingLettersView(
                        word: word,
                        letters: letters,
                        others: run.pool.otherAnswers(than: word, side: .word),
                        feedback: feedback,
                        submit: submit(to: question.id)
                    ) { panel }
                }
            case .sentence:
                if let sentence = run.sentence {
                    PracticeSentenceView(word: word, sentence: sentence, feedback: feedback, submit: submit(to: question.id)) { panel }
                }
            case .trueFalse:
                if let statement = run.choices.first {
                    PracticeTrueFalseView(word: word, statement: statement, feedback: feedback, submit: submit(to: question.id)) { panel }
                }
            case .typing:
                PracticeTypingView(
                    word: word,
                    side: question.side,
                    accepted: run.pool.rightAnswers(for: word, side: question.side),
                    others: run.pool.otherAnswers(than: word, side: question.side),
                    feedback: feedback,
                    submit: submit(to: question.id)
                ) { panel }
            default:
                PracticeChoiceView(mode: question.mode, word: word, choices: run.choices, feedback: feedback, submit: submit(to: question.id)) { panel }
            }
        }
    }

    @ViewBuilder
    private var panel: some View {
        if let feedback {
            PracticeFeedbackPanel(feedback: feedback, countAsRight: canCountAsRight ? { countAsRight() } : nil) {
                withAnimation(.easeInOut(duration: 0.2)) { run.next() }
            } covered: { isCovered in
                self.isCovered = isCovered
                guard isCovered else { return run.resume() }
                run.pause()
                // Who reads the entry goes on by hand.
                advanceTask?.cancel()
            }
        }
    }

    private var canCountAsRight: Bool {
        feedback?.result == .wrong && feedback?.given != nil && run.current?.mode == .typing
    }

    /// Bound to its question: a late tap on the one before must not answer the next.
    private func submit(to questionID: UUID) -> PracticeSubmit {
        { result, given, match in
            guard run.current?.id == questionID else { return }
            submit(result, given: given, match: match)
        }
    }

    private func submit(_ result: PracticeResult, given: String?, match: String?) {
        guard feedback == nil, let question = run.current, let id = question.wordIDs.first, let word = run.pool.word(id) else { return }
        switch run.record(result, for: id, in: question.id) {
        case .saved:
            withAnimation(.easeOut(duration: 0.2)) {
                feedback = PracticeFeedback(
                    result: result, word: word, given: given, match: match,
                    sentence: run.sentence?.answer.joined(separator: " "),
                    isRepeat: question.repeatNumber > 0
                )
            }
            result.countsAsRight ? app.haptics.success() : app.haptics.error()
            // A typo has to be seen first.
            if result == .right || result == .helped { advance() }
        case .ignored: break
        case .failure(let message): showError(message)
        }
    }

    private func countAsRight() {
        guard let id = run.current?.wordIDs.first else { return }
        switch run.countAsRight(id) {
        case .saved:
            app.haptics.success()
            feedback?.result = .helped
            advance()
        case .ignored: break
        case .failure(let message): showError(message)
        }
    }

    /// With VoiceOver, or when it is switched off in the settings, only the learner goes on.
    private func advance() {
        advanceTask?.cancel()
        let question = run.current?.id
        advanceTask = Task {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard app.preferences.preferences.practiceGoesOn, !UIAccessibility.isVoiceOverRunning, run.current?.id == question else { return }
            guard !asksToStop, !isAway else { return waitsToGoOn = true }
            withAnimation(.easeInOut(duration: 0.2)) { run.next() }
        }
    }

    private func showError(_ message: String) {
        app.haptics.error()
        app.router.showToast(L10n.format("The answer could not be saved. Try again. %@", message))
    }

    private func again(_ next: PracticeRun?) {
        // Its words were deleted meanwhile: the result stays.
        guard let next else { return app.router.showToast("These words cannot be asked now. Choose other words or modes.") }
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            // Neither the question whether it is paid for nor the time in the purchase window is practice.
            next.pause()
            if await app.services.practiceAccess.canStart() { return show(next) }
            lockedRun = next
        }
    }

    private func show(_ next: PracticeRun) {
        feedback = nil
        run = next
        next.resume()
    }
}
