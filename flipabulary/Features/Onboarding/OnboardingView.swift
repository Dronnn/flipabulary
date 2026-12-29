import SwiftUI

/// Up to eleven steps, most with something to do. Nothing here touches the library before the last one.
struct OnboardingView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var goesBack = false
    @State private var isKeyboardUp = false
    @State private var cards = OnboardingLearningDemo()
    @State private var practice: OnboardingPractice?
    /// Set when the learner chooses another time.
    @State private var chosenTime: Date?
    @State private var isAsking = false
    @State private var problem: String?
    @State private var showsWidgetHelp = false
    @State private var wasLockScreenUsed = false
    @State private var prefersOwnAI = false

    private var store: OnboardingStore { app.onboarding }
    private var sets: TopicSets { app.services.topicSets }
    private var usesOwnAI: Bool { prefersOwnAI || !sets.isOffered }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                step(store.step)
                    .id(store.step)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .move(edge: goesBack ? .leading : .trailing),
                        removal: .move(edge: goesBack ? .trailing : .leading)
                    ))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(pageSwipe)
            footer
        }
        .background(AppColor.page.ignoresSafeArea())
        .interactiveDismissDisabled()
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isKeyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isKeyboardUp = false }
        .onChange(of: sets.isOffered, initial: true) { store.offer(sets: sets.isOffered, ownAI: sets.showsOwnAI) }
        .onChange(of: sets.showsOwnAI) { store.offer(sets: sets.isOffered, ownAI: sets.showsOwnAI) }
        .onChange(of: store.step, initial: true) { _, step in
            problem = nil
            guard step == .practice else { return }
            if practice?.language != OnboardingSample.interfaceLanguage {
                practice = OnboardingPractice(tried: practice?.tried ?? [])
            } else if let practice, practice.run?.isFinished != false {
                // Leaving the step has ended the exercise.
                practice.select(practice.mode)
            }
        }
    }

    // MARK: Going on

    private func go(back: Bool = false) {
        app.haptics.selection()
        // A running recording belongs to the word still in the fields.
        app.sound.stop()
        goesBack = back
        withAnimation(.easeInOut(duration: 0.28)) {
            if back { store.goBack() } else { store.advance() }
        }
    }

    /// Drags of the parts inside win: the card, the words of a widget. Among the letters of the exercises a drag
    /// that misses must not turn the page.
    private var pageSwipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                guard store.step != .practice, abs(value.translation.width) > 70,
                      abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                let isBack = value.translation.width > 0
                guard isBack ? store.step != .welcome : !store.isLastStep else { return }
                go(back: isBack)
            }
    }

    // MARK: Frame

    private var dots: some View {
        // Eleven have to fit between the arrow and "Skip".
        let size: CGFloat = store.stepCount > 9 ? 6 : 8
        return HStack(spacing: size) {
            ForEach(store.steps, id: \.rawValue) { step in
                Capsule()
                    .fill(step == store.step ? AppColor.accentStrong : step.rawValue < store.step.rawValue ? AppColor.accent : AppColor.divider)
                    .frame(width: step == store.step ? size * 2.75 : size, height: size)
            }
        }
        .frame(height: 44)
        .contentShape(.accessibility, Rectangle())
        .accessibilityElement()
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(Text("Step \(store.stepNumber) of \(store.stepCount)"))
        .accessibilityIdentifier("onboarding.steps")
    }

    private var topBar: some View {
        // With large type "Skip" would lie on the dots, so everything stands in one row.
        let isRow = dynamicTypeSize > .xLarge
        return ZStack {
            // Left of the middle: "Skip" is wider than the arrow.
            if !isRow { dots.offset(x: -20) }
            HStack {
                if store.step != .welcome {
                    CircleIconButton(systemName: "chevron.left", accessibilityLabel: "Back") { go(back: true) }
                        .accessibilityIdentifier("onboarding.back")
                }
                if isRow {
                    Spacer(minLength: 0)
                    dots
                }
                Spacer(minLength: 0)
                if !store.isLastStep {
                    Button {
                        app.haptics.selection()
                        app.sound.stop()
                        goesBack = false
                        withAnimation(.easeInOut(duration: 0.28)) { store.skip() }
                    } label: {
                        Text("Skip")
                            .font(AppFont.font(15, .semibold, upTo: 22))
                            .foregroundStyle(AppColor.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(AppColor.surface, in: Capsule())
                            .overlay(Capsule().stroke(AppColor.divider, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("onboarding.skip")
                }
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func step(_ step: OnboardingStep) -> some View {
        switch step {
        case .welcome:
            OnboardingPage(title: "Welcome", text: "Choose the language of the app. You can change it later in Settings.") {
                OnboardingWelcomeStep()
            }
        case .start:
            OnboardingStartStep(
                topic: { leave(.topicSet) },
                ownWords: {
                    store.startOwnWords()
                    go()
                },
                importList: { leave(.importList) }
            )
        case .words:
            OnboardingPage(title: "Your words", text: "Type a word and its translation. If you already have it, you will be told.", hidesText: isKeyboardUp) {
                OnboardingWordsStep()
            }
        case .importing:
            OnboardingPage(
                title: "Have words already? Import them",
                text: "No need to type them one by one. You can do it later too: “...”, “Import & Export”."
            ) {
                OnboardingImportStep { leave(.importList) }
            }
        case .ai:
            OnboardingPage(
                title: "An AI makes the stack",
                text: usesOwnAI
                    ? "The request is always in the settings: “A stack from your own AI”."
                    : "Name a topic or start a card, it does the rest. You check the words."
            ) {
                OnboardingAIStep(usesOwnAI: Binding { usesOwnAI } set: { prefersOwnAI = $0 }) { leave(.topicSet) }
            }
        case .cards:
            OnboardingPage(
                title: "Cards",
                text: cards.lastGrade == nil
                    ? "Turn the card over and drag it to the left or to the right."
                    : "The pause is on purpose: a word you had to recall stays for long."
            ) {
                OnboardingCardsStep(demo: $cards)
            }
        case .widgets:
            OnboardingPage(
                title: "Stacks and widgets",
                text: showsWidgetHelp
                    ? "A widget is added to the Home Screen in two steps."
                    : "Choose a widget and drag its words into the order you want."
            ) {
                OnboardingWidgetsStep(showsHelp: $showsWidgetHelp)
            }
        case .lockScreen:
            OnboardingPage(title: "Words on the Lock Screen", text: "Look at your phone and recall a word. There is no need to open the app.") {
                OnboardingLockScreenStep(wasUsed: $wasLockScreenUsed)
            }
        case .practice:
            if let practice {
                OnboardingPracticeStep(practice: practice, isKeyboardUp: isKeyboardUp)
            }
        case .progress:
            OnboardingPage(title: "Reminders and progress", text: "Choose a time. A reminder comes only when words are waiting.") {
                OnboardingProgressStep(time: reminderTime, isOn: app.reminders.isEnabled)
            }
        case .ready:
            OnboardingPage(title: "You're ready", text: "Choose where to start. Everything can be changed later.") {
                OnboardingReadyStep(words: store.ownWords, keepsWords: Bindable(store).keepsWords) { leave($0) }
            }
        }
    }

    // MARK: Buttons

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: 10) {
            if let problem {
                InlineMessage(text: problem).accessibilityIdentifier("onboarding.problem")
            }
            switch store.step {
            case .progress where !app.reminders.isEnabled:
                HStack(spacing: 14) {
                    SecondaryActionButton(title: "Later") { go() }
                        .accessibilityIdentifier("onboarding.next")
                    PrimaryActionButton(title: "Turn on", isWorking: isAsking, action: turnOnReminders)
                        .accessibilityIdentifier("onboarding.reminders")
                }
            case .start:
                TextLinkButton(title: "See the app with examples") { go() }
                    .accessibilityIdentifier("onboarding.next")
            case .ready:
                PrimaryActionButton(title: savesWords ? "Start learning" : "Add my first word") {
                    leave(savesWords ? .look : .addWord)
                }
                .accessibilityIdentifier("onboarding.start")
            case _ where isQuiet:
                SecondaryActionButton(title: "Continue") { go() }
                    .accessibilityIdentifier("onboarding.next")
            default:
                PrimaryActionButton(title: "Continue") { go() }
                    .accessibilityIdentifier("onboarding.next")
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    /// The exercise of the step has its own main button. Until it was used, going on must not look like it.
    private var isQuiet: Bool {
        switch store.step {
        case .words: store.words.isEmpty
        case .cards: cards.lastGrade == nil
        case .lockScreen: !wasLockScreenUsed
        case .practice: practice?.tried.isEmpty ?? false
        default: false
        }
    }

    private var reminderTime: Binding<Date> {
        Binding { chosenTime ?? app.preferences.preferences.reminders.allTimes[0].date } set: { chosenTime = $0 }
    }

    private func turnOnReminders() {
        guard !isAsking else { return }
        isAsking = true
        problem = nil
        if let chosenTime {
            let first = app.preferences.preferences.reminders.allTimes[0]
            app.preferences.preferences.reminders.setTime(first.id, to: chosenTime)
        }
        Task {
            await app.reminders.setEnabled(true)
            isAsking = false
            guard store.step == .progress else { return }
            if app.reminders.isEnabled {
                go()
            } else {
                problem = "Notifications are not allowed for Flipabulary. You can allow them later in Settings."
            }
        }
    }

    private var savesWords: Bool { store.keepsWords && !store.ownWords.isEmpty }

    private func leave(_ exit: OnboardingExit) {
        app.haptics.selection()
        store.keepTyped()
        if savesWords {
            let stackID = app.library.defaultStack()?.id
            for word in store.ownWords {
                var draft = word.draft
                draft.stackID = stackID
                switch app.library.saveCard(draft: draft, existing: nil) {
                case .success: continue
                case .failure(.duplicate):
                    // The word is there already; its card gets the voice if it has none.
                    if let recording = word.recording, let card = app.library.duplicateInLibrary(of: draft), card.recording == nil {
                        var draft = CardDraft(card: card)
                        draft.recording = recording
                        if case .failure = app.library.saveCard(draft: draft, existing: card) { return couldNotSave() }
                    }
                case .failure: return couldNotSave()
                }
            }
        }
        store.complete(exit)
    }

    /// The words stay here; the ones already saved are found as duplicates next time.
    private func couldNotSave() {
        app.haptics.error()
        problem = "The word could not be saved. Try again."
    }
}

// MARK: - Shared parts

/// The exercise on top, title and text right over the buttons. Everything scrolls when there is no room.
struct OnboardingPage<Content: View>: View {
    let title: String
    let text: String
    var hidesText = false
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    content
                    Spacer(minLength: 14)
                    if !hidesText { OnboardingText(title: title, text: text) }
                }
                .environment(\.onboardingHeight, proxy.size.height)
                .frame(maxWidth: 520)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

struct OnboardingText: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 6) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(24, .bold, relativeTo: .title))
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding.title")
            Text(LocalizedStringKey(text))
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

/// A section label with a hint at the other end.
struct OnboardingCaption: View {
    let title: String
    var hint: String?
    /// Shown as it is, not looked up.
    var note: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                label
                Spacer(minLength: 12)
                end
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                end
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var label: some View {
        Text(LocalizedStringKey(title)).sectionLabelStyle()
    }

    @ViewBuilder
    private var end: some View {
        if let text = note ?? hint.map(L10n.inLine) {
            Text(verbatim: text)
                .font(AppFont.font(11.5, .medium))
                .foregroundStyle(AppColor.textSecondary)
        }
    }
}

extension EnvironmentValues {
    /// The height of the page between the top bar and the buttons.
    @Entry var onboardingHeight: CGFloat = 0
}

struct OnboardingIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(AppColor.accentInk)
            .frame(width: 40, height: 40)
            .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }
}
