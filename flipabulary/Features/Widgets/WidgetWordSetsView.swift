import SwiftUI

struct WidgetWordSetEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    let setID: UUID

    @State private var name = ""
    @State private var cardIDs: [UUID] = []
    @State private var rows: [WordSetRow] = []
    /// The set as this screen last read or saved it. Nil until it is read.
    @State private var stored: WidgetWordSet?
    @State private var isPicking = false
    @State private var asksToDelete = false

    private var savedName: String { name.nonBlank ?? L10n.text("Word set") }

    var body: some View {
        List {
            Group {
                Section {
                    HStack {
                        Text("Name")
                            .foregroundStyle(AppColor.textPrimary)
                        Spacer()
                        TextField("Word set", text: $name)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .onSubmit(persist)
                    }
                }
                Section {
                    if rows.isEmpty {
                        Text("No words in this set yet.")
                            .font(AppFont.body())
                            .foregroundStyle(AppColor.textSecondary)
                    } else {
                        ForEach(rows) { $0 }
                            .onMove { offsets, target in change { $0.move(fromOffsets: offsets, toOffset: target) } }
                            .onDelete { offsets in change { $0.remove(atOffsets: offsets) } }
                    }
                } header: {
                    Text("Words")
                } footer: {
                    Text("Drag words to reorder. Each widget can use a different set. Changes are saved at once.")
                }
                Section {
                    Button("Add words", systemImage: "plus") { isPicking = true }
                        .accessibilityIdentifier("widget.set.addWords")
                }
                Section {
                    Button("Delete word set", role: .destructive) { asksToDelete = true }
                        .accessibilityIdentifier("widget.set.delete")
                }
            }
            .listRowBackground(AppColor.surface)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColor.page)
        .navigationTitle(savedName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .confirmationDialog("Delete word set?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                app.haptics.warning()
                app.deleteWordSet(setID)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $isPicking) {
            readWords()
            persist()
        } content: {
            NavigationStack { WidgetWordPickerView(picked: $cardIDs) }
                .environment(app)
        }
        .task { load() }
        .onDisappear(perform: persist)
    }

    private func load() {
        guard stored == nil else { return }
        guard let set = app.preferences.preferences.widgetWordSet(id: setID) else { return dismiss() }
        name = set.name
        cardIDs = set.cardIDs
        readWords()
        stored = WidgetWordSet(id: setID, name: savedName, cardIDs: cardIDs)
    }

    /// Deleted words leave the set. A library that cannot be read leaves the set as it is.
    private func readWords() {
        guard let cards = try? app.library.cards(ids: cardIDs) else { return }
        rows = cards.map { card in
            WordSetRow(
                id: card.id, word: card.word, translation: card.translation,
                stackName: card.stack?.displayName ?? L10n.text(VocabularyStack.defaultName)
            )
        }
        cardIDs = rows.map(\.id)
    }

    private func change(_ edit: (inout [WordSetRow]) -> Void) {
        edit(&rows)
        cardIDs = rows.map(\.id)
    }

    private func persist() {
        // The same set can be open in a second iPad window. Only what was changed here may be written.
        var preferences = app.preferences.preferences
        guard let stored, let index = preferences.widgetWordSets.firstIndex(where: { $0.id == setID }) else { return }
        if savedName != stored.name { preferences.widgetWordSets[index].name = savedName }
        if cardIDs != stored.cardIDs {
            cardIDs = WidgetWordSet.merge(
                edited: cardIDs, base: stored.cardIDs, latest: preferences.widgetWordSets[index].cardIDs
            )
            readWords()
            preferences.widgetWordSets[index].cardIDs = cardIDs
        }
        self.stored = WidgetWordSet(id: setID, name: savedName, cardIDs: cardIDs)
        guard preferences != app.preferences.preferences else { return }
        app.preferences.preferences = preferences
        app.maintenance.publishSnapshot()
    }
}

private struct WordSetRow: View, Identifiable {
    let id: UUID
    let word: String
    let translation: String
    var stackName: String?
    /// Nil where nothing is chosen.
    var isPicked: Bool?

    var body: some View {
        HStack(spacing: 12) {
            InitialTile(word: word, id: id, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: word)
                    .font(AppFont.font(15, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(verbatim: translation)
                    .font(AppFont.font(12, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                if let stackName {
                    Text(verbatim: stackName)
                        .font(AppFont.font(10, .medium))
                        .foregroundStyle(AppColor.accentStrong)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if let isPicked {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(isPicked ? AppColor.accentStrong : AppColor.textMuted)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

struct WidgetWordPickerView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss

    @Binding var picked: [UUID]
    @State private var search = ""
    @State private var editorTarget: EditorTarget?
    @State private var dataVersion = 0
    /// The stacks by name, their words by the alphabet. Nil until the library is read.
    @State private var stacks: [(name: String, entries: [CardListIndex.Entry])]?

    private var shown: [(name: String, entries: [CardListIndex.Entry])] {
        let query = SearchNormalizer.normalize(search)
        guard !query.isEmpty else { return stacks ?? [] }
        let key = Data(query.utf8)
        return (stacks ?? []).compactMap { stack in
            if SearchNormalizer.normalize(stack.name).contains(query) { return stack }
            let found = stack.entries.filter { $0.matches(key) }
            return found.isEmpty ? nil : (stack.name, found)
        }
    }

    var body: some View {
        let shown = shown, chosen = Set(picked)
        List {
            Group {
                ForEach(shown, id: \.name) { stack in
                    Section(stack.name) {
                        ForEach(stack.entries, id: \.card.id) { entry in
                            let card = entry.card, isPicked = chosen.contains(card.id)
                            Button {
                                if isPicked { picked.removeAll { $0 == card.id } } else { picked.append(card.id) }
                            } label: {
                                WordSetRow(id: card.id, word: card.word, translation: card.translation, isPicked: isPicked)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isPicked ? .isSelected : [])
                        }
                    }
                }
            }
            .listRowBackground(AppColor.surface)
        }
        .overlay {
            if stacks != nil, shown.isEmpty {
                ContentUnavailableView {
                    Label(search.isEmpty ? "No words available" : "No matches", systemImage: "text.book.closed")
                } description: {
                    if search.isEmpty { Text("Add words in Flipabulary first, then come back to build this set.") }
                } actions: {
                    Button("New word", action: addWord)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColor.page)
        .searchable(text: $search, prompt: "Search words")
        .task(id: dataVersion) { await load() }
        .onLibraryChange { dataVersion += 1 }
        .navigationTitle("Add words")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New word", systemImage: "plus", action: addWord)
            }
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .fullScreenCover(item: $editorTarget) { target in
            CardEditorView(target: target) { card in
                if !picked.contains(card.id) { picked.append(card.id) }
            }
            .environment(app)
        }
    }

    private func addWord() {
        editorTarget = .new(stackID: app.selectedStackID ?? app.library.defaultStack()?.id)
    }

    private func load() async {
        guard let index = await app.library.buildListIndex(rules: app.preferences.preferences.rules) else { return }
        let sorted = await Task.detached(priority: .userInitiated) {
            Dictionary(grouping: index.entries, by: \.card.stackName)
                .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
                .map { name, entries in
                    (name: name, entries: entries.sorted { $0.card.word.localizedStandardCompare($1.card.word) == .orderedAscending })
                }
        }.value
        if !Task.isCancelled { stacks = sorted }
    }
}
