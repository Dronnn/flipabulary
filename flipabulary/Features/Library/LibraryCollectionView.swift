import SwiftUI

/// The words of one collection. The learner leaves out what is not needed, corrects a translation and saves.
struct LibraryCollectionView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var draft: LibraryDraft
    @State private var saved: SavedTopicSet?

    /// The language stays as it is here, also when another window chooses a new one.
    init(collection: LibraryCollection, language: TopicLanguage) {
        _draft = State(initialValue: LibraryDraft(collection, into: language))
    }

    var body: some View {
        Group {
            if let saved {
                LibrarySavedView(saved: saved) { takeBack(saved) }
                    .toolbar(.hidden, for: .navigationBar)
            } else {
                LibraryWordsView(draft: draft, startsReview: startsReview) { save() }
            }
        }
        .pageBackground()
    }

    /// Nothing stands between a newcomer and the first card.
    private var startsReview: Bool { app.library.cards().isEmpty }

    private func save() {
        let startsReview = startsReview
        switch app.library.save(draft.words) {
        case .success(let set):
            app.haptics.success()
            draft.stop()
            if startsReview, set.now > 0 {
                app.showWords(stackID: set.stackID)
                app.startReview(scopeID: set.stackID)
            } else {
                saved = set
            }
        case .failure(let error):
            app.haptics.error()
            if case .missingStack = error { draft.put(into: nil) }
            app.router.showToast(error.localizedDescription)
        }
    }

    private func takeBack(_ set: SavedTopicSet) {
        let summary = ImportSummary(
            imported: set.count, skipped: 0, stacks: [set.stackName], stackIDs: [set.stackID], cardIDs: Set(set.cardIDs),
            newStackIDs: set.isNewStack ? [set.stackID] : []
        )
        // Another window may have put words into the new stack that wait for a translation.
        let fills = app.services.stackFills, isInUse = fills.holdsOthers(set.stackID, besides: summary.cardIDs)
        switch app.library.takeBack(summary, keeping: isInUse ? [set.stackID] : []) {
        case .success(let stayed):
            app.haptics.success()
            if app.library.stack(id: set.stackID) == nil { fills.stackIsGone(set.stackID, movedTo: nil) }
            app.dropMissingStack()
            if app.library.stack(id: set.stackID) == nil { draft.put(into: nil) }
            saved = nil
            app.router.showToast(stayed == 0 ? L10n.text("Everything is as it was.")
                : L10n.format("%lld words stay: they were changed or learned meanwhile.", stayed))
        case .failure(let error):
            app.haptics.error()
            app.router.showToast(error.localizedDescription)
        }
    }
}

// MARK: - The words

private struct LibraryWordsView: View {
    let draft: LibraryDraft
    let startsReview: Bool
    let save: () -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editing: TopicSet.Item?

    private var words: TopicSet { draft.words }
    private var isAllSaved: Bool { words.savedCount == words.items.count }
    private var isBusy: Bool { draft.state == .translating || draft.translated == 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                counts
                note
                GroupedSurface {
                    ForEach(words.items) { item in
                        row(item)
                        if item.id != words.items.last?.id { SettingsDivider(inset: 48) }
                    }
                }
                if draft.isTranslatedByDevice {
                    Text("Translated by Apple on this device. If something is wrong, tap the word.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        .navigationTitle(Text(verbatim: draft.collection.name))
        .navigationBarTitleDisplayMode(.large)
        .phoneTranslation(draft.translator)
        .onAppear {
            compare()
            // The rest of a collection goes where its first words went.
            draft.suggest(homeStack?.id)
            app.router.hasUnsavedCorrections = !draft.corrected.isEmpty
        }
        .onChange(of: draft.corrected) { app.router.hasUnsavedCorrections = !draft.corrected.isEmpty }
        .onLibraryChange(perform: compare)
        .task { await draft.begin() }
        .onDisappear {
            guard editing == nil else { return }
            draft.stop()
            app.router.hasUnsavedCorrections = false
        }
        .fullScreenCover(item: $editing) { item in
            TopicLineEditor(draft: item.line.draft, isNew: false, isWords: true) { draft.correct(item.id, to: $0); compare() }
                .environment(app)
        }
    }

    private var counts: some View {
        AdaptiveRow {
            Text(verbatim: countText)
                .font(AppFont.font(14, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .accessibilityIdentifier("library.count")
            Spacer(minLength: 0)
            if !isAllSaved, !isBusy {
                Button(words.chosen.isEmpty ? "Select all" : "Deselect all") {
                    app.haptics.selection()
                    draft.chooseAll(words.chosen.isEmpty)
                }
                .font(AppFont.font(14, .bold))
                .foregroundStyle(AppColor.accentStrong)
                .buttonStyle(TapAreaStyle())
                .accessibilityIdentifier("library.all")
            }
        }
    }

    private var countText: String {
        if isAllSaved { return L10n.format("You have all %lld words", words.items.count) }
        if words.savedCount > 0 { return L10n.format("%1$lld of %2$lld already saved", words.savedCount, words.items.count) }
        let all = L10n.format("%lld words", words.items.count)
        return isBusy ? all : all + ", " + L10n.format("%lld chosen", words.chosen.count)
    }

    // MARK: Translation by the device

    @ViewBuilder
    private var note: some View {
        switch draft.state {
        case .ready: EmptyView()
        case .needsLanguage:
            notice("square.and.arrow.down", "A language is needed for the translation", "Apple loads it once. Then it works without the internet.") {
                noteButton("Load", "library.load", draft.translate)
                inEnglish
            }
        case .translating:
            HStack(spacing: 12) {
                ProgressView()
                Text(verbatim: L10n.format("%1$lld of %2$lld translated", draft.translated, words.items.count))
                    .font(AppFont.font(15.5, .bold))
                    .foregroundStyle(AppColor.accentInk)
                Spacer(minLength: 0)
                noteButton("Cancel", "library.cancel", draft.stop)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 62)
            .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        case .notLoaded:
            notice("wifi.slash", "The language was not loaded", "Check the internet, or take the words with short explanations in English.") {
                noteButton("Try again", "library.again", draft.translate)
                inEnglish
            }
        case .unfinished:
            notice("arrow.uturn.backward", L10n.format("%lld words are not translated", draft.missing), "Tap a word to write the translation yourself.") {
                noteButton("Translate again", "library.again", draft.translate)
                if draft.translated == 0 { inEnglish }
            }
        case .impossible:
            notice("globe", "This device does not translate into this language", "You can take the words with short explanations in English.") { inEnglish }
        }
    }

    private var inEnglish: some View { noteButton("Explain in English", "library.english", draft.explainInEnglish) }

    private func notice(_ icon: String, _ title: String, _ text: String, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(15.5, .bold))
                    .foregroundStyle(AppColor.accentInk)
                Text(LocalizedStringKey(text))
                    .font(AppFont.font(13, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                AdaptiveRow(spacing: 20) { buttons() }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library.note")
    }

    private func noteButton(_ title: LocalizedStringKey, _ identifier: String, _ action: @escaping () -> Void) -> some View {
        Button(title) {
            app.haptics.selection()
            action()
        }
        .font(AppFont.font(14, .bold))
        .foregroundStyle(AppColor.accentStrong)
        .buttonStyle(TapAreaStyle())
        .accessibilityIdentifier(identifier)
    }

    // MARK: One word

    private func row(_ item: TopicSet.Item) -> some View {
        let isSaved = item.state == .saved, isMissing = item.line.translation.isEmpty
        return HStack(alignment: .top, spacing: 0) {
            Button {
                app.haptics.selection()
                draft.toggle(item.id)
            } label: {
                Image(systemName: item.isChosen || isSaved ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23))
                    .foregroundStyle(item.isChosen ? AppColor.accentStrong : AppColor.textMuted.opacity(0.5))
                    .frame(width: 48)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaved || isMissing)
            .accessibilityLabel(Text(verbatim: item.line.word))
            .accessibilityAddTraits(item.isChosen ? [.isToggle, .isSelected] : .isToggle)
            .accessibilityIdentifier("library.tick")
            Button { editing = item } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        word(item.line)
                        if !isMissing {
                            Text(verbatim: item.line.translation)
                                .font(AppFont.font(14, .regular))
                                .foregroundStyle(AppColor.textPrimary)
                        } else if draft.state == .unfinished {
                            Text("Without a translation")
                                .font(AppFont.font(14, .regular))
                                .foregroundStyle(AppColor.danger)
                        } else if draft.state == .translating || draft.state == .needsLanguage {
                            Capsule().fill(AppColor.accentSoft).frame(width: 90, height: 10).padding(.vertical, 4)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: draft.homes[item.id].map { L10n.format("Already in the stack “%@”", $0) } ?? item.line.example)
                            .font(AppFont.font(12.5, .regular))
                            .foregroundStyle(AppColor.textPrimary)
                        if draft.homes[item.id] == nil, !item.line.exampleTranslation.isEmpty {
                            Text(verbatim: item.line.exampleTranslation)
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
                    if !isSaved {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppColor.textMuted)
                            .accessibilityHidden(true)
                    }
                }
                .opacity(isSaved ? 0.5 : 1)
                .padding(.vertical, 10)
                .padding(.trailing, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaved)
            .accessibilityHint(isSaved ? "" : "Edit")
            .accessibilityIdentifier("library.row")
        }
    }

    private func word(_ line: TopicSetLine) -> Text {
        let word = Text(verbatim: line.word).font(AppFont.font(16, .bold)).foregroundStyle(AppColor.textPrimary)
        guard !line.phonetic.isEmpty else { return word }
        return Text("\(word)  \(Text(verbatim: line.phonetic).font(AppFont.font(13, .regular)).foregroundStyle(AppColor.textSecondary))" as LocalizedStringKey)
    }

    // MARK: Saving

    @ViewBuilder
    private var bottom: some View {
        let stacks = app.library.stacks(), stack = words.stackID.flatMap { id in stacks.first { $0.id == id } }
        VStack(spacing: 8) {
            if isAllSaved, let home = homeStack {
                PrimaryActionButton(title: L10n.format("Open the stack “%@”", home.displayName)) { app.showWords(stackID: home.id) }
                    .accessibilityIdentifier("library.open")
            } else {
                if let stack, hasOtherLanguages(stack) { InlineMessage(text: "This stack has words in other languages.", kind: .info) }
                Menu {
                    stackButton(newName, nil, isChosen: stack == nil)
                    Divider()
                    ForEach(stacks) { stackButton($0.displayName, $0.id, isChosen: $0.id == stack?.id) }
                } label: {
                    HStack(spacing: 6) {
                        Text("Stack").foregroundStyle(AppColor.textSecondary)
                        Spacer(minLength: 8)
                        Text(verbatim: stack?.displayName ?? newName)
                            .fontWeight(.bold)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                            .multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .font(AppFont.font(14, .regular))
                    .foregroundStyle(AppColor.accentStrong)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("library.stack")
                PrimaryActionButton(
                    title: startsReview ? L10n.text("Save and start the review") : L10n.format("Save %lld words", isBusy ? words.items.count : words.chosen.count),
                    isEnabled: !words.chosen.isEmpty && draft.state != .translating, action: save
                )
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("library.save")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, isAllSaved ? 10 : 0)
        .padding(.bottom, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(AppColor.page)
        .overlay(alignment: .top) { Rectangle().fill(AppColor.divider).frame(height: 1) }
    }

    private var newName: String { L10n.format("New: %@", app.library.unusedStackName(words.title)) }

    /// Where the saved words of this collection are, or the stack with its name.
    private var homeStack: VocabularyStack? {
        app.library.stack(named: Dictionary(grouping: draft.homes.values) { $0 }.max { $0.value.count < $1.value.count }?.key ?? "")
            .flatMap { isAllSaved || $0.displayName == words.title ? $0 : nil }
            ?? app.library.stack(named: words.title).flatMap { hasOtherLanguages($0) ? nil : $0 }
    }

    private func stackButton(_ name: String, _ id: UUID?, isChosen: Bool) -> some View {
        Button {
            app.haptics.selection()
            draft.put(into: id)
        } label: {
            if isChosen { Label(name, systemImage: "checkmark") } else { Text(verbatim: name) }
        }
    }

    private func hasOtherLanguages(_ stack: VocabularyStack) -> Bool { !stack.fits(words.request) }

    private func compare() {
        let cards = app.library.cards()
        draft.compare(with: cards.map { (CardDraft.Pair($0), $0.stack?.displayName ?? "") })
        // The stack may have been deleted meanwhile.
        if let id = words.stackID, app.library.stack(id: id) == nil { draft.put(into: nil) }
    }
}

// MARK: - Saved

private struct LibrarySavedView: View {
    let saved: SavedTopicSet
    let takeBack: () -> Void

    @Environment(AppEnvironment.self) private var app

    var body: some View {
        TopicSetNotice(icon: "checkmark", title: L10n.format("%lld words saved", saved.count), text: saved.text(.words), top: 90, isReadFirst: true) {
            if saved.now > 0 {
                PrimaryActionButton(title: "Start the review") { leave { app.startReview(scopeID: saved.stackID) } }
                    .accessibilityIdentifier("library.review")
            } else {
                PrimaryActionButton(title: "Show words") { leave {} }
                    .accessibilityIdentifier("library.show")
            }
            SecondaryActionButton(title: "Other collections") { _ = app.router.path.popLast() }
                .accessibilityIdentifier("library.more")
            TextLinkButton(title: "Undo saving", action: takeBack)
                .accessibilityIdentifier("library.undo")
        }
        .overlay(alignment: .topTrailing) {
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close") { leave {} }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .accessibilityIdentifier("library.close")
        }
    }

    private func leave(_ next: () -> Void) {
        // Another window may have deleted the stack.
        let stackID = app.existing(saved.stackID)
        app.showWords(stackID: stackID)
        if stackID != nil { next() }
    }
}
