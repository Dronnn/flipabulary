import SwiftUI

struct ImportPreviewView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    /// With the corrections made here.
    @State private var plan: ImportPlan
    let onImported: (ImportSummary) -> Void

    init(plan: ImportPlan, onImported: @escaping (ImportSummary) -> Void) {
        _plan = State(initialValue: plan)
        self.onImported = onImported
    }

    @State private var destinationStackID: UUID?
    private enum Way { case skip, phone, ai }

    /// The words go to the AI only when the learner wants it.
    @State private var way = Way.skip
    @State private var hasPhone = false
    @State private var phoneProblem: String?
    @State private var isTranslating = false
    /// Translated by the phone, "deck.card" of the words without a translation.
    @State private var phoneCards: [String: ImportedCard] = [:]
    /// Taken out by hand, a tap brings them back. Words with a translation have the id "=deck.card".
    @State private var left: Set<String> = []
    /// Corrected by hand: another stack does not throw them away.
    @State private var corrected: Set<String> = []
    /// The same row can be corrected twice.
    @State private var corrections = 0
    @State private var duplicates = 0
    @State private var asksToClose = false
    @State private var translatedPair: TranslationPair?
    @State private var translation: Task<Void, Never>?
    @State private var hasDestination = false
    @State private var translator = PhoneTranslator()
    @State private var languages: (learned: TopicLanguage, translation: TopicLanguage)?
    @State private var asksForLanguages = false
    @State private var goesOnTranslating = false
    @State private var editing: EditedRow?
    @State private var isImporting = false
    @State private var errorMessage: String?

    private var stacks: [VocabularyStack] { app.library.stacks() }
    private var sets: TopicSets { app.services.topicSets }

    private struct EditedRow: Identifiable {
        let id: String
        let card: ImportedCard
    }

    private var findsTranslations: Bool { way == .ai }
    private var untranslated: Int { sets.isOffered || hasPhone ? plan.untranslatedCount : 0 }
    /// Words without a translation that are imported all the same.
    private var kept: Int { way == .ai ? untranslated : way == .phone ? phoneCards.keys.count { !left.contains($0) } : 0 }
    private var leftWithTranslation: Int { left.count { $0.hasPrefix("=") } }
    /// Left out on purpose is said by the choice itself.
    private var skipped: Int { isTranslating ? 0 : plan.skippedRows - (way == .skip ? untranslated : way == .phone ? phoneCards.count : kept) }
    private var importedCount: Int { max(0, plan.totalCards - leftWithTranslation + kept - duplicates) }
    private var hasChanges: Bool { !corrected.isEmpty || !left.isEmpty }

    /// What the number of repeats depends on.
    private struct Counted: Equatable {
        let stackID: UUID?, left: Set<String>, corrections: Int, way: Way, translated: Int, isTranslating: Bool
    }

    private var counted: Counted {
        Counted(stackID: destinationStackID, left: left, corrections: corrections, way: way, translated: phoneCards.count, isTranslating: isTranslating)
    }

    /// "New stack" must be a new one, so its name may not be taken.
    private var newStackName: String { app.library.unusedStackName(plan.suggestedStackName) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    if plan.usesDeckNames {
                        Text("Each deck becomes its own stack.")
                            .font(AppFont.body())
                            .foregroundStyle(AppColor.textSecondary)
                    } else {
                        destinationPicker
                    }
                    if untranslated > 0 { translationOffer }
                    preview
                    if duplicates > 0, !isTranslating {
                        InlineMessage(text: L10n.format("%lld words are already there and are not added again.", duplicates), kind: .info)
                            .accessibilityIdentifier("import.duplicates")
                    }
                    if skipped > 0 {
                        InlineMessage(
                            text: L10n.format("%lld rows were skipped.", skipped),
                            kind: .info
                        )
                    }
                    if let errorMessage {
                        InlineMessage(text: errorMessage)
                    }
                }
                .padding(20)
            }
            .pageBackground()
            .overlay {
                if isImporting {
                    ProgressView()
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .interactiveDismissDisabled(isImporting || hasChanges)
            .onDisappear {
                guard editing == nil else { return }
                translation?.cancel()
                app.router.hasUnsavedText = false
            }
            .onChange(of: hasChanges) { app.router.hasUnsavedText = hasChanges }
            .onChange(of: counted, initial: true) { countDuplicates() }
            .onAppear {
                // The file was probably imported before: go on with that stack and skip what it already has.
                // Only once: the page appears again after the editor of a row.
                if !plan.usesDeckNames, !hasDestination {
                    hasDestination = true
                    destinationStackID = app.library.stack(named: plan.suggestedStackName)?.id
                }
            }
            .phoneTranslation(translator)
            .onChange(of: destinationStackID) { changeLanguages() }
            .task {
                guard plan.untranslatedCount > 0 else { return }
                hasPhone = await PhoneTranslator.isThere
                await checkPair()
                // Nothing to ask and nothing to load: the translations are there at once.
                guard hasPhone, way == .skip, let languages = knownLanguages, let pair = TranslationPair(languages.learned, languages.translation),
                      await PhoneTranslator.readiness(of: pair) == .ready, way == .skip else { return }
                way = .phone
                translate(mayLoad: false)
            }
            .sheet(isPresented: $asksForLanguages, onDismiss: {
                if goesOnTranslating { translate(mayLoad: true) } else if languages == nil { way = .skip }
                goesOnTranslating = false
            }) {
                StackLanguagesSheet(
                    learned: sets.recentLanguages.first { $0.code != nil }, translation: TopicLanguage(code: OnboardingSample.interfaceLanguage.rawValue),
                    action: "Translate", onlyListed: true
                ) { learned, translation in
                    // The stack keeps them when the words are imported.
                    languages = (learned, translation)
                    goesOnTranslating = true
                }
                .environment(app)
            }
            .fullScreenCover(item: $editing) { row in
                TopicLineEditor(draft: row.card.draft, isNew: false, isWords: true, removeTitle: "Do not import this word") { draft in
                    guard let draft else { return _ = left.insert(row.id) }
                    guard draft != row.card.draft else { return }
                    change(row.id, to: row.card.changed(by: draft))
                }
                .environment(app)
            }
            .navigationTitle("Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasChanges { asksToClose = true } else { dismiss() } }
                        .disabled(isImporting)
                        .confirmationDialog("Close without importing?", isPresented: $asksToClose, titleVisibility: .visible) {
                            Button("Discard the changes", role: .destructive) { dismiss() }
                            Button("Keep editing", role: .cancel) { }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(importedCount > 0 ? L10n.format("Import %lld", importedCount) : L10n.text("Import")) { importPlan() }
                        .disabled(importedCount == 0 || isImporting || way == .phone && isTranslating)
                        .accessibilityIdentifier("import.confirm")
                }
            }
        }
    }

    private var summary: some View {
        GroupedSurface {
            VStack(alignment: .leading, spacing: 8) {
                Text(plan.sourceName)
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 12) {
                    Label(L10n.format("%lld words", importedCount), systemImage: "textformat")
                    Label(L10n.format("%lld stacks", plan.decks.count), systemImage: "square.stack.3d.up")
                }
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Three ways for the words that came alone.
    private var translationOffer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: plan.totalCards == 0
                ? L10n.text("The words have no translation") : L10n.format("%lld words without a translation", untranslated))
                .font(AppFont.font(18, .bold))
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            GroupedSurface {
                if hasPhone {
                    way(
                        .phone, "iphone", L10n.text("Translation by Apple"),
                        phoneProblem.map(L10n.text) ?? L10n.text("On this device, free. Only the translation, not always exact.")
                    )
                    .accessibilityIdentifier("import.phone")
                    SettingsDivider(inset: 58)
                }
                if sets.isOffered {
                    way(.ai, "sparkles", L10n.text("Fill in with the AI"), L10n.text("Translation, example and transcription.") + "\n" + aiCost)
                        .accessibilityIdentifier("import.translate")
                    SettingsDivider(inset: 58)
                }
                way(.skip, "xmark", L10n.text("Leave these words out"), plan.totalCards == 0
                    ? L10n.text("Without a translation they are not imported.") : L10n.format("The other %lld are imported.", plan.totalCards))
                    .accessibilityIdentifier("import.skip")
            }
        }
    }

    private var aiCost: String {
        sets.cardsLeft.map { L10n.format("It takes %1$lld cards of %2$lld.", untranslated, $0) } ?? sets.cardsLeftText
    }

    private func way(_ way: Way, _ icon: String, _ title: String, _ text: String) -> some View {
        Button {
            app.haptics.selection()
            choose(way)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: self.way == way ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23))
                    .foregroundStyle(self.way == way ? AppColor.accentStrong : AppColor.textMuted.opacity(0.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(AppFont.font(16, .bold)).foregroundStyle(AppColor.textPrimary)
                    Text(verbatim: text).font(AppFont.caption()).foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if way == .phone, isTranslating {
                    ProgressView()
                } else {
                    Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(AppColor.accent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(self.way == way ? .isSelected : [])
    }

    private var destinationPicker: some View {
        GroupedSurface {
            MenuRow(title: "Import into", value: app.library.stack(id: destinationStackID)?.displayName ?? newStackName) {
                Button(L10n.format("New stack: %@", newStackName)) { destinationStackID = nil }
                ForEach(stacks) { stack in
                    Button(stack.displayName) { destinationStackID = stack.id }
                }
            }
            .accessibilityIdentifier("import.destination")
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SectionHeader(title: "Preview")
                Text(L10n.format("%lld words", importedCount))
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize()
            }

            if plan.decks.isEmpty {
                GroupedSurface {
                    EmptyStateView(
                        title: "No words here",
                        message: "No valid cards were found. Check the file and column layout."
                    )
                }
            } else {
                GroupedSurface {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(plan.decks.enumerated()), id: \.offset) { deckIndex, deck in
                            deckPreviewHeader(deck, deckIndex)
                            if untranslated > 0 {
                                ForEach(Array(deck.untranslated.enumerated()), id: \.offset) { cardIndex, card in
                                    VStack(spacing: 0) {
                                        untranslatedRow(card, id: "\(deckIndex).\(cardIndex)")
                                        SettingsDivider(inset: 16)
                                    }
                                    .id("\(deckIndex).new.\(cardIndex)")
                                }
                            }
                            ForEach(Array(deck.cards.enumerated()), id: \.offset) { cardIndex, card in
                                // Its own id: the lazy stack mixed up word 0 with deck 0 and left the row empty.
                                wordPairRow(card, id: "=\(deckIndex).\(cardIndex)").id("\(deckIndex).\(cardIndex)")
                                if cardIndex < deck.cards.count - 1 {
                                    SettingsDivider(inset: 16)
                                }
                            }
                            if deckIndex < plan.decks.count - 1 {
                                SettingsDivider(inset: 0)
                            }
                        }
                    }
                }
            }
        }
    }

    private func deckPreviewHeader(_ deck: ImportedDeck, _ index: Int) -> some View {
        let added = way == .ai ? deck.untranslated.count : way == .phone ? phoneCards.keys.count { $0.hasPrefix("\(index).") && !left.contains($0) } : 0
        let out = left.count { $0.hasPrefix("=\(index).") }
        let goesInto = plan.usesDeckNames ? app.library.stack(named: deck.name) : nil
        return HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.accentStrong)
            VStack(alignment: .leading, spacing: 1) {
                Text(deck.name)
                    .font(AppFont.font(13, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(2)
                if let goesInto {
                    Text(L10n.format("Into your stack “%@”", goesInto.displayName))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Text(L10n.format("%lld words", deck.cards.count - out + added))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppColor.accentSoft)
    }

    private func wordPairRow(_ card: ImportedCard, id: String) -> some View {
        editable(card, id: id, name: "import.row") {
            side(card.word, weight: .semibold, example: card.example)
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .padding(.top, 4)
            side(card.translation, weight: .regular, example: card.translatedExample)
        }
    }

    /// A tap opens the word, or brings back one that was taken out.
    private func editable(_ card: ImportedCard, id: String, name: String, @ViewBuilder row: () -> some View) -> some View {
        let isLeft = left.contains(id)
        return Button {
            guard isLeft else { return editing = EditedRow(id: id, card: card) }
            app.haptics.selection()
            left.remove(id)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                row()
                Image(systemName: isLeft ? "arrow.uturn.backward" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .padding(.top, 5)
            }
            .strikethrough(isLeft)
            .opacity(isLeft ? 0.45 : 1)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The editor covers the page, and without the page nothing is translated.
        .disabled(isTranslating)
        .accessibilityValue(isLeft ? Text("not imported") : Text(verbatim: ""))
        .accessibilityHint(isLeft ? "Put back" : "Edit")
        .accessibilityIdentifier(name)
    }

    private func change(_ id: String, to card: ImportedCard) {
        corrected.insert(id)
        corrections += 1
        guard id.hasPrefix("=") else { return phoneCards[id] = card }
        let place = id.dropFirst().split(separator: ".").compactMap { Int($0) }
        plan.decks[place[0]].cards[place[1]] = card
    }

    private func countDuplicates() {
        guard !isTranslating else { return }
        duplicates = app.library.duplicates(in: chosen, destinationStackID: destinationStackID)
    }

    @ViewBuilder
    private func untranslatedRow(_ card: ImportedCard, id: String) -> some View {
        if way == .phone, let translated = phoneCards[id] {
            editable(translated, id: id, name: "import.translated") {
                side(translated.word, weight: .semibold, example: translated.example)
                Image(systemName: "iphone")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppColor.accentStrong)
                    .padding(.top, 3)
                    .accessibilityLabel("Translated on the device")
                side(translated.translation, weight: .bold, example: translated.translatedExample)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                side(card.word, weight: .semibold, example: card.example)
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .padding(.top, 4)
                Group {
                    if findsTranslations {
                        Label("the AI finds it", systemImage: "sparkles")
                            .foregroundStyle(AppColor.accentStrong)
                    } else {
                        Text(way == .phone && isTranslating ? "being translated" : "not imported")
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
                .font(AppFont.font(14, .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(findsTranslations ? 1 : 0.6)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func side(_ text: String, weight: AppFont.Weight, example: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: text)
                .font(AppFont.font(15, weight))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let example = example.nonBlank {
                Text(verbatim: example)
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Translated by the phone

    private var knownLanguages: (learned: TopicLanguage, translation: TopicLanguage)? {
        if let languages { return languages }
        let stack = app.library.stack(id: destinationStackID)
        guard let learned = stack?.wordLanguageCode ?? plan.wordLanguageCode,
              let translation = stack?.translationLanguageCode ?? plan.translationLanguageCode else { return nil }
        return (TopicLanguage(code: learned), TopicLanguage(code: translation))
    }

    private func choose(_ way: Way) {
        self.way = way
        guard way == .phone, phoneCards.isEmpty || phoneProblem != nil else { return }
        translate(mayLoad: true)
    }

    /// Another stack may have other languages: what was translated does not fit there.
    private func changeLanguages() {
        if let stack = app.library.stack(id: destinationStackID), stack.wordLanguageCode != nil, stack.translationLanguageCode != nil { languages = nil }
        let pair = knownLanguages.flatMap { TranslationPair($0.learned, $0.translation) }
        Task {
            hasPhone = plan.untranslatedCount > 0 ? await PhoneTranslator.isThere : false
            await checkPair()
        }
        guard let translatedPair, pair != translatedPair else { return }
        translation?.cancel()
        translation = nil
        isTranslating = false
        phoneCards = phoneCards.filter { corrected.contains($0.key) || left.contains($0.key) }
        self.translatedPair = nil
        if way == .phone { translate(mayLoad: true) }
    }

    /// Languages this device cannot translate: then it is not offered.
    private func checkPair() async {
        guard hasPhone, let languages = knownLanguages else { return }
        if let pair = TranslationPair(languages.learned, languages.translation), await PhoneTranslator.readiness(of: pair) != .impossible { return }
        hasPhone = false
    }

    private func translate(mayLoad: Bool) {
        guard !isTranslating else { return }
        guard let languages = knownLanguages else { return asksForLanguages = true }
        phoneProblem = nil
        guard let pair = TranslationPair(languages.learned, languages.translation) else { return fail("This device does not translate these languages.") }
        isTranslating = true
        translatedPair = pair
        translation = Task {
            defer { if !Task.isCancelled { isTranslating = false } }
            let readiness = await PhoneTranslator.readiness(of: pair)
            guard !Task.isCancelled else { return }
            switch readiness {
            case .ready: break
            case .impossible: return fail("This device does not translate these languages.")
            case .needsDownload:
                let isLoaded = mayLoad ? await translator.load(pair) : false
                guard !Task.isCancelled else { return }
                guard isLoaded else { return fail("The languages were not loaded.") }
            }
            for (deckIndex, deck) in plan.decks.enumerated() {
                // In parts: the first words are seen soon.
                let missing = deck.untranslated.enumerated().map { (id: "\(deckIndex).\($0.offset)", card: $0.element) }
                    .filter { phoneCards[$0.id] == nil }
                for start in stride(from: 0, to: missing.count, by: 40) {
                    let part = missing[start..<min(start + 40, missing.count)]
                    let answers = await translator.translate(part.map(\.card.word), pair)
                    guard !Task.isCancelled else { return }
                    guard let answers else { return fail("The translation did not work.") }
                    for (row, answer) in zip(part, answers) {
                        let text = TranslationCase.fitted(
                            answer.trimmingCharacters(in: .whitespacesAndNewlines), to: row.card.word, language: pair.target
                        )
                        guard !text.isEmpty, text.caseInsensitiveCompare(row.card.word) != .orderedSame else { continue }
                        var card = row.card
                        card.translation = text
                        if card.fitsCardLimits { phoneCards[row.id] = card }
                    }
                }
            }
        }
    }

    private func fail(_ problem: String) {
        phoneProblem = problem
        if phoneCards.isEmpty { way = .skip }
        AccessibilityNotification.Announcement(L10n.text(problem)).post()
    }

    /// What is imported: without the words taken out, the translated ones among the others of their deck.
    private var chosen: ImportPlan {
        var plan = plan
        for index in plan.decks.indices {
            let cards = plan.decks[index].cards
            if leftWithTranslation > 0 {
                plan.decks[index].cards = cards.indices.filter { !left.contains("=\(index).\($0)") }.map { cards[$0] }
            }
            guard way == .phone else { continue }
            let all = plan.decks[index].untranslated
            plan.decks[index].cards += all.indices.map { "\(index).\($0)" }.filter { !left.contains($0) }.compactMap { phoneCards[$0] }
            plan.decks[index].untranslated = all.indices.filter { phoneCards["\(index).\($0)"] == nil }.map { all[$0] }
        }
        if way == .phone { plan.skippedRows -= phoneCards.count }
        return plan
    }

    private func importPlan() {
        guard !isImporting else { return }
        isImporting = true
        errorMessage = nil
        var plan = chosen
        plan.newStackName = newStackName
        plan.keepsUntranslated = findsTranslations && untranslated > 0
        if way == .phone, let translatedPair {
            plan.wordLanguageCode = translatedPair.source
            plan.translationLanguageCode = translatedPair.target
        }
        Task {
            // Lets the progress appear: the words are written in one step that cannot stop halfway.
            try? await Task.sleep(for: .milliseconds(50))
            write(plan)
            isImporting = false
        }
    }

    private func write(_ plan: ImportPlan) {
        let result = app.library.importPlan(
            plan,
            destinationStackID: plan.usesDeckNames ? nil : destinationStackID
        )
        switch result {
        case .success(let summary):
            app.haptics.success()
            onImported(summary)
            dismiss()
        case .failure(let error):
            app.haptics.error()
            errorMessage = error.localizedDescription
        }
    }
}
