import SwiftUI

/// Which words, how many, in which modes.
struct PracticeSetupView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Where the setup was opened from.
    private let openedFor: PracticeScope
    let onStart: (PracticeRun) -> Void

    /// Nil until the library is read.
    @State private var cards: [CardDisplayModel]?
    @State private var index = CardListIndex()
    @State private var mistakes: Set<UUID> = []
    @State private var scope: PracticeScope
    @State private var picked: [UUID]?
    @State private var wantedCount = 10
    @State private var modes: Set<PracticeMode> = []
    @State private var fitting: Fitting?
    /// Building it takes long in a big library; ticking a mode does not need a new one.
    @State private var pool: PracticePool?
    @State private var revision = 0
    @State private var startsWhenMeasured = false
    @State private var isStarting = false
    /// Ticked by the app because none of the remembered modes fits.
    @State private var substitute: PracticeMode?
    @State private var reloadTask: Task<Void, Never>?
    @State private var path: [Screen] = []
    @State private var isNaming = false
    @State private var setName = ""
    @State private var showsPurchase = false
    @State private var startsAfterPurchase = false
    /// Told until the first practice.
    @AppStorage("flipabulary.hint.practiceSchedule.done") private var knowsSchedule = false

    private enum Screen: Hashable { case scopes, words }

    /// How many words each mode, and the chosen modes together, can ask.
    private struct Fitting: Equatable {
        var key: FittingKey
        var modes: Set<PracticeMode>
        var count: Int
        /// The fewest words that let every chosen mode come.
        var minimum = 1
        /// How often each of the words is asked, the largest number first.
        var tasks: [Int] = []
    }

    private struct FittingKey: Equatable {
        var ids: [UUID]
        var modes: Set<PracticeMode>
        var revision: Int
    }

    private var fittingKey: FittingKey { FittingKey(ids: candidates, modes: modes, revision: revision) }

    init(scope: PracticeScope, onStart: @escaping (PracticeRun) -> Void) {
        openedFor = scope
        _scope = State(initialValue: scope)
        self.onStart = onStart
    }

    // MARK: Words

    private var library: PracticeLibrary {
        PracticeLibrary(cards: cards ?? [], sets: app.preferences.preferences.widgetWordSets, mistakes: mistakes)
    }
    private var scopeCards: [CardDisplayModel] { library.cards(in: scope) }
    private var hasOnlyLearned: Bool { !scopeCards.isEmpty && scopeCards.allSatisfy { $0.lifecycle == .learned } }

    /// Words picked by hand, and those just reviewed, are taken as they are.
    private var asksToSkipLearned: Bool {
        if case .words = scope { return false }
        return picked == nil
    }

    private var candidates: [UUID] {
        if let picked { return picked }
        let skips = asksToSkipLearned && !hasOnlyLearned && app.preferences.preferences.practiceSkipsLearned
        return scopeCards.filter { !skips || $0.lifecycle != .learned }.map(\.id)
    }

    private var chosenModes: Set<PracticeMode> { modes.intersection(fitting?.modes ?? []) }
    private var available: Int { fitting?.count ?? 0 }
    private var minimum: Int { max(1, fitting?.minimum ?? 1) }
    private var count: Int { picked == nil && available > 10 ? min(max(wantedCount, minimum), available) : available }

    /// In a big set most of the way belongs to the small numbers, which could not be hit otherwise.
    private var sliderPower: Double { available > 50 ? 2 : 1 }
    private var sliderPosition: Double {
        guard available > minimum else { return 0 }
        return pow(Double(count - minimum) / Double(available - minimum), 1 / sliderPower)
    }

    private func setCount(_ value: Int) {
        let value = min(max(value, minimum), available)
        guard value != count else { return }
        wantedCount = value
        app.haptics.selection()
    }

    var body: some View {
        NavigationStack(path: $path) {
            setup
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Screen.self) { screen in
                    switch screen {
                    case .scopes:
                        PracticeScopeView(library: library, scope: scope, reviewed: openedFor) { choice in
                            choose(choice)
                            path = []
                        }
                    case .words:
                        PracticeWordPickerView(cards: scopeCards, index: index, picked: picked ?? candidates, modes: chosenModes, revision: revision) { ids in
                            picked = ids
                            path = []
                        }
                    }
                }
        }
        .tint(AppColor.accentStrong)
        .task {
            guard cards == nil else { return }
            modes = Set(app.preferences.preferences.practiceModes).intersection(PracticeMode.available)
            reload(after: .zero)
        }
        .task(id: fittingKey) { await measure() }
        // Words and sets can change in another window.
        .onLibraryChange {
            reload(after: .milliseconds(300))
        }
        .onChange(of: app.preferences.preferences.widgetWordSets) { keepKnownWords() }
        .onDisappear { reloadTask?.cancel() }
        .fullScreenCover(isPresented: $showsPurchase, onDismiss: {
            guard startsAfterPurchase else { return }
            startsAfterPurchase = false
            start()
        }) {
            PracticePurchaseView(startsPractice: true) { startsAfterPurchase = true }
                .environment(app)
        }
        .accessibilityHidden(isNaming)
        .overlay {
            if isNaming { PracticeSetNaming(name: $setName, isPresented: $isNaming, save: saveSet) }
        }
        .animation(.easeOut(duration: 0.2), value: isNaming)
    }

    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                Group {
                    scopeRow
                    if picked == nil, available > 10 { slider }
                    wordsRow
                    ForEach([fittingNote, skippedNote].compactMap(\.self), id: \.self) { note in
                        Text(verbatim: note)
                            .font(AppFont.caption())
                            .foregroundStyle(AppColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    modeGrid
                    if asksToSkipLearned { skipLearned }
                }
                // No "0 words" while a big library is counted.
                .opacity(fitting == nil ? 0 : 1)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let line = startReason.map({ L10n.text($0) }) ?? tasksText {
                    Text(verbatim: line)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("practice.tasks")
                }
                PrimaryActionButton(title: app.services.practiceAccess.isLocked ? "Unlock Cram" : "Let's go", isEnabled: count > 0, isQuietWhenDisabled: true, action: start)
                    .accessibilityIdentifier("practice.start")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .background(AppColor.page)
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Cram")
                    .font(AppFont.largeTitle())
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let days = app.services.practiceAccess.freeDaysText {
                    Text(LocalizedStringKey(days))
                        .font(AppFont.font(13, .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .accessibilityIdentifier("practice.freeDays")
                }
                if !knowsSchedule {
                    Text("Extra training: it does not change when your cards come back.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            CircleIconButton(systemName: "xmark", accessibilityLabel: "Close") { app.router.practice = nil }
                .accessibilityIdentifier("practice.close")
        }
    }

    private var scopeRow: some View {
        GroupedSurface {
            Button { path = [.scopes] } label: {
                PracticeScopeRow(scope: scope, library: library, accessory: .chevron)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("practice.scope")
        }
    }

    private var slider: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("How many words").sectionLabelStyle()
                Spacer()
                Text(verbatim: count.formatted(.number.locale(L10n.locale)))
                    .font(AppFont.font(26, .bold, relativeTo: .title2))
                    .foregroundStyle(AppColor.accentStrong)
                    .monospacedDigit()
                    .accessibilityHidden(true)
            }
            VStack(spacing: 4) {
                Slider(
                    value: Binding(get: { sliderPosition }, set: { position in
                        setCount(minimum + Int((pow(position, sliderPower) * Double(available - minimum)).rounded()))
                    })
                )
                .tint(AppColor.accent)
                .accessibilityLabel("How many words")
                .accessibilityValue(Text("\(count) words"))
                .accessibilityAdjustableAction { direction in
                    let step = count >= 50 ? 10 : 1
                    setCount(direction == .increment ? count + step : count - step)
                }
                .accessibilityIdentifier("practice.count")
                HStack {
                    Text(verbatim: minimum.formatted(.number.locale(L10n.locale)))
                    Spacer()
                    Text(verbatim: available.formatted(.number.locale(L10n.locale)))
                }
                .font(AppFont.font(11, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .accessibilityHidden(true)
            }
            .padding(16)
            .raisedSurface()
        }
    }

    /// Few words are all taken; from many some are taken at random.
    private var takesAll: Bool { picked == nil && available <= 10 }

    private var wordsRow: some View {
        GroupedSurface {
            Group {
                if takesAll {
                    Button { path = [.words] } label: { wordsLabel }
                        .buttonStyle(.plain)
                } else {
                    Menu {
                        if picked != nil {
                            Button("At random", systemImage: "shuffle") { picked = nil }
                        }
                        Button("Pick by hand", systemImage: "checklist") { path = [.words] }
                        Button("Save as a word set", systemImage: "bookmark") {
                            setName = String(PracticeScopeRow.title(of: scope, in: library).prefix(40)) + " \(picked?.count ?? count)"
                            isNaming = true
                        }
                        .disabled(count == 0)
                    } label: { wordsLabel }
                }
            }
            .disabled(scopeCards.isEmpty)
            .accessibilityIdentifier("practice.words")
        }
    }

    private var wordsLabel: some View {
        AdaptiveRow {
            Group {
                if picked != nil {
                    Text("Picked by hand: \(chosenModes.isEmpty ? picked?.count ?? 0 : count)")
                } else if available > 10 {
                    Text("Taken at random")
                } else {
                    // Before a mode is chosen nothing fits yet.
                    Text("Taking all \(chosenModes.isEmpty ? candidates.count : count)")
                }
            }
            .font(AppFont.font(15, .semibold))
            .foregroundStyle(AppColor.textPrimary)
            Spacer(minLength: 8)
            if takesAll {
                Text("Pick by hand")
                    .font(AppFont.font(13, .semibold))
                    .foregroundStyle(AppColor.accentStrong)
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var modeGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow {
                Text("Modes").sectionLabelStyle()
                Spacer(minLength: 0)
                if let fitting {
                    let selected = Text(verbatim: L10n.format("%lld modes selected", chosenModes.count))
                    Group {
                        if fitting.modes.isEmpty || chosenModes == fitting.modes {
                            selected
                        } else {
                            Button {
                                modes.formUnion(fitting.modes)
                                app.haptics.selection()
                            } label: {
                                (selected + Text(verbatim: " · " + L10n.text("select all modes")))
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, -12)
                            .accessibilityIdentifier("practice.allModes")
                        }
                    }
                    .font(AppFont.font(12, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
                }
            }
            ForEach(PracticeModeGroup.allCases) { group in
                if !group.modes.isEmpty {
                    Text(LocalizedStringKey(group.title)).sectionLabelStyle()
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize > .xLarge ? 280 : 140), spacing: 12)], spacing: 12) {
                        ForEach(group.modes, content: modeTile)
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    private func modeTile(_ mode: PracticeMode) -> some View {
        let isFitting = fitting?.modes.contains(mode) ?? true
        return PracticeModeTile(mode: mode, isFitting: isFitting, isChosen: isFitting && modes.contains(mode)) {
            guard isFitting else {
                app.haptics.error()
                return app.router.showToast(mode.needs)
            }
            if modes.remove(mode) == nil { modes.insert(mode) }
            app.haptics.selection()
        }
    }

    private var skipLearned: some View {
        GroupedSurface {
            SettingsToggleRow(
                title: "Skip learned words",
                detail: hasOnlyLearned ? L10n.text("All words here are learned.") : nil,
                isOn: Binding(
                    get: { app.preferences.preferences.practiceSkipsLearned && !hasOnlyLearned },
                    set: { app.preferences.preferences.practiceSkipsLearned = $0 }
                ),
                accessibilityIdentifier: "practice.skipLearned"
            )
            .disabled(hasOnlyLearned)
        }
    }

    private var skippedNote: String? {
        guard asksToSkipLearned, !hasOnlyLearned else { return nil }
        let skipped = scopeCards.count - candidates.count
        return skipped > 0 ? L10n.format("Learned words left out: %lld", skipped) : nil
    }

    private var fittingNote: String? {
        guard fitting != nil, !chosenModes.isEmpty, available < candidates.count else { return nil }
        return L10n.format("Words that fit the chosen modes: %lld of %lld", available, candidates.count)
    }

    /// Every word once in every mode. Where some words do not fit all modes, chance decides which are taken.
    private var tasksText: String? {
        guard let tasks = fitting?.tasks, count > 0 else { return nil }
        let most = tasks.prefix(count).reduce(0, +)
        return L10n.format(tasks.suffix(count).reduce(0, +) == most ? "Tasks: %lld" : "Tasks: up to %lld", most)
    }

    private var startReason: String? {
        guard let fitting else { return nil }
        if scopeCards.isEmpty { return "There are no words here yet." }
        if fitting.modes.isEmpty { return "No mode fits these words. Choose more words." }
        if chosenModes.isEmpty { return "Choose at least one mode." }
        return count == 0 ? "Too few words for this mode. Choose another one." : nil
    }

    // MARK: Actions

    private func reload(after delay: Duration) {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let index = await app.library.buildListIndex(rules: app.preferences.preferences.rules)
            guard !Task.isCancelled else { return }
            // A library that cannot be read right now is not an empty one.
            if let index {
                self.index = index
                cards = index.entries.map(\.card)
            } else if cards == nil {
                cards = []
            }
            mistakes = app.practice.recentMistakes()
            keepKnownWords()
            revision += 1
            pool = nil
        }
    }

    private func keepKnownWords() {
        guard let picked else { return }
        let known = Set(scopeCards.map(\.id))
        self.picked = picked.filter(known.contains)
    }

    private func choose(_ choice: PracticeScope) {
        guard choice != scope else { return }
        scope = choice
        picked = nil
        pool = nil
    }

    private func measure() async {
        guard cards != nil else { return }
        let key = fittingKey
        if pool?.words.map(\.id) != key.ids {
            let loaded = key.ids.isEmpty ? nil : await app.practice.loadPool(wordIDs: key.ids)
            // Ticking a mode meanwhile does not make these words wrong.
            guard key.revision == revision, key.ids == candidates else { return }
            pool = loaded
            guard !Task.isCancelled else { return }
        }
        guard let pool else {
            fitting = Fitting(key: key, modes: [], count: 0)
            startsWhenMeasured = false
            return
        }
        let wanted = key.modes
        let result = await Task.detached(priority: .userInitiated) {
            let fitting = Set(PracticeMode.available.filter { mode in pool.words.contains { pool.fits($0, mode) } })
            let chosen = wanted.intersection(fitting)
            return Fitting(
                key: key, modes: fitting, count: PracticePlan.fitting(in: pool, modes: chosen).count,
                minimum: PracticePlan.minimumCount(in: pool, modes: chosen),
                tasks: PracticePlan.tasksPerWord(in: pool, modes: chosen)
            )
        }.value
        guard !Task.isCancelled else { return }
        let isFirst = fitting == nil
        fitting = result
        // None of the remembered modes fits these words: another one is offered.
        if isFirst || !wanted.isEmpty, wanted.isDisjoint(with: result.modes),
           let first = PracticeMode.available.first(where: result.modes.contains) {
            modes.insert(first)
            substitute = first
        } else if startsWhenMeasured {
            startsWhenMeasured = false
            start()
        }
    }

    private func saveSet() {
        let name = setName.trimmingCharacters(in: .whitespacesAndNewlines)
        // The words that would be asked; from now on they are the set and stay chosen.
        let ids = picked ?? app.practice.start(wordIDs: candidates, modes: chosenModes, count: count, pool: pool)?.wordIDs ?? []
        guard !name.isEmpty, !ids.isEmpty else { return }
        let set = app.library.createWordSet(name: name, cardIDs: ids)
        choose(.wordSet(set.id))
        picked = ids
        app.haptics.success()
        app.router.showToast(L10n.format("Saved as “%@”.", name))
    }

    private func start() {
        // The numbers on the screen are still those of the choice before.
        guard fitting?.key == fittingKey else { return startsWhenMeasured = true }
        guard count > 0, !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            guard await app.services.practiceAccess.canStart() else { return showsPurchase = true }
            startAllowed()
        }
    }

    private func startAllowed() {
        let known = fitting?.key == fittingKey ? pool : nil
        guard let run = app.practice.start(wordIDs: candidates, modes: chosenModes, count: count, pool: known) else {
            return app.router.showToast("These words cannot be asked now. Choose other words or modes.")
        }
        // A substitute is for these words only.
        if chosenModes != substitute.map({ [$0] }) {
            app.preferences.preferences.practiceModes = PracticeMode.allCases.filter(modes.contains)
        }
        knowsSchedule = true
        onStart(run)
    }
}
