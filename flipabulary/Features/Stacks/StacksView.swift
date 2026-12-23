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
                        stackRow(
                            name: L10n.text("All stacks"),
                            saved: displaysByID?.values.reduce(0) { $0 + $1.savedCount },
                            due: displaysByID?.values.reduce(0) { $0 + $1.dueCount },
                            isSelected: app.shownWordSet == nil && app.selectedStackID == nil,
                            tileID: Self.allStacksTileID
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
                            stackRow(
                                name: stack.displayName,
                                saved: displaysByID.map { $0[stack.id]?.savedCount ?? 0 },
                                due: displaysByID.map { $0[stack.id]?.dueCount ?? 0 },
                                isSelected: app.shownWordSet == nil && app.selectedStackID == stack.id,
                                isDefault: stack.isDefault,
                                tileID: stack.id,
                                mergeSelected: isMergeMode ? mergeSelection.contains(stack.id) : nil
                            )
                        }
                        .buttonStyle(.plain)
                        if !isMergeMode {
                            Button {
                                app.router.push(.stackSettings(stack.id))
                            } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppColor.textSecondary)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Settings for \(stack.displayName)")
                            .disabled(isEditing)
                            Menu {
                                Button("Rename") {
                                    renameStack = stack
                                    renameText = stack.displayName
                                }
                                Button("Settings") { app.router.push(.stackSettings(stack.id)) }
                                Divider()
                                Button("Delete", role: .destructive) { deleteStack = stack }
                                    .disabled(stack.isDefault)
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppColor.textMuted)
                                    .frame(width: 36, height: 44)
                            }
                            .disabled(isEditing)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(AppColor.surface)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 16 }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        if !isMergeMode {
                            Button {
                                renameStack = stack
                                renameText = stack.displayName
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                            .tint(AppColor.accent)
                            Button {
                                app.router.push(.stackSettings(stack.id))
                            } label: {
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
                    Button {
                        newStackName = ""
                        showCreateAlert = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus")
                            Text("New stack")
                        }
                        .font(AppFont.font(15, .semibold))
                        .foregroundStyle(AppColor.accentStrong)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(AppColor.surface)
                    .disabled(isEditing)
                    .accessibilityIdentifier("stacks.add")
                }

                WordSetsSection(isEditing: isEditing, counts: setCounts, editor: $setEditor, deleting: $deletingSet)

                Section {
                    Button {
                        beginMergeMode()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.triangle.merge")
                            Text("Merge stacks")
                        }
                        .font(AppFont.font(15, .semibold))
                        .foregroundStyle(stacks.count >= 2 ? AppColor.accentStrong : AppColor.textMuted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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
            isPresented: Binding(get: { deletingSet != nil }, set: { if !$0 { deletingSet = nil } }),
            titleVisibility: .visible,
            presenting: deletingSet
        ) { set in
            Button("Delete", role: .destructive) {
                app.haptics.warning()
                app.deleteWordSet(set.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { set in
            Text(verbatim: set.name)
        }
        .task(id: CountInput(version: dataVersion, sets: app.preferences.preferences.widgetWordSets)) { reloadCounts() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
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
        .alert("Rename stack", isPresented: Binding(
            get: { renameStack != nil },
            set: { if !$0 { renameStack = nil } }
        )) {
            TextField("Stack name", text: $renameText)
            Button("Rename") { performRename() }
            Button("Cancel", role: .cancel) { renameStack = nil }
        }
        .confirmationDialog(
            "Delete \(deleteStack?.displayName ?? "stack")?",
            isPresented: Binding(
                get: { deleteStack != nil },
                set: { if !$0 { deleteStack = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Move words to “\(defaultStackName)”") { performDelete(.moveCardsToDefault) }
            Button("Delete words too", role: .destructive) { performDelete(.deleteCards) }
            Button("Cancel", role: .cancel) { deleteStack = nil }
        } message: {
            Text("This permanently removes the stack. Choose what happens to its words.")
        }
    }

    private var mergeBar: some View {
        HStack(spacing: 12) {
            Button("Cancel") {
                endMergeMode()
            }
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(AppColor.textSecondary)
            .frame(minHeight: 44)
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
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(AppColor.page)
        .overlay(alignment: .top) {
            Rectangle().fill(AppColor.divider).frame(height: 1)
        }
    }

    private func stackRow(
        name: String,
        saved: Int?,
        due: Int?,
        isSelected: Bool,
        isDefault: Bool = false,
        tileID: UUID,
        mergeSelected: Bool? = nil
    ) -> some View {
        HStack(spacing: 12) {
            if let mergeSelected {
                Image(systemName: mergeSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(mergeSelected ? AppColor.accentStrong : AppColor.textMuted)
            }
            InitialTile(word: name, id: tileID, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                if isDefault {
                    // The badge goes under the name in languages where the two do not fit in one line.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            stackName(name)
                            defaultBadge
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            stackName(name)
                            defaultBadge
                        }
                    }
                } else {
                    stackName(name)
                }
                Text("\(saved ?? 0) saved · \(due ?? 0) due")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(2)
                    .opacity(saved == nil ? 0 : 1)
            }
            .padding(.vertical, 8)
            Spacer()
            if isSelected && mergeSelected == nil {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(AppColor.accentStrong)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(saved == nil ? Text(name) : Text("\(name), \(saved ?? 0) saved, \(due ?? 0) due"))
        .accessibilityAddTraits(isSelected && mergeSelected == nil ? .isSelected : [])
    }

    private func stackName(_ name: String) -> some View {
        Text(name)
            .font(AppFont.fieldValue())
            .foregroundStyle(AppColor.textPrimary)
            .lineLimit(1)
    }

    private var defaultBadge: some View {
        Text("DEFAULT")
            .font(AppFont.font(8, .semibold))
            .tracking(0.8)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(AppColor.accentInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(AppColor.accentSoft, in: Capsule())
    }

    private func select(_ id: UUID?) {
        guard !isEditing else { return }
        app.haptics.selection()
        app.selectedStackID = id
        app.router.popToRoot()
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
        let id = stack.id
        switch app.library.deleteStack(stack, mode: mode) {
        case .success:
            deleteStack = nil
            app.dropMissingStack()
            app.haptics.warning()
            error = nil
            if app.router.path.last == .stackSettings(id) {
                app.router.path.removeLast()
            }
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }
}
