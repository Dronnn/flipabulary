import SwiftUI
import SwiftData

/// The counts are taken again after every save and when the sets change.
private struct CountInput: Equatable {
    let version: Int
    let sets: [WidgetWordSet]
}

struct StacksView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.editMode) private var editMode
    @Query(sort: [
        SortDescriptor(\VocabularyStack.sortOrder),
        SortDescriptor(\VocabularyStack.createdAt)
    ]) private var stacks: [VocabularyStack]

    @State private var showCreateAlert = false
    @State private var newStackName = ""
    @State private var renameStack: VocabularyStack?
    @State private var renameText = ""
    @State private var deleteStack: VocabularyStack?
    @State private var error: String?
    @State private var isMergeMode = false
    @State private var mergeSelection: [UUID] = []
    @State private var showMergeNameAlert = false
    @State private var mergeName = ""
    @State private var pendingMergeName: String?
    @State private var showMergeDeletePrompt = false
    /// Counts by stack; nil until the first calculation is ready.
    @State private var displaysByID: [UUID: StackDisplayModel]?
    @State private var dataVersion = 0
    @State private var setEditor: WordSetEditing?
    @State private var setCounts: [UUID: Int] = [:]
    @State private var deletingSet: WidgetWordSet?
    private static let allStacksTileID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    private var isEditing: Bool { editMode?.wrappedValue.isEditing == true }
    private var hasWords: Bool { displaysByID?.values.contains { $0.savedCount > 0 } == true }
    private var canMerge: Bool { mergeSelection.count >= 2 }

    private var defaultStackName: String {
        stacks.first(where: \.isDefault)?.displayName ?? L10n.text(VocabularyStack.defaultName)
    }

    private func reloadCounts() {
        // A library that cannot be read right now keeps the counts on the screen.
        guard let displays = app.maintenance.stackDisplays() else { return }
        displaysByID = Dictionary(displays.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sets = app.preferences.preferences.widgetWordSets
        setCounts = Dictionary(sets.map { ($0.id, app.maintenance.wordCount(of: $0)) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        List {
            Section {
                Text(
                    LocalizedStringKey(
                        isMergeMode
                            ? "Select two or more stacks. Words that match in either direction are merged."
                            : "Stacks keep words and their practice settings together."
                    )
                )
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            Section {
                if !isMergeMode {
                    Button {
                        select(nil)
                    } label: {
                        StackRow(
                            name: L10n.text("All stacks"),
                            tileID: Self.allStacksTileID,
                            counts: displaysByID.map { all in
                                (all.values.reduce(0) { $0 + $1.savedCount }, all.values.reduce(0) { $0 + $1.dueCount })
                            },
                            isSelected: app.shownWordSet == nil && app.selectedStackID == nil
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(AppColor.surface)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 16 }
                }

                ForEach(stacks, id: \.id) { stack in
                    HStack(spacing: 0) {
                        Button {
                            if isMergeMode {
                                toggleMergeSelection(stack.id)
                            } else {
                                select(stack.id)
                            }
                        } label: {
                            StackRow(
                                name: stack.displayName,
                                tileID: stack.id,
                                counts: displaysByID.map { ($0[stack.id]?.savedCount ?? 0, $0[stack.id]?.dueCount ?? 0) },
                                isSelected: app.shownWordSet == nil && app.selectedStackID == stack.id,
                                isDefault: stack.isDefault,
                                isTaken: isMergeMode ? mergeSelection.contains(stack.id) : nil
                            )
                        }
                        .buttonStyle(.plain)
                        if !isMergeMode {
                            Button { openSettings(stack) } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppColor.textSecondary)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Settings for \(stack.displayName)")
                            .disabled(isEditing)
                            Menu {
                                Button("Rename") { beginRename(stack) }
                                Button("Settings") { openSettings(stack) }
                                Divider()
                                Button("Delete", role: .destructive) { deleteStack = stack }
                                    .disabled(stack.isDefault)
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppColor.textMuted)
                                    .frame(width: 36, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .disabled(isEditing)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(AppColor.surface)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 16 }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        if !isMergeMode {
                            Button { beginRename(stack) } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            .tint(AppColor.accent)
                            Button { openSettings(stack) } label: {
                                Label("Settings", systemImage: "slider.horizontal.3")
                            }
                            .tint(AppColor.accentStrong)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !isMergeMode && !stack.isDefault {
                            Button(role: .destructive) {
                                deleteStack = stack
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .onMove(perform: moveStacks)
                .moveDisabled(isMergeMode)
            }

            if !isMergeMode {
                Section {
                    actionRow("Ready words from the Library", detail: "English words with translations and examples", systemImage: "book") { app.router.push(.library) }
                        .accessibilityIdentifier("stacks.library")
                    actionRow("New stack", systemImage: "plus") {
                        newStackName = ""
                        showCreateAlert = true
                    }
                    .accessibilityIdentifier("stacks.add")
                    if hasWords {
                        actionRow("New stack from my words", detail: "Choose words from any stacks", systemImage: "square.3.layers.3d") { app.router.push(.newFromWords) }
                            .accessibilityIdentifier("stacks.fromWords")
                    }
                    if app.services.topicSets.isOffered {
                        actionRow("New stack by topic", detail: "The AI finds 20 words", systemImage: "sparkles") { app.openTopicSets(inNewStack: true) }
                            .accessibilityIdentifier("stacks.topic")
                    }
                    actionRow("From a list or a file", systemImage: "square.and.arrow.down") { app.router.push(.importExport) }
                        .accessibilityIdentifier("stacks.import")
                }
                .listRowBackground(AppColor.surface)
                .disabled(isEditing)

                WordSetsSection(isEditing: isEditing, counts: setCounts, editor: $setEditor, deleting: $deletingSet)

                Section {
                    actionRow("Merge stacks", systemImage: "arrow.triangle.merge", isMuted: stacks.count < 2, action: beginMergeMode)
                    .listRowBackground(AppColor.surface)
                    .disabled(stacks.count < 2 || isEditing)
                    .accessibilityIdentifier("stacks.merge")
                }
            }

            if let error {
                Section {
                    InlineMessage(text: error)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColor.page)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isMergeMode {
                mergeBar
            }
        }
        .wordSetEditor($setEditor, app: app)
        .confirmationDialog(
            "Delete word set?",
            isPresented: $deletingSet.isPresent(),
            titleVisibility: .visible,
            presenting: deletingSet
        ) { set in
            Button("Delete", role: .destructive) {
                app.haptics.warning()
                app.library.deleteWordSet(set.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { set in
            Text(verbatim: set.name)
        }
        .task(id: CountInput(version: dataVersion, sets: app.preferences.preferences.widgetWordSets)) { reloadCounts() }
        .onLibraryChange {
            dataVersion += 1
        }
        .navigationTitle("Stacks")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if !isMergeMode {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
        }
        .alert("New stack", isPresented: $showCreateAlert) {
            TextField("Stack name", text: $newStackName)
            Button("Create") { createStack() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Give the stack a short name.")
        }
        .alert("Merge stacks", isPresented: $showMergeNameAlert) {
            TextField("Stack name", text: $mergeName)
            Button("Continue") { continueMerge() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose a name for the merged stack.")
        }
        .confirmationDialog(
            "Keep original stacks?",
            isPresented: $showMergeDeletePrompt,
            titleVisibility: .visible
        ) {
            Button("Delete originals", role: .destructive) { performMerge(deleteOriginals: true) }
            Button("Keep originals") { performMerge(deleteOriginals: false) }
            Button("Cancel", role: .cancel) { pendingMergeName = nil }
        } message: {
            Text("The merged stack keeps one copy of matching words. “\(defaultStackName)” is never deleted.")
        }
        .alert("Rename stack", isPresented: $renameStack.isPresent()) {
            TextField("Stack name", text: $renameText)
            Button("Rename") { performRename() }
            Button("Cancel", role: .cancel) { renameStack = nil }
        }
        .confirmationDialog(
            "Delete \(deleteStack?.displayName ?? "stack")?",
            isPresented: $deleteStack.isPresent(),
            titleVisibility: .visible
        ) {
            Button("Move words to “\(defaultStackName)”") { performDelete(.moveCardsToDefault) }
            Button("Delete words too", role: .destructive) { performDelete(.deleteCards) }
            Button("Cancel", role: .cancel) { deleteStack = nil }
        } message: {
            Text("This permanently removes the stack. Choose what happens to its words.")
        }
    }

    private func actionRow(
        _ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, systemImage: String, isMuted: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isMuted ? AppColor.textMuted : AppColor.accentStrong)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(AppFont.font(15, .semibold))
                        .foregroundStyle(isMuted ? AppColor.textMuted : AppColor.textPrimary)
                    if let detail {
                        Text(detail)
                            .font(AppFont.font(12.5, .regular))
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    private var mergeBar: some View {
        HStack(spacing: 12) {
            Button("Cancel") {
                endMergeMode()
            }
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(AppColor.textSecondary)
            .buttonStyle(TapAreaStyle())
            .accessibilityIdentifier("stacks.merge.cancel")

            Spacer(minLength: 8)

            Text("\(mergeSelection.count) selected")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .monospacedDigit()

            Button {
                beginMergeNamePrompt()
            } label: {
                Text("Merge")
                    .font(AppFont.font(14, .semibold))
                    .foregroundStyle(canMerge ? AppColor.onAccent : AppColor.textMuted)
                    .padding(.horizontal, 18)
                    .frame(height: 40)
                    .background(Capsule().fill(canMerge ? AppColor.accentStrong : AppColor.surface))
                    .overlay(
                        Capsule().stroke(canMerge ? Color.clear : AppColor.divider, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canMerge)
            .accessibilityIdentifier("stacks.merge.action")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(AppColor.page)
        .overlay(alignment: .top) {
            Rectangle().fill(AppColor.divider).frame(height: 1)
        }
    }

    private func select(_ id: UUID?) {
        guard !isEditing else { return }
        app.haptics.selection()
        app.selectedStackID = id
        app.router.popToRoot()
    }

    private func openSettings(_ stack: VocabularyStack) {
        app.router.push(.stackSettings(stack.id))
    }

    private func beginRename(_ stack: VocabularyStack) {
        renameStack = stack
        renameText = stack.displayName
    }

    private func beginMergeMode() {
        guard stacks.count >= 2, !isEditing else { return }
        isMergeMode = true
        mergeSelection = []
        error = nil
        app.haptics.selection()
    }

    private func endMergeMode() {
        isMergeMode = false
        mergeSelection = []
        pendingMergeName = nil
        showMergeDeletePrompt = false
    }

    private func toggleMergeSelection(_ id: UUID) {
        if let index = mergeSelection.firstIndex(of: id) {
            mergeSelection.remove(at: index)
        } else {
            mergeSelection.append(id)
        }
        app.haptics.selection()
    }

    private func beginMergeNamePrompt() {
        guard canMerge else { return }
        mergeName = app.library.unusedStackName(L10n.text("Merged stack"))
        showMergeNameAlert = true
    }

    private func continueMerge() {
        let name = mergeName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            app.router.showToast("Enter a stack name.")
            return
        }
        pendingMergeName = name
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard pendingMergeName != nil else { return }
            showMergeDeletePrompt = true
        }
    }

    private func performMerge(deleteOriginals: Bool) {
        guard let name = pendingMergeName else { return }
        switch app.library.mergeStacks(mergeSelection, named: name, deleteOriginals: deleteOriginals) {
        case .success(let result):
            if deleteOriginals {
                // The first stack always stays.
                for id in mergeSelection where app.library.stack(id: id) == nil { app.services.stackFills.stackIsGone(id, movedTo: result.stack.id) }
            }
            app.selectedStackID = result.stack.id
            app.haptics.success()
            endMergeMode()
            error = nil
            app.router.showToast("Stacks merged.")
        case .failure(let error):
            self.error = error.localizedDescription
            app.haptics.error()
            pendingMergeName = nil
        }
    }

    private func moveStacks(from source: IndexSet, to destination: Int) {
        var orderedIDs = stacks.map(\.id)
        orderedIDs.move(fromOffsets: source, toOffset: destination)
        switch app.library.reorderStacks(orderedIDs) {
        case .success:
            app.haptics.selection()
            error = nil
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }

    private func createStack() {
        switch app.library.createStack(named: newStackName) {
        case .success(let stack):
            app.selectedStackID = stack.id
            app.haptics.success()
            error = nil
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }

    private func performRename() {
        guard let stack = renameStack else { return }
        switch app.library.renameStack(stack, to: renameText) {
        case .success:
            renameStack = nil
            app.haptics.success()
            error = nil
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }

    private func performDelete(_ mode: StackDeletionMode) {
        guard let stack = deleteStack else { return }
        switch app.deleteStack(stack, mode: mode) {
        case .success:
            deleteStack = nil
            app.haptics.warning()
            error = nil
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }
}
