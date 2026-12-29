import SwiftUI

struct ImportPreviewView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var words: ImportTranslation
    let onImported: (ImportSummary) -> Void

    init(plan: ImportPlan, onImported: @escaping (ImportSummary) -> Void) {
        _words = State(initialValue: ImportTranslation(plan: plan))
        self.onImported = onImported
    }

    @State private var destinationStackID: UUID?
    @State private var duplicates = 0
    @State private var asksToClose = false
    @State private var hasDestination = false
    @State private var editing: ImportSelection.Row?
    @State private var isImporting = false
    @State private var errorMessage: String?

    private var stacks: [VocabularyStack] { app.library.stacks() }
    private var sets: TopicSets { app.services.topicSets }

    private var selection: ImportSelection { words.selection }
    private var isTranslating: Bool { words.isRunning }
    private var plan: ImportPlan { selection.plan }
    private var way: ImportSelection.Way { selection.way }
    private var untranslated: Int { sets.isOffered || words.isOffered ? plan.untranslatedCount : 0 }
    /// Left out on purpose is said by the choice itself.
    private var skipped: Int {
        isTranslating ? 0 : plan.skippedRows - (way == .phone ? selection.translated.count : untranslated)
    }
    private var importedCount: Int { max(0, selection.counts.reduce(0, +) - duplicates) }

    /// What the number of repeats depends on.
    private struct Counted: Equatable {
        let stackID: UUID?, version: Int, way: ImportSelection.Way, isTranslating: Bool
    }

    private var counted: Counted {
        Counted(stackID: destinationStackID, version: selection.version, way: way, isTranslating: isTranslating)
    }

    /// Another window can change the languages of the stack.
    private struct Destination: Equatable { let stackID: UUID?, word: String?, translation: String? }

    private var destination: Destination {
        let stack = app.library.stack(id: destinationStackID)
        return Destination(stackID: destinationStackID, word: stack?.wordLanguageCode, translation: stack?.translationLanguageCode)
    }

    private var destinationName: String {
        app.library.stack(id: destinationStackID)?.displayName ?? app.library.unusedStackName(plan.suggestedStackName)
    }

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
                    ImportWordList(selection: $words.selection, importedCount: importedCount, isTranslating: isTranslating) { editing = $0 }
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
            .interactiveDismissDisabled(isImporting || selection.hasChanges)
            .onDisappear {
                guard editing == nil else { return }
                words.stop()
                app.router.hasUnsavedText = false
            }
            .onChange(of: selection.hasChanges) { app.router.hasUnsavedText = selection.hasChanges }
            .onChange(of: counted, initial: true) { countDuplicates() }
            .onAppear {
                // The file was probably imported before: go on with that stack and skip what it already has.
                // Only once: the page appears again after the editor of a row.
                if !plan.usesDeckNames, !hasDestination {
                    hasDestination = true
                    destinationStackID = app.library.stack(named: plan.suggestedStackName)?.id
                }
            }
            .phoneTranslation(words.translator)
            .onChange(of: destination) { words.changeStack(word: destination.word, translation: destination.translation) }
            .task { await words.begin() }
            .sheet(isPresented: $words.asksForLanguages, onDismiss: words.languagesClosed) {
                StackLanguagesSheet(
                    learned: sets.recentLanguages.first { $0.code != nil }, translation: TopicLanguage(code: OnboardingSample.interfaceLanguage.rawValue),
                    action: "Translate", onlyListed: true, done: words.answer
                )
                .environment(app)
            }
            .fullScreenCover(item: $editing) { row in
                if let card = row.isAlone ? selection.card(for: row) : plan.decks[row.deck].cards[row.card] {
                    TopicLineEditor(draft: card.draft, isNew: false, isWords: true, removeTitle: "Do not import this word") { draft in
                        guard let draft else { return words.selection.leaveOut(row) }
                        if draft != card.draft { words.selection.correct(row, to: card.changed(by: draft)) }
                    }
                    .environment(app)
                }
            }
            .onChange(of: sets.isOffered) { _, isOffered in
                if !isOffered, way == .ai { words.choose(.skip) }
            }
            .navigationTitle("Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if selection.hasChanges { asksToClose = true } else { dismiss() } }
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
                if words.isOffered {
                    way(
                        .phone, "iphone", L10n.text("Translation by Apple"),
                        words.problem.map(L10n.text) ?? L10n.text("On this device, free. Only the translation, not always exact.")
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
        sets.cardsLeft.map { L10n.format("It takes %1$lld cards of %2$lld.", selection.askedOfAI, $0) } ?? sets.cardsLeftText
    }

    private func way(_ way: ImportSelection.Way, _ icon: String, _ title: String, _ text: String) -> some View {
        Button {
            app.haptics.selection()
            words.choose(way)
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
            MenuRow(title: "Import into", value: destinationName) {
                Button(L10n.format("New stack: %@", app.library.unusedStackName(plan.suggestedStackName))) { destinationStackID = nil }
                ForEach(stacks) { stack in
                    Button(stack.displayName) { destinationStackID = stack.id }
                }
            }
            .accessibilityIdentifier("import.destination")
        }
    }

    private func countDuplicates() {
        guard !isTranslating else { return }
        duplicates = app.library.duplicates(in: selection.chosen, destinationStackID: destinationStackID, alreadyWaiting: app.services.stackFills.words)
    }

    private func importPlan() {
        guard !isImporting else { return }
        isImporting = true
        errorMessage = nil
        // As it is now: the page can still be tapped until the words are written.
        var plan = selection.chosen
        let destination = plan.usesDeckNames ? nil : destinationStackID
        if !plan.usesDeckNames, destination == nil { plan.newStackName = plan.suggestedStackName }
        if way == .phone, let pair = words.pair {
            plan.wordLanguageCode = pair.source
            plan.translationLanguageCode = pair.target
        }
        Task {
            // Lets the progress appear: the words are written in one step that cannot stop halfway.
            try? await Task.sleep(for: .milliseconds(50))
            write(plan, into: destination)
            isImporting = false
        }
    }

    private func write(_ plan: ImportPlan, into destination: UUID?) {
        let result = app.library.importPlan(plan, destinationStackID: destination, alreadyWaiting: app.services.stackFills.words)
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
