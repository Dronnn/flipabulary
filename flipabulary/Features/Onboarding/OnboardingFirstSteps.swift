import SwiftUI

// MARK: - 1 Welcome

struct OnboardingWelcomeStep: View {
    @Environment(AppEnvironment.self) private var app
    @State private var showsAll = false

    private var selected: AppLanguage { OnboardingSample.interfaceLanguage }

    /// The languages of the device, English, and others up to three.
    private static let likely: [AppLanguage] = {
        let wanted = Locale.preferredLanguages.compactMap(AppLanguage.matching) + [.english, .german, .spanish]
        return wanted.reduce(into: []) { if !$0.contains($1), $0.count < 3 { $0.append($1) } }
    }()

    private var languages: [AppLanguage] {
        if showsAll { return Self.likely + AppLanguage.allCases.filter { !$0.isSystem && !Self.likely.contains($0) } }
        // Coming back after a choice from the long list.
        return Self.likely.contains(selected) ? Self.likely : [selected] + Self.likely
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .frame(width: 88, height: 88)
                    .background(AppColor.accentSoft, in: Circle())
                    .accessibilityHidden(true)
                Text(verbatim: "Flipabulary")
                    .font(AppFont.font(21, .bold, relativeTo: .title2))
                    .foregroundStyle(AppColor.textPrimary)
            }
            .padding(.vertical, 16)
            OnboardingCaption(title: "App language")
            VStack(spacing: 0) {
                ForEach(languages) { language in
                    row(language)
                }
                if !showsAll { allRow }
            }
            .padding(.vertical, 6)
            .raisedSurface()
            Text("The sample words follow this language.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
        }
    }

    private func row(_ language: AppLanguage) -> some View {
        let isSelected = language == selected
        return Button {
            app.haptics.selection()
            app.setLanguage(language)
        } label: {
            HStack(spacing: 12) {
                Text(verbatim: String(language.rawValue.prefix(2)).uppercased())
                    .font(AppFont.font(11, .bold, upTo: 14))
                    .foregroundStyle(AppColor.accentInk)
                    .frame(width: 34, height: 34)
                    .background(isSelected ? AppColor.surface : AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(verbatim: language.nativeName)
                    .font(AppFont.font(16, isSelected ? .bold : .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? AppColor.accentStrong : AppColor.textMuted.opacity(0.6))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppColor.accentSoft)
                        .stroke(AppColor.accent, lineWidth: 1.5)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("onboarding.language.\(language.rawValue)")
    }

    private var allRow: some View {
        Button {
            app.haptics.selection()
            withAnimation(.easeInOut(duration: 0.25)) { showsAll = true }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "globe")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .frame(width: 34, height: 34)
                    .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("All languages")
                    .font(AppFont.font(16, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer(minLength: 8)
                Text(verbatim: (AppLanguage.allCases.count - 1).formatted(.number.locale(L10n.locale)))
                    .font(AppFont.font(13, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("onboarding.language.all")
    }
}

// MARK: - 2 Your words

struct OnboardingWordsStep: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case word, translation, example }

    @State private var saved: String?
    @State private var isInLibrary = false
    @State private var flying: String?
    @State private var hasLanded = false
    @State private var showsStack = false
    @State private var soundOwner = UUID()
    @State private var asksForMicrophone = false
    @State private var needsMicrophone = false
    @FocusState private var focus: Field?

    private var store: OnboardingStore { app.onboarding }
    private let sample = OnboardingSample.cards[0]

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                OnboardingCaption(title: "Add word", note: Self.languages)
                VStack(alignment: .leading, spacing: 8) {
                    field("Word", $store.entry.word, prompt: sample.word, font: AppFont.font(21, .bold, relativeTo: .title2), focus: .word, next: .translation)
                        .padding(.trailing, store.entry.recording == nil || app.sound.isRecording(soundOwner) ? 48 : 94)
                        .overlay(alignment: .topTrailing) {
                            WordSoundButtons(
                                recording: $store.entry.recording, owner: soundOwner,
                                asksForMicrophone: $asksForMicrophone, needsMicrophone: $needsMicrophone
                            )
                            .padding(.top, 8)
                            .padding(.trailing, -4)
                        }
                    if app.sound.isRecording(soundOwner) || app.sound.microphoneAccess == .denied {
                        WordSoundStatus(hasRecording: store.entry.recording != nil, owner: soundOwner, needsMicrophone: needsMicrophone)
                            .padding(.horizontal, -16)
                            .padding(.bottom, -8)
                    } else if store.entry.recording == nil, known == nil, saved == nil {
                        Text("You can record it in your own voice")
                            .font(AppFont.font(11.5, .regular))
                            .foregroundStyle(AppColor.textSecondary)
                            .padding(.top, -8)
                    }
                    SettingsDivider(inset: 0)
                    field("Translation", $store.entry.translation, prompt: sample.translation, font: AppFont.font(17, .medium), focus: .translation, next: .example)
                    SettingsDivider(inset: 0)
                    field("Example", $store.entry.example, prompt: sample.example, font: AppFont.font(15, .regular), focus: .example, next: nil)
                    if let known {
                        InlineMessage(text: savedText(known.word, known.translation, L10n.text("My words")), kind: .info)
                            .accessibilityIdentifier("onboarding.words.known")
                    } else if let saved {
                        InlineMessage(text: saved, kind: .info)
                    }
                    PrimaryActionButton(title: "Add", isEnabled: canAdd, action: add)
                        .accessibilityIdentifier("onboarding.words.add")
                }
                .padding(16)
                .raisedSurface()
            }
            stack
            HStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(AppColor.accentInk)
                    .accessibilityHidden(true)
                Text("Already have a list?")
                    .font(AppFont.font(14, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer(minLength: 8)
                Text(verbatim: "Anki, Quizlet, CSV")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .padding(16)
            .raisedSurface()
            .accessibilityElement(children: .combine)
            if UIDevice.current.userInterfaceIdiom == .pad {
                Text("On iPad you can open two windows and copy words from one into the other.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .sheet(isPresented: $asksForMicrophone) {
            MicrophonePrompt(isPresented: $asksForMicrophone).environment(app)
        }
        .onDisappear { app.sound.stop(owner: soundOwner) }
        .onChange(of: focus) { _, field in
            // Typing replaces the sample; its text stays visible as a hint. Without a word it comes back.
            if field == .word, store.entry == .sample {
                store.entry = OnboardingWord()
            } else if field == nil, store.entry.isEmpty {
                store.clearEntry()
            }
        }
        // In a replay the library has words already.
        .task(id: store.entry) {
            saved = nil
            isInLibrary = false
            let entry = store.entry
            guard !entry.word.isEmpty, !entry.hasTextOfSample else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            if let card = app.library.duplicateInLibrary(of: entry.draft) {
                isInLibrary = true
                saved = savedText(card.word, card.translation, card.stack?.displayName ?? L10n.text("My words"))
            } else if let word = await app.library.sameWordWithAnotherTranslation(of: entry.draft), !Task.isCancelled {
                saved = savedText(word.word, word.translation, word.stackName ?? L10n.text("My words"))
            }
        }
    }

    private func savedText(_ word: String, _ translation: String, _ stack: String) -> String {
        L10n.format("“%1$@” is already saved as “%2$@” in %3$@.", word, translation, stack)
    }

    private var known: OnboardingWord? { store.known(store.entry.word) }

    private var canAdd: Bool { !isInLibrary && store.canAdd(store.entry) }

    private func field(_ title: String, _ text: Binding<String>, prompt: String, font: Font, focus field: Field, next: Field?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(LocalizedStringKey(title)).sectionLabelStyle().accessibilityHidden(true)
            // Long texts wrap; Return goes on and never makes a new line.
            TextField(text: text, prompt: Text(verbatim: prompt).foregroundStyle(AppColor.textMuted.opacity(0.7)), axis: .vertical) { Text(LocalizedStringKey(title)) }
                .lineLimit(1...4)
                .onChange(of: text.wrappedValue) { _, value in
                    guard value.contains(where: \.isNewline) else { return }
                    text.wrappedValue = value.split(whereSeparator: \.isNewline).joined(separator: " ")
                    focus = next
                }
                .font(font)
                .foregroundStyle(AppColor.textPrimary)
                .textInputAutocapitalization(field == .example ? .sentences : .never)
                .focused($focus, equals: field)
                .submitLabel(next == nil ? .done : .next)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityIdentifier("onboarding.words.\(title.lowercased())")
        }
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }

    /// "English → Russian": what is learned and the language of the interface.
    private static var languages: String? {
        let own = OnboardingSample.interfaceLanguage.rawValue
        guard let learned = L10n.locale.localizedString(forLanguageCode: OnboardingSample.learnsSpanish ? "es" : "en"),
              let known = L10n.locale.localizedString(forLanguageCode: String(own.prefix(2))) else { return nil }
        return learned + " → " + known
    }

    private var stack: some View {
        VStack(spacing: 0) {
            Button {
                app.haptics.selection()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { showsStack.toggle() }
            } label: {
                stackRow
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!store.words.isEmpty)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("onboarding.words.stack")
            if showsStack {
                ForEach(store.words) { word in
                    SettingsDivider(inset: 16)
                    Text(verbatim: "\(word.word) - \(word.translation)")
                        .font(AppFont.font(14, .medium))
                        .foregroundStyle(AppColor.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
        }
        .raisedSurface()
        .overlay(alignment: .top) {
            if let flying {
                Text(verbatim: flying)
                    .font(AppFont.font(13.5, .bold))
                    .foregroundStyle(AppColor.accentInk)
                    .lineLimit(1)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppColor.accent, lineWidth: 1.5))
                    .transition(.asymmetric(insertion: .offset(y: -90).combined(with: .opacity), removal: .opacity))
                    .offset(y: 12)
                    .accessibilityHidden(true)
            }
        }
    }

    private var stackRow: some View {
        HStack(spacing: 12) {
            OnboardingIcon(systemName: "square.stack.3d.up")
                .scaleEffect(hasLanded ? 1.15 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text("My words")
                    .font(AppFont.font(16, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(verbatim: L10n.format("%lld words", store.words.count) + " · " + OnboardingCaption.inLine(L10n.text("Stack")))
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .rotationEffect(.degrees(showsStack ? 90 : 0))
        }
        .padding(12)
        .contentShape(Rectangle())
    }

    private func add() {
        // A running recording belongs to the word.
        app.sound.stop(owner: soundOwner)
        guard let word = store.addEntry() else { return app.haptics.error() }
        app.haptics.success()
        focus = nil
        AccessibilityNotification.Announcement(L10n.text("My words") + ": " + word.word).post()
        guard !reduceMotion else { return }
        withAnimation(.easeIn(duration: 0.35)) { flying = word.word }
        Task {
            try? await Task.sleep(for: .milliseconds(380))
            withAnimation(.easeOut(duration: 0.18)) {
                flying = nil
                hasLanded = true
            }
            try? await Task.sleep(for: .milliseconds(180))
            withAnimation(.easeOut(duration: 0.2)) { hasLanded = false }
        }
    }
}

// MARK: - 3 Cards

struct OnboardingCardsStep: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var demo: OnboardingLearningDemo
    @State private var showsBack = false
    @State private var offset = CGSize.zero
    @State private var axis = SwipeAxisLock()
    @State private var isThrowing = false
    @State private var isGone = false
    /// The sound button was tapped, but the word is not recorded.
    @State private var lacksRecording = false
    @State private var soundOwner = UUID()

    private let sample = OnboardingSample.cards[0]
    private let threshold: CGFloat = 70

    var body: some View {
        VStack(spacing: 12) {
            card
                .opacity(isGone ? 0 : 1)
            buttons
            if let note {
                Text(LocalizedStringKey(note))
                    .font(AppFont.font(12.5, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            RepeatLadderView(title: ladderTitle, ladder: RepeatLadder(rules: .default, snapshot: demo.snapshot))
                .padding(16)
                .raisedSurface()
                .accessibilityIdentifier("onboarding.ladder")
        }
        .onAppear { showsBack = demo.isRevealed && !demo.isLearned }
        .onDisappear { app.sound.stop(owner: soundOwner) }
    }

    private var note: String? {
        if lacksRecording { return "Record the word in the step before, and you will hear yourself here." }
        return demo.lastGrade == nil ? nil : "Good moves a word one step up, Again back to the start."
    }

    private func playSound() {
        guard let recording = app.onboarding.recordingOfSample else {
            app.haptics.selection()
            withAnimation(animation) { lacksRecording = true }
            return AccessibilityNotification.Announcement(L10n.text(note ?? "")).post()
        }
        app.toggleSound(recording, owner: soundOwner)
    }

    private var ladderTitle: String {
        let ladder = RepeatLadder(rules: .default, snapshot: demo.snapshot)
        if let interval = ladder.currentText { return L10n.format("Next repeat in %@", interval) }
        if demo.isLearned { return L10n.text("Learning complete. No more scheduled reviews.") }
        return L10n.format("From %@ to 1 month", ladder.text(0))
    }

    private var stateTitle: String {
        if demo.isLearned { return "LEARNED" }
        return switch demo.snapshot.lifecycle {
        case .learned: "LONG-TERM REVIEW"
        case .learning: "LEARNING"
        case .new: "NEW CARD"
        }
    }

    @ViewBuilder
    private var card: some View {
        if showsBack && demo.canRate {
            face.highPriorityGesture(drag)
        } else {
            face
        }
    }

    private var face: some View {
        OnboardingReviewCardView(
            word: sample.word,
            translation: sample.translation,
            sourceExample: sample.example,
            translatedExample: sample.translatedExample,
            phonetic: sample.phonetic,
            partOfSpeech: nil,
            stateTitle: stateTitle,
            repeatCount: demo.repeatCount,
            threshold: demo.threshold,
            showingBack: showsBack,
            translationFirst: false,
            expanded: false,
            compact: true,
            sound: OnboardingCardSound(
                share: app.sound.isPlaying(soundOwner) ? app.sound.playedShare : nil, action: playSound
            )
        )
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture {
            if demo.isRevealed {
                withAnimation(animation) { showsBack.toggle() }
            } else {
                reveal()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: showsBack ? "\(sample.translation), \(sample.word)" : sample.word))
        .accessibilityHint(showsBack ? "Double tap to flip back." : "Double tap to show the answer.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text("Play recording"), playSound)
        .accessibilityIdentifier("onboarding.demo.card")
        .offset(offset)
        .rotationEffect(.degrees(max(-12, min(12, Double(offset.width / 22)))))
        .scaleEffect(1 - min(abs(offset.width) / 4_000, 0.04))
        .overlay(alignment: .topLeading) { stamp("AGAIN", AppColor.danger, opacity: offset.width < 0 ? progress : 0, rotation: -11) }
        .overlay(alignment: .topTrailing) { stamp("GOOD", AppColor.success, opacity: offset.width > 0 ? progress : 0, rotation: 11) }
    }

    private var progress: Double { min(1, abs(offset.width) / threshold) }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !isThrowing, axis.tracksHorizontal(value.translation) else { return }
                offset = CGSize(width: value.translation.width, height: value.translation.height * 0.25)
            }
            .onEnded { value in
                let isHorizontal = axis.axis == .horizontal
                axis.reset()
                guard isHorizontal, !isThrowing else { return }
                guard let grade = SwipeAxisLock.grade(
                    translation: value.translation,
                    predictedWidth: value.predictedEndTranslation.width,
                    threshold: threshold
                ) else {
                    withAnimation(animation) { offset = .zero }
                    return
                }
                throwCard(grade)
            }
    }

    private func throwCard(_ grade: ReviewGrade) {
        guard !reduceMotion else {
            offset = .zero
            return rate(grade)
        }
        isThrowing = true
        withAnimation(.easeOut(duration: 0.28)) {
            offset = CGSize(width: grade == .good ? 900 : -900, height: offset.height)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            // The next card fades in; it does not fly back.
            isGone = true
            offset = .zero
            rate(grade)
            withAnimation(animation) { isGone = false }
            isThrowing = false
        }
    }

    private func stamp(_ text: String, _ color: Color, opacity: Double, rotation: Double) -> some View {
        Text(LocalizedStringKey(text))
            .font(AppFont.font(19, .bold))
            .tracking(1.4)
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(color, lineWidth: 3))
            .rotationEffect(.degrees(rotation))
            .opacity(opacity)
            .padding(22)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var buttons: some View {
        if demo.isLearned {
            SecondaryActionButton(title: "Try again") {
                app.haptics.selection()
                withAnimation(animation) {
                    demo.tryAgain()
                    showsBack = false
                }
            }
            .accessibilityIdentifier("onboarding.demo.reset")
        } else if !demo.isRevealed {
            PrimaryActionButton(title: "Show answer", systemImage: "eye", action: reveal)
                .accessibilityIdentifier("onboarding.demo.reveal")
        } else {
            HStack(spacing: 14) {
                ratingButton("Again", "reset", .again)
                    .accessibilityIdentifier("onboarding.demo.again")
                ratingButton("Good", "remembered", .good)
                    .accessibilityIdentifier("onboarding.demo.good")
            }
        }
    }

    private func ratingButton(_ title: String, _ subtitle: String, _ grade: ReviewGrade) -> some View {
        Button {
            // The card of a swipe is still flying away and already has its answer.
            guard !isThrowing else { return }
            app.haptics.impact(grade == .good ? .medium : .rigid)
            withAnimation(animation) { rate(grade) }
        } label: {
            VStack(spacing: 2) {
                Text(LocalizedStringKey(title)).font(AppFont.primaryAction())
                Text(LocalizedStringKey(subtitle)).font(AppFont.font(10, .regular))
            }
            .foregroundStyle(grade == .good ? AppColor.onAccent : AppColor.danger)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(grade == .good ? AppColor.accentStrong : AppColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(grade == .good ? .clear : AppColor.divider, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func reveal() {
        app.haptics.impact()
        withAnimation(animation) {
            demo.reveal()
            showsBack = true
        }
    }

    private func rate(_ grade: ReviewGrade) {
        lacksRecording = false
        demo.rate(grade)
        if demo.isLearned { showsBack = false }
    }

    private var animation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.22) }
}
