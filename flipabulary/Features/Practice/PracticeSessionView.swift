import SwiftUI

/// What the learner sees after an answer.
struct PracticeFeedback: Equatable {
    var result: PracticeResult
    let word: PracticeWord
    /// What was answered, when it was wrong or almost right.
    var given: String?
    /// The text the typed answer was closest to.
    var match: String?
    /// The whole sentence, when it was asked.
    var sentence: String?
    var isRepeat = false
}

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
            if phase == .active, !asksToStop { run.resume() } else { run.pause() }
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
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppColor.divider)
                    Capsule()
                        .fill(AppColor.accent)
                        .frame(width: proxy.size.width * Double(run.answered) / Double(max(1, total)))
                }
            }
            .frame(height: 4)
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
                    PracticeMissingLettersView(word: word, letters: letters, feedback: feedback, submit: submit(to: question.id)) { panel }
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

    /// With VoiceOver only the learner goes on.
    private func advance() {
        advanceTask?.cancel()
        let question = run.current?.id
        advanceTask = Task {
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            guard !UIAccessibility.isVoiceOverRunning, run.current?.id == question else { return }
            guard !asksToStop else { return waitsToGoOn = true }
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
            if await app.services.practiceAccess.canStart() { return show(next) }
            // The time in the purchase window is no practice.
            next.pause()
            lockedRun = next
        }
    }

    private func show(_ next: PracticeRun) {
        feedback = nil
        run = next
        next.resume()
    }
}

// MARK: - Shared parts

extension PracticeWord {
    /// In brackets, as in a dictionary.
    var shownPhonetic: String? {
        phonetic.map { "[" + $0.trimmingCharacters(in: CharacterSet(charactersIn: "[]/ ")) + "]" }
    }

    /// Letters stand in the direction of the word, whatever the language of the app.
    var direction: LayoutDirection {
        let language = wordLanguage.map(Locale.Language.init(identifier:))
        let isRightToLeft = language?.characterDirection == .rightToLeft
            || word.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) }
        return isRightToLeft ? .rightToLeft : .leftToRight
    }
}

/// A small line over a part of the question.
struct PracticeCaption: View {
    let title: String
    var value = ""

    var body: some View {
        HStack {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(12.5, .semibold))
            Spacer()
            Text(verbatim: value)
                .font(AppFont.font(11.5, .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(AppColor.textSecondary)
    }
}

extension EnvironmentValues {
    /// The exercise shares the screen with something else, as in the onboarding.
    @Entry var isPracticeCompact = false
    /// The question is higher than the screen.
    @Entry fileprivate var practiceScrolls = false
}

/// A tile follows the finger at once. Where the question scrolls it takes a short hold, so that a swipe still scrolls.
struct TileGesture<Drag: Gesture>: ViewModifier {
    @Environment(\.practiceScrolls) private var scrolls
    /// Takes a touch without movement as a tap.
    let drag: Drag
    let tap: () -> Void

    func body(content: Content) -> some View {
        content
            .gesture(drag, isEnabled: !scrolls)
            .gesture(TapGesture().onEnded(tap), isEnabled: scrolls)
            .gesture(LongPressGesture(minimumDuration: 0.2).sequenced(before: drag), isEnabled: scrolls)
    }
}

/// The question as a card: its text, a label when it is not clear which side it is, the phonetic of the word.
struct PracticePrompt: View {
    let word: PracticeWord
    let side: PracticeSide
    /// Off where the question alone says what is shown.
    var showsLabel = true
    var isAnswered = false
    @Environment(\.isPracticeCompact) private var isCompact

    private var size: CGFloat { isCompact || showsLabel ? 28 : isAnswered ? 30 : 36 }

    var body: some View {
        VStack(spacing: isCompact ? 2 : 6) {
            if showsLabel {
                Text(LocalizedStringKey(side == .word ? "Word" : "Translation"))
                    .sectionLabelStyle()
            }
            Text(verbatim: word.text(side))
                .font(AppFont.font(size, size > 30 ? .semibold : .bold, relativeTo: .title))
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
            if side == .word, let phonetic = word.shownPhonetic {
                Text(verbatim: phonetic)
                    .font(AppFont.font(15, .regular))
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, isCompact ? 8 : isAnswered ? 14 : showsLabel ? 18 : 22)
        .frame(maxWidth: .infinity)
        .raisedSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("practice.prompt")
    }
}

/// Scrolls when there is no room, otherwise fills the height; the buttons stay at the bottom.
struct PracticeLayout<Content: View, Bottom: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var bottom: Bottom
    @State private var height: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .frame(minHeight: proxy.size.height, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .environment(\.practiceScrolls, height > proxy.size.height + 1)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.never)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
    }
}

struct PracticeSoftButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(15, .semibold))
                .foregroundStyle(AppColor.accentInk)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Right or wrong, the full pair, what was answered.
struct PracticeFeedbackPanel: View {
    let feedback: PracticeFeedback
    let countAsRight: (() -> Void)?
    let next: () -> Void
    @AccessibilityFocusState private var isFocused: Bool

    private var isRight: Bool { feedback.result.countsAsRight }
    private var color: Color { isRight ? AppColor.success : AppColor.danger }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Long texts in large type scroll; the buttons stay on the screen.
            ViewThatFits(in: .vertical) {
                verdict
                ScrollView { verdict }
            }
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)
            if let countAsRight {
                SecondaryActionButton(title: "Count as right", action: countAsRight)
                    .accessibilityIdentifier("practice.countAsRight")
            }
            PrimaryActionButton(title: "Next", action: next)
                .accessibilityIdentifier("practice.continue")
        }
        .padding(20)
        .overlay(alignment: .top) {
            Capsule()
                .fill(AppColor.divider)
                .frame(width: 36, height: 4)
                .padding(.top, 8)
                .accessibilityHidden(true)
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(AppColor.surface)
                .stroke(AppColor.divider, lineWidth: 1)
                .shadow(color: AppColor.shadow.opacity(0.12), radius: 14, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task { isFocused = true }
    }

    private var verdict: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 25))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.font(16, .bold))
                        .foregroundStyle(color)
                    Spacer(minLength: 8)
                    if let note {
                        Text(LocalizedStringKey(note))
                            .font(AppFont.font(11.5, .semibold))
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
                if let sentence = feedback.sentence {
                    Text(verbatim: sentence)
                        .font(AppFont.font(16, .semibold))
                        .foregroundStyle(isRight ? AppColor.textPrimary : AppColor.success)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(verbatim: pair)
                    .font(AppFont.font(14, isRight ? .medium : .semibold))
                    .foregroundStyle(isRight || feedback.sentence != nil ? AppColor.textPrimary : AppColor.success)
                    .fixedSize(horizontal: false, vertical: true)
                if feedback.result == .almost, let given = feedback.given, let match = feedback.match {
                    Rectangle()
                        .fill(AppColor.success.opacity(0.4))
                        .frame(height: 1)
                        .padding(.vertical, 5)
                    PracticeDifference(given: given, match: match)
                } else if feedback.result == .wrong, let given = feedback.given {
                    Text("Your answer: \(given)")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityFocused($isFocused)
        .accessibilityIdentifier("practice.feedback")
    }

    private var title: String {
        switch feedback.result {
        case .right, .helped: "Right!"
        case .almost: "Almost right"
        case .wrong: "Wrong"
        }
    }

    private var note: String? {
        switch feedback.result {
        case .right: feedback.isRepeat ? nil : "First try"
        case .almost, .helped: "Counted"
        case .wrong: "Comes back until it is right"
        }
    }

    private var pair: String {
        [feedback.word.word, feedback.word.shownPhonetic, "—", feedback.word.translation].compactMap { $0 }.joined(separator: " ")
    }
}

/// Both texts letter by letter in columns: what is missing leaves a gap, what is right instead is marked.
private struct PracticeDifference: View {
    typealias Column = (given: Character?, match: Character?, differs: Bool)

    let given: String
    let match: String
    private var marks: (typed: Set<Int>, saved: Set<Int>) { AnswerCheck.differences(typed: given, saved: match) }
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 24

    /// Letters that join or run from right to left would fall apart in tiles, and a long text would fill the screen.
    private var fitsTiles: Bool {
        max(given.count, match.count) <= 24 && !(given + match).unicodeScalars.contains {
            (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value)
        }
    }

    private var columns: [Column] {
        let marks = marks
        let given = Array(given), match = Array(match)
        var result: [Column] = []
        var i = 0, j = 0
        while i < given.count || j < match.count {
            let isExtra = marks.typed.contains(i), isMissing = marks.saved.contains(j)
            switch (isExtra, isMissing) {
            case (true, false): result.append((given[i], nil, true)); i += 1
            case (false, true): result.append((nil, match[j], true)); j += 1
            default:
                result.append((i < given.count ? given[i] : nil, j < match.count ? match[j] : nil, isExtra))
                i += 1
                j += 1
            }
        }
        return result
    }

    var body: some View {
        Group {
            if fitsTiles { tiles } else { lines }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text("You")): \(given). \(L10n.text("Right")): \(match)"))
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 6) {
            line("You", given, marks.typed, color: AppColor.danger)
            line("Right", match, marks.saved, color: AppColor.accentStrong)
        }
    }

    private func line(_ title: String, _ text: String, _ marked: Set<Int>, color: Color) -> some View {
        var letters = AttributedString()
        for (offset, letter) in text.enumerated() {
            var part = AttributedString(String(letter))
            if marked.contains(offset) {
                part.foregroundColor = color
                part.underlineStyle = .single
            }
            letters += part
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            label(title)
            Text(letters)
                .font(AppFont.font(16, .semibold))
                .foregroundStyle(AppColor.textPrimary)
        }
    }

    private var tiles: some View {
        let columns = columns
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                label("You")
                label("Right")
            }
            // A long text goes on in the next line, both rows together.
            FlowLayout(spacing: 2, lineSpacing: 8) {
                ForEach(columns.indices, id: \.self) { index in
                    let column = columns[index]
                    let differs = column.differs
                    VStack(spacing: 8) {
                        tile(column.given, fill: differs ? AppColor.accentSoft : AppColor.surface, ink: differs ? AppColor.accentInk : AppColor.textPrimary, isMarked: differs)
                        tile(column.match, fill: differs ? AppColor.accentStrong : AppColor.surface, ink: differs ? AppColor.onAccent : AppColor.textPrimary, isMarked: differs)
                    }
                }
            }
        }
    }

    private func label(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(AppFont.font(10.5, .semibold))
            .foregroundStyle(AppColor.textSecondary)
            .frame(minWidth: 36, minHeight: height, alignment: .leading)
    }

    private func tile(_ letter: Character?, fill: Color, ink: Color, isMarked: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Text(verbatim: letter.map(String.init) ?? "_")
            .font(AppFont.font(13.5, .bold))
            .foregroundStyle(letter == nil ? AppColor.accentInk : ink)
            .frame(width: width, height: height)
            .background(letter == nil ? AppColor.accentSoft : fill, in: shape)
            .overlay(shape.stroke(isMarked ? AppColor.accent : AppColor.divider, style: StrokeStyle(lineWidth: isMarked ? 1.5 : 1, dash: letter == nil ? [3, 2] : [])))
    }
}
