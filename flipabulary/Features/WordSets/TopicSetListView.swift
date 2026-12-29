import SwiftUI

/// What the AI has chosen. The learner keeps what is wanted, corrects a word or adds an own one.
struct TopicSetListView: View {
    let close: () -> Void
    let save: () -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editing: Editing?
    @State private var isRenaming = false
    @State private var name = ""

    private struct Editing: Identifiable {
        /// Nil for a new line.
        var itemID: UUID?
        var draft: CardDraft
        let id = UUID()
    }

    private var sets: TopicSets { app.services.topicSets }

    var body: some View {
        // Gone for a moment while the next screen comes in.
        if let set = sets.unsaved { content(set) }
    }

    private func content(_ set: TopicSet) -> some View {
        let isWords = set.request.kind == .words
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if dynamicTypeSize.isAccessibilitySize { header(set) }
                if dynamicTypeSize.isAccessibilitySize { madeByAI(isWords).padding(.bottom, 10) }
                GroupedSurface {
                    ForEach(set.items) { item in
                        row(item)
                        SettingsDivider(inset: 48)
                    }
                    ActionRow(title: isWords ? "Add your own word" : "Add your own phrase", systemImage: "plus") {
                        editing = Editing(draft: CardDraft())
                    }
                    .accessibilityIdentifier("topic.add")
                }
                if !isWords, set.found < 20 {
                    Text(verbatim: L10n.format("The topic is narrow, %lld phrases were found. Try a wider one if you need more.", set.found))
                        .font(AppFont.font(13, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 14)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // It stays while the list moves; in the largest type it leaves the room to the words.
            if !dynamicTypeSize.isAccessibilitySize {
                header(set)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .background(AppColor.page)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom(set) }
        .onAppear(perform: compare)
        .onLibraryChange(perform: compare)
        .alert("Stack name", isPresented: $isRenaming) {
            TextField("Stack name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Done") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { sets.unsaved?.title = String(name.prefix(60)) }
            }
        }
        .fullScreenCover(item: $editing) { editing in
            TopicLineEditor(draft: editing.draft, isNew: editing.itemID == nil, isWords: isWords) { draft in
                change(editing.itemID, to: draft)
            }
            .environment(app)
        }
    }

    private func header(_ set: TopicSet) -> some View {
        // The name is that of a new stack; words for one that exists need none.
        let hasStack = set.isPlaceFixed && set.stackID != nil
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Button {
                    name = set.title
                    isRenaming = true
                } label: {
                    HStack(spacing: 10) {
                        Text(verbatim: set.title)
                            .font(AppFont.font(28, .bold, relativeTo: .title))
                            .foregroundStyle(AppColor.textPrimary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .multilineTextAlignment(.leading)
                        if !hasStack {
                            Image(systemName: "pencil")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(AppColor.accentStrong)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(hasStack)
                .accessibilityHint(hasStack ? "" : "Rename")
                .accessibilityIdentifier("topic.title")
                Spacer(minLength: 12)
                CircleIconButton(systemName: "xmark", accessibilityLabel: "Close", action: close)
                    .accessibilityIdentifier("topic.close")
            }
            .padding(.top, 6)
            AdaptiveRow {
                Text(verbatim: countText(set))
                    .font(AppFont.font(13, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .accessibilityIdentifier("topic.count")
                Spacer(minLength: 0)
                Button(set.chosen.isEmpty ? "Select all" : "Deselect all") { chooseAll(set.chosen.isEmpty) }
                    .font(AppFont.font(13, .semibold))
                    .foregroundStyle(AppColor.accentStrong)
                    .buttonStyle(TapAreaStyle())
                    .accessibilityIdentifier("topic.all")
            }
        }
    }

    private func countText(_ set: TopicSet) -> String {
        guard set.savedCount == 0 else {
            return L10n.format("%lld new", set.items.count - set.savedCount) + ", " + L10n.format("%lld already saved", set.savedCount)
        }
        return L10n.format(set.request.kind == .words ? "%lld words" : "%lld phrases", set.items.count)
            + ", " + L10n.format("%lld chosen", set.chosen.count)
    }

    private func row(_ item: TopicSet.Item) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Button {
                app.haptics.selection()
                update(item.id) { $0.isChosen.toggle() }
            } label: {
                Image(systemName: item.isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23))
                    .foregroundStyle(item.isChosen ? AppColor.accentStrong : AppColor.textMuted.opacity(0.5))
                    .frame(width: 48)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: item.line.word))
            .accessibilityAddTraits(item.isChosen ? [.isToggle, .isSelected] : .isToggle)
            .accessibilityIdentifier("topic.tick")
            Button {
                editing = Editing(itemID: item.id, draft: item.line.draft)
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: item.line.word)
                            .font(AppFont.font(16, .bold))
                            .foregroundStyle(AppColor.textPrimary)
                        Text(verbatim: item.line.translation)
                            .font(AppFont.font(14, .regular))
                            .foregroundStyle(AppColor.textPrimary)
                        if !item.line.example.isEmpty {
                            Text(verbatim: item.line.example)
                                .font(AppFont.font(12.5, .regular))
                                .foregroundStyle(AppColor.textSecondary)
                        }
                        if item.state == .otherMeaning {
                            Text("You have this word with another translation.")
                                .font(AppFont.caption())
                                .foregroundStyle(AppColor.accentInk)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if item.state == .saved {
                        Text("already saved")
                            .font(AppFont.font(11, .semibold))
                            .foregroundStyle(AppColor.success)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(AppColor.success.opacity(0.14), in: Capsule())
                    }
                }
                .opacity(item.isChosen ? 1 : 0.5)
                .padding(.vertical, 12)
                .padding(.trailing, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit")
            .accessibilityIdentifier("topic.row")
        }
    }

    private func bottom(_ set: TopicSet) -> some View {
        let isWords = set.request.kind == .words
        let stacks = app.library.stacks()
        let stack = set.stackID.flatMap { id in stacks.first { $0.id == id } }
        return VStack(spacing: 8) {
            if !dynamicTypeSize.isAccessibilitySize { madeByAI(isWords) }
            if let stack, !stack.fits(set.request) {
                InlineMessage(text: "This stack has words in other languages.", kind: .info)
            }
            if set.isPlaceFixed {
                stackRow(stack?.displayName ?? L10n.format("New: %@", set.title), isFixed: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("topic.stack.fixed")
            } else {
                Menu {
                    stackButton(L10n.format("New: %@", set.title), id: nil, isChosen: stack == nil)
                        .accessibilityIdentifier("topic.stack.new")
                    Divider()
                    ForEach(stacks) { stackButton($0.displayName, id: $0.id, isChosen: $0.id == stack?.id) }
                } label: {
                    stackRow(stack?.displayName ?? L10n.format("New: %@", set.title), isFixed: false)
                }
                .accessibilityIdentifier("topic.stack")
            }
            PrimaryActionButton(
                title: L10n.format(isWords ? "Save %lld words" : "Save %lld phrases", set.chosen.count),
                isEnabled: !set.chosen.isEmpty, action: save
            )
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("topic.save")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(AppColor.page)
        .overlay(alignment: .top) { Rectangle().fill(AppColor.divider).frame(height: 1) }
    }

    private func stackRow(_ name: String, isFixed: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up")
                .foregroundStyle(AppColor.accentStrong)
            Text(isFixed ? "To the stack" : "Stack")
                .font(AppFont.font(15, .semibold))
                .foregroundStyle(AppColor.textPrimary)
            Spacer(minLength: 8)
            Text(verbatim: name)
                .font(AppFont.font(14, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(.trailing)
            if !isFixed {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
        .contentShape(Rectangle())
    }

    /// In the largest type it stands above the list, so that the words keep their room.
    private func madeByAI(_ isWords: Bool) -> some View {
        Text(isWords ? "Chosen by AI. If something is wrong, tap the word." : "Chosen by AI. If something is wrong, tap the phrase.")
            .font(AppFont.caption())
            .foregroundStyle(AppColor.textSecondary)
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .center)
    }

    private func stackButton(_ name: String, id: UUID?, isChosen: Bool) -> some View {
        Button {
            app.haptics.selection()
            sets.unsaved?.stackID = id
        } label: {
            if isChosen { Label(name, systemImage: "checkmark") } else { Text(verbatim: name) }
        }
    }

    // MARK: Changes

    private func compare() {
        guard var set = sets.unsaved else { return }
        set.compare(with: app.library.savedPairs)
        // The stack may have been deleted meanwhile.
        if let id = set.stackID, app.library.stack(id: id) == nil { set.stackID = nil }
        if set != sets.unsaved { sets.unsaved = set }
    }

    private func update(_ id: UUID, _ change: (inout TopicSet.Item) -> Void) {
        guard var set = sets.unsaved, let index = set.items.firstIndex(where: { $0.id == id }) else { return }
        change(&set.items[index])
        sets.unsaved = set
    }

    private func chooseAll(_ isChosen: Bool) {
        guard var set = sets.unsaved else { return }
        app.haptics.selection()
        // Saved ones only when there is nothing else: they may be wanted in another stack.
        let hasNew = set.items.contains { $0.state != .saved }
        for index in set.items.indices { set.items[index].isChosen = isChosen && (!hasNew || set.items[index].state != .saved) }
        sets.unsaved = set
    }

    /// Nil takes the line out of the set.
    private func change(_ id: UUID?, to draft: CardDraft?) {
        guard var set = sets.unsaved else { return }
        // The same word with the same translation is saved once: what was written last by hand is the one that counts.
        if let draft { set.items.removeAll { $0.id != id && $0.line.draft.pair == draft.pair } }
        if let id, let index = set.items.firstIndex(where: { $0.id == id }) {
            if let draft {
                var draft = draft
                // The transcription belongs to the word that came.
                if draft.trimmedWord != set.items[index].line.word { draft.phonetic = "" }
                set.items[index].line = TopicSetLine(draft)
                set.items[index].isChosen = true
            } else {
                let item = set.items.remove(at: index), request = set.request
                app.router.showToast(L10n.format("“%@” is taken out.", item.line.word), action: ToastAction(title: "Undo") {
                    guard sets.unsaved?.request == request, let count = sets.unsaved?.items.count else { return }
                    sets.unsaved?.items.insert(item, at: min(index, count))
                    compare()
                })
            }
        } else if let draft {
            set.items.append(TopicSet.Item(line: TopicSetLine(draft)))
        }
        sets.unsaved = set
        compare()
    }
}

// MARK: - One word

/// The fields of the word editor, without the parts that belong to a saved card.
struct TopicLineEditor: View {
    @State var draft: CardDraft
    let isNew: Bool
    let isWords: Bool
    var removeTitle: LocalizedStringKey = "Take out of the set"
    let done: (CardDraft?) -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var showsErrors = false
    /// As it was opened.
    @State private var original: CardDraft?
    @State private var asksToClose = false

    private var hasChanges: Bool { original.map { $0 != draft } ?? false }
    private var validation: CardValidation { draft.validateBasic(stackExists: true) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    GroupedSurface {
                        field(isWords ? "Word" : "Phrase", $draft.word, validation.wordError, isMain: true, "topic.edit.word")
                        DictionaryButton(word: draft.trimmedWord)
                        SettingsDivider()
                        field("Example", $draft.sourceExample, validation.sourceExampleError, "topic.edit.example")
                        SettingsDivider()
                        field("Translation", $draft.translation, validation.translationError, isMain: true, "topic.edit.translation")
                        SettingsDivider()
                        field("Translated example", $draft.translatedExample, validation.translatedExampleError, "topic.edit.translatedExample")
                    }
                    if !isNew {
                        Button(role: .destructive) {
                            app.haptics.warning()
                            done(nil)
                            dismiss()
                        } label: {
                            Label(removeTitle, systemImage: "trash")
                                .font(AppFont.font(15, .semibold))
                                .foregroundStyle(AppColor.danger)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(AppColor.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("topic.edit.remove")
                    }
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                if original == nil { original = draft }
                app.router.hasUnsavedLine = hasChanges
            }
            .onChange(of: hasChanges) { app.router.hasUnsavedLine = hasChanges }
            .onDisappear { app.router.hasUnsavedLine = false }
            .pageBackground()
            .navigationTitle(L10n.text(isNew ? (isWords ? "New word" : "New phrase") : (isWords ? "Edit word" : "Edit phrase")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") { if hasChanges { asksToClose = true } else { dismiss() } }
                        .accessibilityIdentifier("topic.edit.close")
                        .confirmationDialog("Close without saving?", isPresented: $asksToClose, titleVisibility: .visible) {
                            Button("Discard the changes", role: .destructive) { dismiss() }
                            Button("Keep editing", role: .cancel) { }
                        }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        guard validation.isValid else {
                            showsErrors = true
                            let error = [validation.wordError, validation.translationError, validation.sourceExampleError, validation.translatedExampleError]
                                .compactMap { $0 }.first
                            if let error { AccessibilityNotification.Announcement(L10n.text(error)).post() }
                            return app.haptics.error()
                        }
                        done(draft)
                        dismiss()
                    }
                    .accessibilityIdentifier("topic.edit.done")
                }
            }
        }
    }

    private func field(
        _ label: String, _ text: Binding<String>, _ error: String?, isMain: Bool = false, _ identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(LocalizedStringKey(label))
                .font(AppFont.sectionLabel())
                .foregroundStyle(AppColor.textSecondary)
            TextField("", text: text, axis: .vertical)
                .font(AppFont.font(17, isMain ? .semibold : .regular))
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1...5)
                .accessibilityLabel(Text(LocalizedStringKey(label)))
                .accessibilityIdentifier(identifier)
            if showsErrors, let error {
                Text(verbatim: error)
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.danger)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension VocabularyStack {
    /// False when its words are known to be in other languages.
    func fits(_ request: TopicSetRequest) -> Bool {
        ![(wordLanguageCode, request.learned), (translationLanguageCode, request.translation)].contains { code, language in
            code.map { TopicLanguage(code: $0) != language } ?? false
        }
    }
}
