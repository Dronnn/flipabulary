import SwiftUI
import SwiftData

struct CardEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    let target: EditorTarget
    var onSaved: ((VocabularyCard) -> Void)? = nil
    /// Off where the editor lies over a practice: a review could not open there.
    var offersReview = true

    @State private var draft = CardDraft()
    @State private var draftID = UUID()
    @State private var initialDraft = CardDraft()
    @State private var existingCard: VocabularyCard?
    @State private var validation = CardValidation.valid
    @State private var generalError: String?
    @State private var duplicateID: UUID?
    @State private var duplicateStackName = "My words"
    @State private var showDuplicateWarning = false
    @State private var reversedPairHint: String?
    @State private var sameWordHint: String?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var showDiscardConfirmation = false
    @State private var showDeleteConfirmation = false
    @State private var showStackPicker = false
    @State private var showTagPicker = false
    @State private var addAnother = false
    @State private var moreDetailsExpanded = false
    @State private var showsExamples = false
    @State private var didLoad = false
    @State private var savedFeedback: String?
    @State private var wordStats: WordStatistics?
    @State private var statsTask: Task<Void, Never>?
    @State private var showsAnswerHistory = false
    @State private var showsPracticeHistory = false
    /// This editor, for the sounds of the word.
    @State private var soundOwner = UUID()
    @State private var asksForMicrophone = false
    @State private var needsMicrophone = false
    /// What is heard for this word; saved with it.
    @State private var voiceChoice: WordVoiceChoice?
    @State private var speechProblem: SpeechProblem?

    @State private var fill = CardFill()
    @State private var phone = CardTranslation()
    @State private var phoneRound = 0
    @State private var checksAge = false
    @State private var hasCheckedAge = false
    @State private var showsGate = false
    @State private var showsPurchase = false
    @State private var asksForLanguages = false
    /// The languages are asked for the translation of the phone, not for the AI.
    @State private var translatesNext = false
    /// The window over the editor has done its part: goes on when it is closed.
    @State private var continuesFilling = false

    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case word, sourceExample, translation, translatedExample, phonetic, partOfSpeech

        var text: CardText {
            switch self {
            case .word: .word
            case .sourceExample: .example
            case .translation: .translation
            case .translatedExample: .exampleTranslation
            case .phonetic: .phonetic
            case .partOfSpeech: .partOfSpeech
            }
        }
    }

    private var isEditing: Bool { existingCard != nil }
    private var isDirty: Bool { draft != initialDraft || voiceChoice != savedVoiceChoice }
    private var savedVoiceChoice: WordVoiceChoice? { existingCard.flatMap { app.preferences.preferences.speech.words[$0.id] } }
    private var heard: HeardWord {
        HeardWord(
            id: soundOwner, word: draft.trimmedWord, stackID: draft.stackID, languageCode: stack?.wordLanguageCode, recording: draft.recording, choice: voiceChoice
        )
    }
    private var stack: VocabularyStack? { app.library.stack(id: draft.stackID) }
    private var stackName: String { stack?.displayName ?? L10n.text("Choose a stack") }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
                let usesCompactLayout = mode == .compact || dynamicTypeSize.isAccessibilitySize
                ScrollView {
                    if usesCompactLayout {
                        compactForm
                    } else {
                        expandedForm(mode: mode)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if usesCompactLayout {
                        bottomActions
                    }
                }
            }
            .pageBackground()
            .navigationTitle(LocalizedStringKey(isEditing ? "Edit word" : "New word"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showsAnswerHistory) {
                if let stats = wordStats, let cardID = existingCard?.id {
                    AnswerHistoryView(cardID: cardID, statistics: stats)
                }
            }
            .navigationDestination(isPresented: $showsPracticeHistory) {
                if let stats = wordStats, let cardID = existingCard?.id {
                    PracticeHistoryView(cardID: cardID, statistics: stats)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        attemptClose()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close editor")
                    .accessibilityIdentifier("card.close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { saveAndClose() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("card.save.toolbar")
                }
            }
            .speechProblem($speechProblem)
            .onChange(of: existingCard?.id, initial: true) { voiceChoice = savedVoiceChoice }
            // Written, imported or filled in: an example is always seen.
            .onChange(of: draft.isBlank(.example) && draft.isBlank(.exampleTranslation), initial: true) { _, isEmpty in
                if !isEmpty { showsExamples = true }
            }
            .onChange(of: draft) {
                // "Enter a word" goes away with the first letter.
                if !validation.isValid { validation = app.library.validate(draft) }
            }
            .alert("Word already saved", isPresented: $showDuplicateWarning) {
                Button("Add anyway") { saveAndClose(addAnyway: true) }
                Button("Edit existing", action: editDuplicate)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(verbatim: L10n.format("The same word and translation already exist in %@.", duplicateStackName))
            }
            .confirmationDialog(
                "Discard this draft?",
                isPresented: $showDiscardConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard draft", role: .destructive) {
                    draft = initialDraft
                    dismiss()
                }
                Button("Keep editing", role: .cancel) {}
            }
            .alert("Delete this word?", isPresented: $showDeleteConfirmation) {
                Button("Delete word", role: .destructive) { deleteCard() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(verbatim: (existingCard?.word ?? draft.word) + "\n\n" + L10n.text("The word, its examples, and its learning history will be removed from all surfaces."))
            }
            .sheet(isPresented: $showStackPicker) {
                StackPickerView(selection: $draft.stackID)
                    .environment(app)
            }
            .sheet(isPresented: $showTagPicker) {
                TagPickerView(selectedNames: $draft.tagNames)
                    .environment(app)
            }
            .sheet(isPresented: $asksForMicrophone) {
                MicrophonePrompt(isPresented: $asksForMicrophone)
                    .environment(app)
            }
            .sheet(isPresented: $asksForLanguages, onDismiss: {
                translatesNext = false
                continueFilling()
            }) {
                let known = languages(of: stack)
                StackLanguagesSheet(
                    learned: known.learned ?? sets.recentLanguages.first { !translatesNext || $0.code != nil },
                    translation: known.translation ?? TopicLanguage(code: OnboardingSample.interfaceLanguage.rawValue),
                    action: translatesNext ? "Translate" : "Fill in", onlyListed: translatesNext
                ) { learned, translation in
                    if let stack, case .failure(let error) = app.library.setLanguages(of: stack, word: learned, translation: translation) {
                        generalError = error.localizedDescription
                    }
                    fill.languages = (learned, translation)
                    continuesFilling = !translatesNext
                }
                .environment(app)
            }
            .fullScreenCover(isPresented: $showsGate, onDismiss: continueFilling) {
                TopicSetGateView(close: { showsGate = false }, addWord: { showsGate = false }, goBack: { showsGate = false })
                    .background(AppColor.page)
                    .environment(app)
                    .onChange(of: sets.gate) { _, gate in
                        guard gate == .open else { return }
                        continuesFilling = true
                        showsGate = false
                    }
            }
            .fullScreenCover(isPresented: $showsPurchase, onDismiss: continueFilling) {
                TopicSetPurchaseView { continuesFilling = true }
                    .environment(app)
            }
            .checksAge($checksAge) { isSettled in
                guard isSettled else { return app.router.showToast(L10n.text("No internet")) }
                hasCheckedAge = true
                startFilling()
            }
            .onChange(of: draft.trimmedWord) { fill.questionChanged() }
            .onChange(of: draft.stackID) {
                fill.languages = nil
                fill.questionChanged()
            }
            .onChange(of: sets.gate) { _, gate in
                // Taken back in another window.
                if gate != .open, fill.state == .working { fill.reset() }
            }
            .interactiveDismissDisabled(isDirty || app.sound.isRecording(soundOwner))
            .onLibraryChange {
                // Deleted in another window: the text stays here and can be saved as a new word.
                if let existingCard, existingCard.modelContext == nil { self.existingCard = nil }
            }
            .task {
                loadIfNeeded()
                if sets.isOffered { await sets.readLeft() }
            }
            .onChange(of: showsAnswerHistory || showsPracticeHistory || showStackPicker || showTagPicker) { _, isCovered in
                if isCovered { app.sound.stop(owner: soundOwner) }
            }
        }
        .phoneTranslation(phone.translator)
        .task(id: phoneQuestions) {
            await phone.answer(phoneQuestions.asked, languagesAreKnown: phoneQuestions.knowsLanguages)
        }
        // Outside the stack: opening the answer history must not count as closing the editor.
        .onChange(of: isDirty) { _, isDirty in
            if !isDirty { app.drafts.remove(draftID) }
        }
        // A running recording waits for "Save" as typed text does.
        .onChange(of: isDirty || app.sound.isRecording(soundOwner)) { _, isUnsaved in
            app.router.hasUnsavedText = isUnsaved
        }
        .task(id: draft) {
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            keepUnsavedText()
        }
        .onChange(of: scenePhase) { _, phase in
            // The recording goes into the draft before the draft is kept.
            if phase == .background { app.sound.stop(owner: soundOwner) }
            if phase != .active { keepUnsavedText() } else { app.sound.refreshMicrophoneAccess() }
        }
        .onDisappear {
            fill.reset()
            app.sound.cancelRecording(owner: soundOwner)
            app.sound.stop(owner: soundOwner)
            app.router.hasUnsavedText = false
            guard isDirty else { return app.drafts.remove(draftID) }
            // The window was closed over typed text: it comes back with the next editor.
            keepUnsavedText()
            app.drafts.release(draftID)
        }
    }

    private func keepUnsavedText() {
        guard didLoad, isDirty else { return }
        // Without a saved word, new or deleted meanwhile, everything in the editor counts as typed.
        let opened = existingCard == nil ? CardDraft() : initialDraft
        app.drafts.save(UnsavedWord(id: draftID, cardID: existingCard?.id, opened: opened, draft: draft, date: Date()))
    }

    private func restoreUnsavedText() {
        guard let unsaved = app.drafts.take(cardID: existingCard?.id) else { return }
        draftID = unsaved.id
        draft = unsaved.draft.rebased(from: unsaved.opened, onto: initialDraft)
        if draft.stackID.flatMap({ app.library.stack(id: $0) }) == nil { draft.stackID = initialDraft.stackID }
        if isDirty { savedFeedback = "Your unsaved text is back." }
    }

    // MARK: Forms

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let savedFeedback {
                InlineMessage(text: savedFeedback, kind: .success)
            }
            cardFields
            organization
            if let existingCard {
                WordStatisticsSection(
                    cardID: existingCard.id, statistics: wordStats,
                    onChange: { error in
                        generalError = error?.localizedDescription
                        refreshWordStatistics()
                    },
                    showAnswers: {
                        focus = nil
                        showsAnswerHistory = true
                    },
                    showPractice: {
                        focus = nil
                        showsPracticeHistory = true
                    }
                )
                if let tally = app.services.games.words[existingCard.id] { GameWordStatistics(tally: tally) }
            }
            moreDetails
        }
    }

    private var compactForm: some View {
        form
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 20)
    }

    private func expandedForm(mode: AppMetrics.LayoutMode) -> some View {
        HStack(alignment: .top, spacing: mode.gap) {
            VStack(alignment: .leading, spacing: 16) {
                CardPreview(
                    draft: draft, id: existingCard?.id ?? draftID, stackName: stackName,
                    ladder: wordStats?.ladder ?? RepeatLadder(
                        rules: stack?.effectiveRules(global: app.preferences.preferences.rules) ?? app.preferences.preferences.rules
                    )
                )
                if isEditing {
                    if offersReview {
                        SecondaryActionButton(title: isDirty ? "Save and review" : "Review this card", systemImage: "play.fill", action: startCardReview)
                            .accessibilityIdentifier("card.review")
                    }
                    deleteButton { Text("Delete word") }
                }
            }
            .frame(width: mode == .duo ? min(mode.leftWidth, 240) : mode.leftWidth)

            VStack(alignment: .leading, spacing: 16) {
                form
                if !isEditing {
                    addAnotherRow
                        .padding(14)
                        .raisedSurface(radius: 16)
                }
                saveButton
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: 820, alignment: .center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, mode.inset)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    private var cardFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardFieldsSurface
            if let reversedPairHint {
                InlineMessage(text: reversedPairHint, kind: .info)
                    .accessibilityIdentifier("card.reversedPairHint")
            }
            if let sameWordHint {
                InlineMessage(text: sameWordHint, kind: .info)
                    .accessibilityIdentifier("card.sameWordHint")
                    .transition(.opacity)
            }
        }
        .task(id: draft.word) {
            // Soft: shown after typing pauses, gone by itself a few seconds later (kept for VoiceOver).
            sameWordHint = nil
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, draft.word != initialDraft.word,
                  let card = await app.library.sameWordWithAnotherTranslation(of: draft, excluding: existingCard?.id),
                  !Task.isCancelled else { return }
            let hint = L10n.format(
                "“%1$@” is already saved as “%2$@” in %3$@.",
                card.word, card.translation, card.stackName ?? L10n.text("My words")
            )
            withAnimation { sameWordHint = hint }
            guard !voiceOverEnabled else {
                AccessibilityNotification.Announcement(hint).post()
                return
            }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation { sameWordHint = nil }
        }
        .task(id: "\(draft.word)\u{1F}\(draft.translation)") {
            // Quiet and non-blocking: look it up after typing pauses, never on save.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let card = await app.library.reversedPair(of: draft, excluding: existingCard?.id)
            guard !Task.isCancelled else { return }
            reversedPairHint = card.map { card in
                L10n.format(
                    "This pair is already saved the other way round in %@. You can still save it.",
                    card.stackName ?? L10n.text("My words")
                )
            }
        }
    }

    private var cardFieldsSurface: some View {
        GroupedSurface {
            VStack(spacing: 0) {
                fieldBlock(
                    label: "Word",
                    text: $draft.word,
                    placeholder: "Word",
                    limit: 200,
                    error: validation.wordError,
                    field: .word,
                    axis: .horizontal,
                    identifier: "card.word",
                    isRequired: true
                )
                .overlay(alignment: .topTrailing) {
                    WordSoundButtons(
                        recording: $draft.recording, owner: soundOwner,
                        asksForMicrophone: $asksForMicrophone, needsMicrophone: $needsMicrophone, word: heard, problem: $speechProblem
                    )
                    .padding(.top, 15)
                    .padding(.trailing, 12)
                }
                offer(.word)
                WordSoundStatus(hasRecording: draft.recording != nil, owner: soundOwner, needsMicrophone: needsMicrophone)
                SettingsDivider(inset: 16)
                fieldBlock(
                    label: "Translation",
                    text: $draft.translation,
                    placeholder: "Translation",
                    limit: 200,
                    error: validation.translationError,
                    field: .translation,
                    axis: .horizontal,
                    identifier: "card.translation",
                    isRequired: true
                )
                offer(.translation)
                if !draft.isBlank(.word) {
                    DictionaryButton(word: draft.trimmedWord)
                }
                if offersFilling {
                    CardFillRow(
                        state: fill.state(for: draft), draft: draft, start: startFilling, cancel: fill.reset, undo: undoFilling,
                        choose: chooseMeaning
                    ) { word in
                        draft.word = word
                        // The change of the word closes the proposal first.
                        Task { startFilling() }
                    }
                } else {
                    SettingsDivider(inset: 16)
                }
                if showsExamples { examples } else { addExampleRow }
            }
        }
    }

    @ViewBuilder
    private var examples: some View {
        fieldBlock(
            label: "Example",
            text: $draft.sourceExample,
            placeholder: "Optional source example",
            limit: 2_000,
            error: validation.sourceExampleError,
            field: .sourceExample,
            axis: .vertical,
            identifier: "card.sourceExample"
        )
        offer(.example)
        wordFromExample
        SettingsDivider(inset: 16)
        fieldBlock(
            label: "Translated example",
            text: $draft.translatedExample,
            placeholder: "Optional translated example",
            limit: 2_000,
            error: validation.translatedExampleError,
            field: .translatedExample,
            axis: .vertical,
            identifier: "card.translatedExample"
        )
        offer(.exampleTranslation)
    }

    /// An example is good to have, but nobody needs it to save a word.
    private var addExampleRow: some View {
        Button {
            showsExamples = true
            focus = .sourceExample
        } label: {
            Label("Add an example", systemImage: "plus")
                .font(AppFont.font(14.5, .semibold))
                .foregroundStyle(AppColor.accentInk)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("card.example.add")
    }

    private var organization: some View {
        TitledGroup(title: "Organization") {
            SettingsRow(title: "Stack", value: stackName, showsChevron: true) {
                showStackPicker = true
            }
            .accessibilityIdentifier("card.stack")
            if let error = validation.stackError {
                InlineMessage(text: error).padding(.horizontal, 16).padding(.bottom, 10)
            }
            SettingsDivider(inset: 16)
            SettingsRow(
                title: "Tags",
                value: draft.tagNames.isEmpty ? L10n.text("None") : draft.tagNames.joined(separator: ", "),
                showsChevron: true
            ) {
                showTagPicker = true
            }
            .accessibilityIdentifier("card.tags")
            if let error = validation.tagError {
                InlineMessage(text: error).padding(.horizontal, 16).padding(.bottom, 10)
            }
        }
    }

    private var moreDetails: some View {
        GroupedSurface {
            DisclosureGroup(isExpanded: Binding(get: { moreDetailsExpanded }, set: { isOpen in
                // On a small phone the keyboard would lie over what has just opened.
                focus = nil
                withAnimation { moreDetailsExpanded = isOpen }
            })) {
                VStack(spacing: 0) {
                    if draft.recording != nil || Speech.text(of: draft.trimmedWord) != nil {
                        WordVoiceRow(word: heard, choice: $voiceChoice)
                        SettingsDivider(inset: 16)
                    }
                    fieldBlock(
                        label: "Transcription",
                        text: $draft.phonetic,
                        placeholder: "Optional pronunciation",
                        limit: 200,
                        error: nil,
                        field: .phonetic,
                        axis: .horizontal
                    )
                    SettingsDivider(inset: 16)
                    fieldBlock(
                        label: "Part of speech",
                        text: $draft.partOfSpeech,
                        placeholder: "e.g. adj, n, vt",
                        limit: 80,
                        error: nil,
                        field: .partOfSpeech,
                        axis: .horizontal
                    )
                }
            } label: {
                AdaptiveRow(spacing: 8) {
                    Text("More details")
                        .font(AppFont.fieldValue())
                        .foregroundStyle(AppColor.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(isWrittenByAI(.phonetic) || isWrittenByAI(.partOfSpeech) ? "filled in" : "Optional")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .tint(AppColor.accent)
            .padding(.horizontal, 16)
            // Chosen in another window: that counts as long as nothing was chosen here.
            .onChange(of: savedVoiceChoice) { old, new in if voiceChoice == old { voiceChoice = new } }
        }
    }

    private var addAnotherRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Add another word")
                    .font(AppFont.font(14, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Keep this stack and these tags for the next card.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            Spacer(minLength: 8)
            Toggle("Add another word", isOn: $addAnother)
                .labelsHidden()
                .toggleStyle(CompactToggleStyle())
                .accessibilityIdentifier("card.addAnother")
        }
    }

    private var bottomActions: some View {
        VStack(spacing: 8) {
            if isEditing {
                HStack(spacing: 10) {
                    deleteButton { Label("Delete", systemImage: "trash") }
                    if offersReview { compactReviewButton }
                }
            } else {
                addAnotherRow
                    .frame(minHeight: 44)
            }
            saveButton
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(AppColor.page)
        .overlay(alignment: .top) {
            Rectangle().fill(AppColor.divider).frame(height: 1)
        }
    }

    @ViewBuilder
    private var saveButton: some View {
        if let generalError {
            InlineMessage(text: generalError, kind: .error)
        }
        PrimaryActionButton(
            title: isEditing ? "Save changes" : "Add card",
            systemImage: isEditing ? "checkmark" : "plus"
        ) { saveAndClose() }
        .accessibilityIdentifier("card.save")
    }

    private func deleteButton(@ViewBuilder label: () -> some View) -> some View {
        Button(role: .destructive) {
            showDeleteConfirmation = true
        } label: {
            label()
                .font(AppFont.font(14, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle(AppColor.danger)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(AppColor.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete word")
        .accessibilityIdentifier("card.delete")
    }

    private var compactReviewButton: some View {
        Button(action: startCardReview) {
            Label(isDirty ? "Save and review" : "Review", systemImage: "play.fill")
                .font(AppFont.font(14, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle(AppColor.textPrimary)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("card.review")
    }

    // MARK: Field UI

    private func fieldBlock(
        label: String,
        text: Binding<String>,
        placeholder: String,
        limit: Int,
        error: String?,
        field: Field,
        axis: Axis,
        identifier: String? = nil,
        isRequired: Bool = false
    ) -> some View {
        let isWaiting = fill.state == .working && focus != field && text.wrappedValue.nonBlank == nil
        let isFilled = isWrittenByAI(field.text)
        let prompt = Text(LocalizedStringKey(placeholder)).foregroundStyle(isWaiting ? Color.clear : AppColor.textMuted)
        return VStack(alignment: .leading, spacing: 5) {
            Text(LocalizedStringKey(label))
                .font(AppFont.sectionLabel())
                .foregroundStyle(AppColor.textSecondary)
            TextField("", text: text, prompt: prompt, axis: axis)
                .font(AppFont.font(17, axis == .vertical ? .regular : .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(axis == .vertical ? 2...5 : 1...1)
                .focused($focus, equals: field)
                .textInputAutocapitalization(.sentences)
                // Spelling check and autocorrection follow the learner's iOS keyboard settings;
                // phonetic notation (IPA) is never a dictionary word.
                .autocorrectionDisabled(field == .phonetic)
                .accessibilityLabel(Text(LocalizedStringKey(label)))
                .accessibilityIdentifier(identifier ?? "")
                // Room for the round buttons of the sound.
                .padding(.trailing, field == .word ? (hasTwoSoundButtons ? 94 : 48) : isFilled ? 32 : 0)
                .overlay(alignment: .leading) {
                    if isWaiting { CardFillPlaceholder(isLong: axis == .vertical) }
                }
                .overlay(alignment: .topTrailing) {
                    if isFilled {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColor.accent)
                            .accessibilityLabel("Filled in by AI")
                    }
                }
            HStack {
                if let error {
                    Text(verbatim: error)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.danger)
                } else if isRequired {
                    Text("Required")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
                if text.wrappedValue.count > limit / 2 {
                    Text("\(max(0, limit - text.wrappedValue.count)) left")
                        .font(AppFont.caption())
                        .foregroundStyle(text.wrappedValue.count > limit ? AppColor.danger : AppColor.textMuted)
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 72)
    }

    // MARK: Translated by the phone

    private struct PhoneQuestions: Equatable {
        var asked: [CardTranslation.Question] = []
        var knowsLanguages = false
        /// Asked anew when the languages have been loaded.
        var round = 0
    }

    @ViewBuilder
    private func offer(_ field: CardText) -> some View {
        if let offer = phone.offers[field], draft.isBlank(field), fill.state != .working {
            let order: [CardText] = [.word, .translation, .example, .exampleTranslation]
            CardOfferView(
                offer: offer,
                explains: order.first { if case .text = phone.offers[$0] { draft.isBlank($0) } else { false } } == field,
                isLoading: phone.isLoading
            ) { text in
                app.haptics.selection()
                draft[keyPath: field.inDraft] = text
            } start: {
                guard let pair = pair(for: field) else {
                    focus = nil
                    translatesNext = true
                    return asksForLanguages = true
                }
                phone.offerAgain(pair, for: field)
            } load: { pair in
                focus = nil
                Task {
                    if await phone.load(pair) { phoneRound += 1 }
                }
            } notNow: { pair in
                withAnimation(.easeInOut(duration: 0.2)) { phone.notNow(pair) }
            } retry: { phoneRound += 1 }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var phoneQuestions: PhoneQuestions {
        let known = cardLanguages
        return PhoneQuestions(
            asked: CardTranslation.questions(for: draft, learned: known.learned, translation: known.translation),
            knowsLanguages: known.learned != nil && known.translation != nil, round: phoneRound
        )
    }

    private var cardLanguages: (learned: TopicLanguage?, translation: TopicLanguage?) {
        if let languages = fill.languages { return (languages.learned, languages.translation) }
        return languages(of: stack)
    }

    private func pair(for field: CardText) -> TranslationPair? {
        let known = cardLanguages
        return field == .word || field == .example ? TranslationPair(known.translation, known.learned) : TranslationPair(known.learned, known.translation)
    }

    /// The sentence was written first.
    @ViewBuilder
    private var wordFromExample: some View {
        if draft.isBlank(.word), !draft.isBlank(.example) {
            WordFromSentence(sentence: draft.sourceExample) { word in
                app.haptics.selection()
                draft.word = word
                focus = nil
            }
            .id(draft.sourceExample)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    // MARK: Filled in by AI

    private var sets: TopicSets { app.services.topicSets }

    private var offersFilling: Bool {
        sets.isOffered && sets.gate != .tooYoung && CardFillRow.isNeeded(fill.state(for: draft), draft: draft)
    }

    private func isWrittenByAI(_ text: CardText) -> Bool { fill.filling(of: draft)?.isWritten(text, in: draft) ?? false }

    private func languages(of stack: VocabularyStack?) -> (learned: TopicLanguage?, translation: TopicLanguage?) {
        (stack?.wordLanguageCode.map(TopicLanguage.init(code:)), stack?.translationLanguageCode.map(TopicLanguage.init(code:)))
    }

    /// Age, consent, purchase and languages first, each only when it is missing.
    private func startFilling() {
        guard hasCheckedAge else { return checksAge = true }
        guard sets.gate == .open else { return showsGate = true }
        guard !sets.areCardsUsedUp || fill.isPaidFor(draft) else { return showsPurchase = true }
        let known = languages(of: stack)
        guard let languages = fill.languages ?? known.learned.flatMap({ learned in known.translation.map { (learned, $0) } }) else {
            focus = nil
            return asksForLanguages = true
        }
        fill.start(draft, cardID: existingCard?.id ?? draftID, languages: languages, sets: sets) { filling in
            var filling = filling
            withAnimation(.easeInOut(duration: 0.25)) {
                filling.choose(0, in: &draft)
                fill.show(filling)
            }
            app.haptics.success()
            AccessibilityNotification.Announcement(L10n.text("Filled in")).post()
        } onUsedUp: {
            showsPurchase = true
        }
    }

    private func continueFilling() {
        guard continuesFilling else { return }
        continuesFilling = false
        startFilling()
    }

    private func chooseMeaning(_ index: Int) {
        guard var filling = fill.filling(of: draft) else { return }
        app.haptics.selection()
        filling.choose(index, in: &draft)
        fill.show(filling)
    }

    private func undoFilling() {
        guard var filling = fill.filling(of: draft) else { return }
        app.haptics.selection()
        withAnimation(.easeInOut(duration: 0.2)) {
            filling.undo(in: &draft)
            fill.reset()
        }
    }

    // MARK: Load and save

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        switch target {
        case .new(let stackID):
            draft = CardDraft()
            draft.stackID = stackID ?? app.selectedStack()?.id ?? app.library.defaultStack()?.id
            initialDraft = draft
            restoreUnsavedText()
        case .edit(let id):
            guard let card = app.library.card(id: id) else {
                generalError = "This word is no longer available."
                return
            }
            existingCard = card
            draft = CardDraft(card: card)
            initialDraft = draft
            refreshWordStatistics()
            restoreUnsavedText()
        }
    }

    private func takeChangesFromOtherWindows() {
        guard let existingCard else { return }
        let saved = CardDraft(card: existingCard)
        // Written by hand in another window: that counts more than a text of the AI nobody touched here.
        for text in CardText.allCases where isWrittenByAI(text) && !saved.isBlank(text) {
            draft[keyPath: text.inDraft] = initialDraft[keyPath: text.inDraft]
        }
        draft = draft.rebased(from: initialDraft, onto: saved)
        initialDraft = saved
    }

    private func refreshWordStatistics() {
        guard let cardID = existingCard?.id else {
            wordStats = nil
            return
        }
        statsTask?.cancel()
        let calendar = app.maintenance.calendar
        statsTask = Task { @MainActor in
            let stats = await app.library.wordStatistics(
                cardID: cardID,
                now: app.maintenance.clock.now,
                calendar: calendar
            )
            guard !Task.isCancelled else { return }
            wordStats = stats
        }
    }

    private var hasTwoSoundButtons: Bool {
        guard !app.sound.isRecording(soundOwner) else { return false }
        if draft.recording != nil { return true }
        switch app.voice.source(of: heard) {
        case .speech, .needsLanguage: return true
        case .recording, .noVoice, .silent, .nothing: return false
        }
    }

    private func attemptClose() {
        // Kept first: "Keep editing" must not lose it.
        app.sound.stop(owner: soundOwner)
        if isDirty {
            showDiscardConfirmation = true
        } else {
            dismiss()
        }
    }

    /// Nil when the word was not saved; the reason is on the screen.
    private func save(addAnyway: Bool = false) -> VocabularyCard? {
        // A running recording belongs to the word.
        app.sound.stop(owner: soundOwner)
        takeChangesFromOtherWindows()
        generalError = nil
        validation = app.library.validate(draft)
        guard validation.isValid else {
            app.haptics.error()
            focusFirstInvalid()
            return nil
        }
        if !addAnyway, let duplicate = app.library.duplicateWarning(for: draft, existing: existingCard) {
            duplicateID = duplicate.id
            duplicateStackName = duplicate.stack?.displayName ?? L10n.text(VocabularyStack.defaultName)
            showDuplicateWarning = true
            app.haptics.warning()
            return nil
        }
        switch app.library.saveCard(draft: draft, existing: existingCard, addAnyway: addAnyway) {
        case .success(let card):
            // An answer on the way has nowhere to go any more.
            fill.reset()
            if app.preferences.preferences.speech.words[card.id] != voiceChoice {
                app.preferences.preferences.speech.words[card.id] = voiceChoice
                app.services.watch.wordsChanged()
            }
            existingCard = card
            initialDraft = draft
            onSaved?(card)
            return card
        case .failure(let error):
            generalError = error.localizedDescription
            return nil
        }
    }

    private func saveAndClose(addAnyway: Bool = false) {
        let wasEditing = isEditing
        guard let id = save(addAnyway: addAnyway)?.id else { return }
        app.haptics.success()
        if addAnother && !wasEditing { return keepOrganizationAndClear() }
        dismiss()
        if wasEditing {
            app.router.showToast("Changes saved.")
        } else {
            // By the way of a link: another word may be open with typed text when it is tapped.
            app.router.showToast("Word added.", action: ToastAction(title: "Show") { [app] in
                Task { await app.handle(destination: .card(id: id)) }
            })
        }
    }

    private func editDuplicate() {
        // It may have been deleted in another window meanwhile.
        guard let duplicate = duplicateID.flatMap(app.library.card) else { return }
        // Without a saved word everything in the editor counts as typed, also the tags kept from the last one.
        let typed = draft.changes(since: existingCard == nil ? CardDraft() : initialDraft)
        fill.reset()
        existingCard = duplicate
        initialDraft = CardDraft(card: duplicate)
        draft = initialDraft.filled(from: typed)
        refreshWordStatistics()
        validation = .valid
        // The saved word keeps its own transcription and part of speech; show what was typed instead of dropping it.
        let notTaken = [(typed.phonetic, draft.phonetic), (typed.partOfSpeech, draft.partOfSpeech)]
            .filter { !$0.0.isEmpty && $0.0 != $0.1 }
            .map(\.0)
            + (typed.recording != nil && typed.recording != draft.recording ? [L10n.text("Voice recording")] : [])
        app.router.showToast(
            "Editing the existing word.",
            secondText: notTaken.isEmpty ? nil : L10n.format("Not taken over: %@", notTaken.joined(separator: ", "))
        )
    }

    private func keepOrganizationAndClear() {
        fill.reset()
        initialDraft = CardDraft()
        initialDraft.stackID = draft.stackID
        initialDraft.tagNames = draft.tagNames
        draft = initialDraft
        showsExamples = false
        existingCard = nil
        voiceChoice = nil
        wordStats = nil
        validation = .valid
        savedFeedback = "Saved. Add another word."
        focus = .word
    }

    private func deleteCard() {
        guard let existingCard else { return }
        switch app.library.deleteCard(existingCard) {
        case .success:
            app.haptics.warning()
            draft = initialDraft
            voiceChoice = savedVoiceChoice
            dismiss()
            app.router.showToast("Word deleted.")
        case .failure(let error):
            generalError = error.localizedDescription
        }
    }

    private func startCardReview() {
        app.sound.stop(owner: soundOwner)
        guard let id = (isDirty ? save() : existingCard)?.id else { return }
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            app.startReview(scopeID: nil, singleCardID: id)
        }
    }

    private func focusFirstInvalid() {
        if validation.wordError != nil { focus = .word }
        else if validation.translationError != nil { focus = .translation }
        else if validation.sourceExampleError != nil { focus = .sourceExample }
        else if validation.translatedExampleError != nil { focus = .translatedExample }
    }
}
