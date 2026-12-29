import SwiftUI

struct ImportPreviewView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    let plan: ImportPlan
    let onImported: (ImportSummary) -> Void

    @State private var destinationStackID: UUID?
    /// Off at first: the words go to the AI only when the learner wants it.
    @State private var findsTranslations = false
    @State private var isImporting = false
    @State private var errorMessage: String?

    private var stacks: [VocabularyStack] { app.library.stacks() }
    private var sets: TopicSets { app.services.topicSets }

    private var untranslated: Int { sets.isOffered ? plan.untranslatedCount : 0 }
    private var skipped: Int { plan.skippedRows - untranslated }
    private var importedCount: Int { plan.totalCards + (findsTranslations ? untranslated : 0) }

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
            .interactiveDismissDisabled(isImporting)
            .onAppear {
                // The file was probably imported before: go on with that stack and skip what it already has.
                if !plan.usesDeckNames {
                    destinationStackID = app.library.stack(named: plan.suggestedStackName)?.id
                }
            }
            .navigationTitle("Preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isImporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") { importPlan() }
                        .disabled(importedCount == 0 || isImporting)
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

    private var translationOffer: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(AppColor.accentStrong)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: plan.totalCards == 0
                        ? L10n.text("The words have no translation") : L10n.format("%lld words without a translation", untranslated))
                        .font(AppFont.font(17, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("The AI can find it, you check it and save. Without a translation these words are not imported.")
                        .font(AppFont.font(12.5, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                }
                Toggle(isOn: $findsTranslations) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Find the translations")
                            .font(AppFont.font(15, .bold))
                            .foregroundStyle(AppColor.accentStrong)
                        Text(verbatim: sets.cardsLeftText)
                            .font(AppFont.font(12.5, .regular))
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
                .tint(AppColor.accent)
                .accessibilityIdentifier("import.translate")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(AppColor.accentSoft)
                .stroke(AppColor.accent, lineWidth: 1)
        }
    }

    private var destinationPicker: some View {
        GroupedSurface {
            MenuRow(title: "Import into", value: app.library.stack(id: destinationStackID)?.displayName ?? newStackName) {
                Button(L10n.format("New stack: %@", newStackName)) { destinationStackID = nil }
                ForEach(stacks) { stack in
                    Button(stack.displayName) { destinationStackID = stack.id }
                }
            }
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
                            deckPreviewHeader(deck)
                            if sets.isOffered {
                                ForEach(Array(deck.untranslated.enumerated()), id: \.offset) { cardIndex, card in
                                    VStack(spacing: 0) {
                                        untranslatedRow(card)
                                        SettingsDivider(inset: 16)
                                    }
                                    .id("\(deckIndex).new.\(cardIndex)")
                                }
                            }
                            ForEach(Array(deck.cards.enumerated()), id: \.offset) { cardIndex, card in
                                // Its own id: the lazy stack mixed up word 0 with deck 0 and left the row empty.
                                wordPairRow(card).id("\(deckIndex).\(cardIndex)")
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

    private func deckPreviewHeader(_ deck: ImportedDeck) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.accentStrong)
            Text(deck.name)
                .font(AppFont.font(13, .semibold))
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(L10n.format("%lld words", deck.cards.count + (findsTranslations ? deck.untranslated.count : 0)))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppColor.accentSoft)
    }

    private func wordPairRow(_ card: ImportedCard) -> some View {
        HStack(alignment: .top, spacing: 12) {
            side(card.word, weight: .semibold, example: card.example)
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .padding(.top, 4)
            side(card.translation, weight: .regular, example: card.translatedExample)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func untranslatedRow(_ card: ImportedCard) -> some View {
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
                    Text("not imported")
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

    private func importPlan() {
        guard !isImporting else { return }
        isImporting = true
        errorMessage = nil
        var plan = plan
        plan.newStackName = newStackName
        plan.keepsUntranslated = findsTranslations && untranslated > 0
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
