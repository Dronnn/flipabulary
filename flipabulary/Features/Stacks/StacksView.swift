import SwiftUI
import SwiftData

private struct SetCountInput: Equatable {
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
    private let allStacksTileID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    private var isEditing: Bool { editMode?.wrappedValue.isEditing == true }
    private var canMerge: Bool { mergeSelection.count >= 2 }

    private var defaultStackName: String {
        stacks.first(where: \.isDefault)?.displayName ?? L10n.text(VocabularyStack.defaultName)
    }

    private func reloadDisplays() async {
        let displays = await app.library.computeStackDisplays(
            rules: app.preferences.preferences.rules,
            now: app.maintenance.clock.now,
            calendar: app.maintenance.calendar
        )
        guard !Task.isCancelled, let displays else { return }
        displaysByID = Dictionary(displays.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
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
                            tileID: allStacksTileID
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
        .task(id: dataVersion) { await reloadDisplays() }
        .task(id: SetCountInput(version: dataVersion, sets: app.preferences.preferences.widgetWordSets)) {
            let sets = app.preferences.preferences.widgetWordSets
            guard !sets.isEmpty else { return }
            let words = Set(app.library.cards().map(\.id))
            setCounts = Dictionary(uniqueKeysWithValues: sets.map { ($0.id, $0.cardIDs.count(where: words.contains)) })
        }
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

struct StackSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    let stackID: UUID
    var showsClose: Bool = false
    @Environment(\.dismiss) private var dismiss

    @State private var showStepsEditor = false
    @State private var showRulesEditor = false
    @State private var error: String?
    @State private var totalCountCache = 0
    @State private var learnedCountCache = 0
    @State private var dueCountCache = 0
    @State private var statsTask: Task<Void, Never>?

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
        .navigationTitle(LocalizedStringKey(showsClose ? "Session settings" : "Stack"))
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
        .task(id: stackID) {
            reloadCardStats()
        }
        .onChange(of: stack?.cardsPerSession) { _, _ in persist(stack) }
        .onChange(of: stack?.newCardsPerDay) { _, _ in
            persist(stack)
            reloadCardStats()
        }
        .onChange(of: stack?.shuffleOrder) { _, _ in persist(stack) }
    }

    private func reloadCardStats() {
        guard let stack else { return }
        statsTask?.cancel()
        let rules = app.preferences.preferences.rules
        let now = app.maintenance.clock.now
        let calendar = app.maintenance.calendar
        statsTask = Task { @MainActor in
            // A held stepper changes the value many times a second.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            guard let stats = await app.library.computeStackStats(
                stackID: stack.id,
                rules: rules,
                now: now,
                calendar: calendar
            ), !Task.isCancelled else { return }
            totalCountCache = stats.total
            learnedCountCache = stats.learned
            dueCountCache = stats.due
        }
    }

    private func content(_ stack: VocabularyStack) -> some View {
        @Bindable var stack = stack
        return GeometryReader { proxy in
            let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    hero(stack, mode: mode)
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Session")
                        GroupedSurface {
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
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Learning section")
                        GroupedSurface {
                            SettingsRow(
                                title: "Learning steps",
                                value: formattedSteps(stack.steps),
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
                            SettingsDivider(inset: 16)
                            SettingsRow(title: "Statistics", showsChevron: true) {
                                app.router.push(.statistics(stack.id))
                            }
                            .accessibilityIdentifier("stack.statistics")
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Session help")
                        GroupedSurface {
                            Text("A session admits due Learning and scheduled Learned cards first, then New cards within the daily limit. Each card appears once, with up to three repeat presentations. Revealing an answer never changes progress; only Again or Good does. Leaving mid-session keeps every completed rating.")
                                .font(AppFont.body())
                                .foregroundStyle(AppColor.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(16)
                        }
                    }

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

    private func hero(_ stack: VocabularyStack, mode: AppMetrics.LayoutMode) -> some View {
        let learned = learnedCountCache
        let total = totalCountCache
        return HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(stack.displayName)
                    .font(AppFont.screenTitle())
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(total) saved · \(dueCountCache) due today")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                Spacer(minLength: 0)
                Button {
                    app.startReview(scopeID: stack.id)
                } label: {
                    Text("Review due cards")
                        .font(AppFont.font(13, .semibold))
                        .foregroundStyle(AppColor.onAccent)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Capsule().fill(AppColor.accentStrong))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Review \(dueCountCache) due cards in \(stack.displayName)")
                if total > 0 {
                    Button("Cram") { app.startPractice(.stack(stack.id)) }
                        .font(AppFont.font(13, .semibold))
                        .foregroundStyle(AppColor.accentInk)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Capsule().fill(AppColor.accentSoft))
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("stack.practice")
                }
            }
            Spacer(minLength: 0)
            ZStack {
                ProgressRing(
                    progress: LibraryQuery.relativeRatio(count: learned, total: total),
                    lineWidth: mode == .compact ? 8 : 10,
                    size: mode == .compact ? 72 : 140,
                    label: "\(learned) of \(total) learned"
                )
                VStack(spacing: 0) {
                    Text("\(dueCountCache)")
                        .font(AppFont.font(mode == .compact ? 20 : 30, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .monospacedDigit()
                    Text("due")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: mode == .compact ? 50 : 112)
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
            HStack(spacing: 4) {
                ForEach(CardPresentationOrder.allCases) { mode in
                    Button {
                        app.haptics.selection()
                        stack.presentationMode = mode
                        persist(stack)
                    } label: {
                        Text(LocalizedStringKey(mode.title))
                            .font(AppFont.font(12, .semibold))
                            .minimumScaleFactor(0.8)
                            .padding(.horizontal, 6)
                            .foregroundStyle(stack.presentationMode == mode ? AppColor.onAccent : AppColor.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(stack.presentationMode == mode ? AppColor.accentStrong : .clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(stack.presentationMode == mode ? .isSelected : [])
                    .accessibilityIdentifier(
                        mode == .backFirst ? "stack.translationFirst" : "stack.direction.\(mode.rawValue)"
                    )
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppColor.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppColor.divider, lineWidth: 1)
            )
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
        HStack(spacing: 10) {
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

    private func formattedSteps(_ steps: [TimeInterval]) -> String {
        steps.map { durationText($0) }.joined(separator: " · ")
    }

    private func durationText(_ interval: TimeInterval) -> String {
        DurationFormatting.step(interval)
    }

    private func rulesSummary(_ stack: VocabularyStack) -> String {
        let rules = stack.effectiveRules(global: app.preferences.preferences.rules)
        let first = durationText(rules.stepInterval(at: 0))
        let last = durationText(rules.stepInterval(at: max(0, rules.steps.count - 1)))
        return "\(rules.correctThreshold) · \(first) → \(last)"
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

// MARK: - Steps editor

struct StepsEditorView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let stack: VocabularyStack

    enum Unit: String, CaseIterable, Identifiable {
        case minutes, hours, days, weeks
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var seconds: TimeInterval {
            switch self {
            case .minutes: 60
            case .hours: 3_600
            case .days: 86_400
            case .weeks: 604_800
            }
        }
    }

    struct StepDraft: Identifiable {
        let id = UUID()
        var value: Int
        var unit: Unit

        var seconds: TimeInterval { TimeInterval(value) * unit.seconds }

        init(interval: TimeInterval) {
            // The largest unit that divides the interval exactly.
            unit = Unit.allCases.last { interval >= $0.seconds && interval.truncatingRemainder(dividingBy: $0.seconds) == 0 } ?? .minutes
            value = max(1, Int(interval / unit.seconds))
        }
    }

    private static let maximumValue = 999

    @State private var steps: [StepDraft] = []
    @State private var error: String?
    @State private var didLoad = false

    private var isValid: Bool {
        guard !steps.isEmpty else { return false }
        guard steps.allSatisfy({ $0.value > 0 }) else { return false }
        let seconds = steps.map(\.seconds)
        guard Set(seconds).count == seconds.count else { return false }
        return zip(seconds, seconds.dropFirst()).allSatisfy { $0 < $1 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Short steps bring new and relearning cards back quickly. Each step must be positive, unique, and longer than the one before it.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)

                    GroupedSurface {
                        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                            HStack(spacing: 10) {
                                Text("Step \(index + 1)")
                                    .font(AppFont.font(13, .semibold))
                                    .foregroundStyle(AppColor.textSecondary)
                                Spacer()
                                StepperCapsule(
                                    label: L10n.format("Step %lld", index + 1),
                                    value: Binding(
                                        get: { steps[index].value },
                                        set: { steps[index].value = $0 }
                                    ),
                                    range: 1...Self.maximumValue
                                )
                                Picker("Unit", selection: Binding(
                                    get: { steps[index].unit },
                                    set: { steps[index].unit = $0 }
                                )) {
                                    ForEach(Unit.allCases) { unit in
                                        Text(LocalizedStringKey(unit.title)).tag(unit)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(AppColor.accent)
                                .frame(minWidth: 84)
                                Button(role: .destructive) {
                                    steps.remove(at: index)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(AppColor.danger)
                                        .frame(width: 40, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove step \(index + 1)")
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 56)
                            if index < steps.count - 1 { SettingsDivider(inset: 16) }
                        }
                        SettingsDivider(inset: 16)
                        Button {
                            addStep()
                        } label: {
                            HStack {
                                Image(systemName: "plus")
                                Text("Add step")
                            }
                            .font(AppFont.font(14, .semibold))
                            .foregroundStyle(AppColor.accentStrong)
                            .padding(.horizontal, 16)
                            .frame(height: 48)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .disabled(nextStep == nil)
                    }

                    if !isValid, !steps.isEmpty {
                        InlineMessage(text: "Steps must be positive, unique, and increasing.")
                    }
                    if let error { InlineMessage(text: error) }
                }
                .padding(20)
            }
            .pageBackground()
            .navigationTitle("Learning steps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!isValid)
                }
            }
            .task {
                guard !didLoad else { return }
                didLoad = true
                steps = stack.steps.map(StepDraft.init(interval:))
            }
        }
    }

    /// Twice the last step, or nil when that is more than the steppers allow.
    private var nextStep: StepDraft? {
        let next = StepDraft(interval: (steps.last?.seconds ?? 60) * 2)
        return next.value <= Self.maximumValue ? next : nil
    }

    private func addStep() {
        if let nextStep { steps.append(nextStep) }
    }

    private func save() {
        let intervals = steps.map(\.seconds)
        switch app.library.saveSteps(intervals, for: stack) {
        case .success:
            app.haptics.success()
            dismiss()
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }
}
