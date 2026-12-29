import SwiftData
import SwiftUI

struct StackSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    let stackID: UUID
    var showsClose: Bool = false
    @Environment(\.dismiss) private var dismiss

    @State private var showStepsEditor = false
    @State private var showRulesEditor = false
    @State private var choosing: TopicSetRequestView.Side?
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var asksToDelete = false
    @State private var error: String?
    @State private var counts: StackDisplayModel?
    @State private var missing = StackFillMissing()
    @State private var dataVersion = 0

    private var stack: VocabularyStack? { app.library.stack(id: stackID) }

    var body: some View {
        let stack = self.stack
        return Group {
            if let stack {
                content(stack)
            } else {
                EmptyStateView(title: "Stack unavailable", message: "This stack was deleted or moved.")
                    .pageBackground()
            }
        }
        .navigationTitle(LocalizedStringKey(showsClose ? "Session settings" : "Stack settings"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showStepsEditor) {
            if let stack {
                StepsEditorView(stack: stack)
                    .environment(app)
            }
        }
        .sheet(isPresented: $showRulesEditor) {
            if let stack {
                NavigationStack {
                    LearningRulesView(stackID: stack.id, showsClose: true)
                        .environment(app)
                }
            }
        }
        .sheet(item: $choosing) { side in
            TopicLanguagePicker(
                title: side == .learned ? "Which language are you learning?" : "Which language for the translation?",
                chosen: stack.flatMap { language(side, of: $0) }, onlyListed: true
            ) { choose($0, for: side) }
                .environment(app)
        }
        .alert("Rename stack", isPresented: $isRenaming) {
            TextField("Stack name", text: $newName)
            Button("Rename") {
                if let stack { show(app.library.renameStack(stack, to: newName).map { _ in }) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(stack?.displayName ?? "stack")?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Move words to “\(app.library.defaultStack()?.displayName ?? "")”") { delete(.moveCardsToDefault) }
            Button("Delete words too", role: .destructive) { delete(.deleteCards) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes the stack. Choose what happens to its words.")
        }
        .task(id: dataVersion) {
            // A held stepper saves many times a second.
            if counts != nil { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled, let stack = self.stack else { return }
            counts = (try? app.maintenance.display(of: stack)) ?? counts
            missing = StackFillMissing(stack.cards)
        }
        .onLibraryChange {
            dataVersion += 1
        }
        .onChange(of: stack?.cardsPerSession) { _, _ in persist(stack) }
        .onChange(of: stack?.newCardsPerDay) { _, _ in persist(stack) }
        .onChange(of: stack?.shuffleOrder) { _, _ in persist(stack) }
    }

    private func content(_ stack: VocabularyStack) -> some View {
        @Bindable var stack = stack
        return GeometryReader { proxy in
            let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero(stack, mode: mode)
                    // Not over a review: the cards must not change under it.
                    if !showsClose {
                        languages(stack)
                        StackFillEntry(stackID: stack.id, missing: missing)
                        if app.services.topicSets.isOffered {
                            GroupedSurface {
                                SettingsRow(title: "Add words by topic", detail: "New words go right into this stack.") { app.addWordsByTopic(to: stack) }
                                    .accessibilityIdentifier("stack.topic")
                            }
                        }
                    }
                    TitledGroup(title: "Session") {
                        settingRow(
                            title: "Cards per session",
                            detail: "Distinct cards admitted to one session.",
                            value: $stack.cardsPerSession,
                            range: 1...100,
                            identifier: "stack.cardsPerSession"
                        )
                        SettingsDivider(inset: 16)
                        settingRow(
                            title: "New cards per day",
                            detail: "Shared across every session in this stack.",
                            value: $stack.newCardsPerDay,
                            range: 0...100,
                            identifier: "stack.newCardsPerDay"
                        )
                        SettingsDivider(inset: 16)
                        SettingsToggleRow(
                            title: "Shuffle order",
                            detail: "Randomize due and new groups for each new session.",
                            isOn: $stack.shuffleOrder,
                            accessibilityIdentifier: "stack.shuffle"
                        )
                        SettingsDivider(inset: 16)
                        directionRow(stack)
                    }

                    TitledGroup(title: "Learning section") {
                        SettingsRow(
                            title: "Learning steps",
                            value: stack.steps.map(DurationFormatting.step).joined(separator: " · "),
                            showsChevron: true
                        ) {
                            showStepsEditor = true
                        }
                        .accessibilityIdentifier("stack.steps")
                        SettingsDivider(inset: 16)
                        SettingsRow(
                            title: "Learning rules",
                            value: rulesSummary(stack),
                            detail: "Complete each interval; any mistake restarts learning.",
                            showsChevron: true
                        ) {
                            showRulesEditor = true
                        }
                        .accessibilityIdentifier("stack.rules")
                        if !showsClose {
                            SettingsDivider(inset: 16)
                            SettingsRow(title: "Statistics", showsChevron: true) {
                                app.router.push(.statistics(stack.id))
                            }
                            .accessibilityIdentifier("stack.statistics")
                        }
                    }

                    if !showsClose {
                        TitledGroup(title: "Stack") {
                            SettingsRow(title: "Name", value: stack.displayName) {
                                newName = stack.displayName
                                isRenaming = true
                            }
                            .accessibilityIdentifier("stack.rename")
                            SettingsDivider(inset: 16)
                            SettingsRow(title: "Import & Export") { app.router.push(.export(stack.id)) }
                                .accessibilityIdentifier("stack.export")
                            if !stack.isDefault {
                                SettingsDivider(inset: 16)
                                SettingsRow(title: "Delete the stack", showsChevron: false, isDestructive: true) { asksToDelete = true }
                                    .accessibilityIdentifier("stack.delete")
                            }
                        }
                    }

                    DisclosureGroup {
                        Text("A session admits due Learning and scheduled Learned cards first, then New cards within the daily limit. Each card appears once, with up to three repeat presentations. Revealing an answer never changes progress; only Again or Good does. Leaving mid-session keeps every completed rating.")
                            .font(AppFont.body())
                            .foregroundStyle(AppColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    } label: {
                        Text("Session help")
                            .font(AppFont.fieldValue())
                            .foregroundStyle(AppColor.textPrimary)
                            .frame(minHeight: 32)
                    }
                    .tint(AppColor.textMuted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .raisedSurface()
                    .accessibilityIdentifier("stack.help")

                    if let error { InlineMessage(text: error) }

                    Text("Changes apply to the next session. New learning steps act at once, also in an open review; words keep their place.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(maxWidth: min(proxy.size.width, 820), alignment: .center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, mode.inset)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .pageBackground()
        }
    }

    // MARK: Languages

    private func languages(_ stack: VocabularyStack) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TitledGroup(title: "Languages") {
                SettingsRow(title: "Words", value: language(.learned, of: stack)?.nameInLine() ?? L10n.text("Choose")) { choosing = .learned }
                    .accessibilityIdentifier("stack.language.word")
                SettingsDivider(inset: 16)
                SettingsRow(title: "Translation", value: language(.translation, of: stack)?.nameInLine() ?? L10n.text("Choose")) { choosing = .translation }
                    .accessibilityIdentifier("stack.language.translation")
            }
            if app.services.topicSets.isOffered {
                Text("The AI helper, the translation and the voice need them.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func language(_ side: TopicSetRequestView.Side, of stack: VocabularyStack) -> TopicLanguage? {
        (side == .learned ? stack.wordLanguageCode : stack.translationLanguageCode).map(TopicLanguage.init(code:))
    }

    /// Never the same language twice: the other row takes what this one had.
    private func choose(_ language: TopicLanguage, for side: TopicSetRequestView.Side) {
        guard let stack else { return }
        app.services.topicSets.chose(language)
        var word = self.language(.learned, of: stack), translation = self.language(.translation, of: stack)
        if side == .learned {
            if translation == language { translation = word }
            word = language
        } else {
            if word == language { word = translation }
            translation = language
        }
        show(app.library.setLanguages(of: stack, word: word, translation: translation))
    }

    private func delete(_ mode: StackDeletionMode) {
        guard let stack else { return }
        app.haptics.warning()
        show(app.deleteStack(stack, mode: mode))
    }

    private func show(_ result: Result<Void, LibraryWriteError>) {
        if case .failure(let error) = result { self.error = error.localizedDescription } else { error = nil }
    }

    private func hero(_ stack: VocabularyStack, mode: AppMetrics.LayoutMode) -> some View {
        let learned = counts?.learnedCount ?? 0
        let total = counts?.savedCount ?? 0
        let due = counts?.dueCount ?? 0
        return AdaptiveRow(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(stack.displayName)
                    .font(AppFont.screenTitle())
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(total) saved · \(due) due today")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                Spacer(minLength: 0)
                // Over a review there is no way into another one.
                if !showsClose {
                    Button {
                        app.startReview(scopeID: stack.id)
                    } label: {
                        Text("Review due cards")
                            .font(AppFont.font(13, .semibold))
                            .foregroundStyle(AppColor.onAccent)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .frame(minHeight: 40)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(AppColor.accentStrong))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Review \(due) due cards in \(stack.displayName)")
                    if total > 0 {
                        Button("Cram") { app.startPractice(.stack(stack.id)) }
                            .font(AppFont.font(13, .semibold))
                            .foregroundStyle(AppColor.accentInk)
                            .buttonStyle(TapAreaStyle(pill: (AppColor.accentSoft, 14)))
                            .accessibilityIdentifier("stack.practice")
                    }
                }
            }
            Spacer(minLength: 0)
            ZStack {
                ProgressRing(
                    progress: .ratio(learned, of: total),
                    lineWidth: mode == .compact ? 8 : 10,
                    size: mode == .compact ? 88 : 140,
                    label: "\(learned) of \(total) learned"
                )
                VStack(spacing: 0) {
                    Text("\(due)")
                        .font(AppFont.font(mode == .compact ? 20 : 30, .semibold, upTo: mode == .compact ? 26 : 44))
                        .foregroundStyle(AppColor.textPrimary)
                        .monospacedDigit()
                    Text("due")
                        .font(AppFont.font(12, .regular, upTo: mode == .compact ? 13 : 20))
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: mode == .compact ? 52 : 112)
                }
            }
        }
        .padding(18)
        .raisedSurface()
    }

    private func directionRow(_ stack: VocabularyStack) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Card direction")
                .font(AppFont.fieldValue())
                .foregroundStyle(AppColor.textPrimary)
            Text("Choose which side appears first.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
            ChoiceBar(
                choices: CardPresentationOrder.allCases,
                selection: stack.presentationMode,
                title: \.title,
                accessibilityIdentifier: { $0 == .backFirst ? "stack.translationFirst" : "stack.direction.\($0.rawValue)" },
                fontSize: 12
            ) { order in
                app.haptics.selection()
                stack.presentationMode = order
                persist(stack)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func settingRow(
        title: String,
        detail: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        identifier: String
    ) -> some View {
        AdaptiveRow(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title))
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                Text(LocalizedStringKey(detail))
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            StepperCapsule(label: title, value: value, range: range, accessibilityIdentifier: identifier)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
    }

    private func rulesSummary(_ stack: VocabularyStack) -> String {
        let rules = stack.effectiveRules(global: app.preferences.preferences.rules)
        let ladder = RepeatLadder(rules: rules)
        return "\(ladder.count) · \(ladder.text(0)) → \(ladder.text(ladder.count - 1))"
    }

    private func persist(_ stack: VocabularyStack?) {
        guard let stack else { return }
        if case .failure(let error) = app.library.saveStackSettings(stack) {
            self.error = error.localizedDescription
        } else {
            error = nil
        }
    }
}
