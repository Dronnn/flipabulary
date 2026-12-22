import SwiftUI
import SwiftData
import UIKit
import Combine

struct WordsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: [
        SortDescriptor(\VocabularyStack.sortOrder),
        SortDescriptor(\VocabularyStack.createdAt)
    ]) private var stacks: [VocabularyStack]
    @Query private var records: [DailyAdmissionRecord]

    /// Told until the learner has held a word once.
    @AppStorage("flipabulary.hint.holdWord.done") private var knowsHolding = false
    @State private var now = Date()
    @State private var pendingEndSession: ReviewSession?
    @State private var pendingDeletion: CardDisplayModel?
    @State private var listIndex = CardListIndex()
    @State private var dueCountCache = 0
    @State private var indexNeedsRefresh = true
    @State private var isVisible = false
    @State private var visibleLimit = 150
    @State private var refreshTask: Task<Void, Never>?
    @State private var dueTask: Task<Void, Never>?
    @State private var isBuildingSnapshot = false

    private var preferences: AppPreferences { app.preferences.preferences }

    private var selectedStack: VocabularyStack? {
        guard let id = app.selectedStackID else { return nil }
        return stacks.first(where: { $0.id == id })
    }

    private var dueCount: Int { dueCountCache }

    private var summary: LibrarySummary {
        listIndex.aggregate(stackID: app.selectedStackID).summary(due: dueCountCache)
    }

    private var categories: [CategorySummary] {
        listIndex.aggregate(stackID: app.selectedStackID).categories
    }

    private var scopeName: String {
        selectedStack?.displayName ?? L10n.text("All stacks")
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let mode = AppMetrics.LayoutMode.resolve(width: width)
            let effectiveMode: AppMetrics.LayoutMode = dynamicTypeSize.isAccessibilitySize ? .compact : mode
            let cards = app.shownWordSet.map { listIndex.cards(ids: $0.cardIDs, search: app.searchText) } ?? listIndex.filter(
                stackID: app.selectedStackID,
                filter: app.filter,
                search: app.searchText,
                limit: visibleLimit
            )
            if effectiveMode == .compact {
                compactContent(width: width, cards: cards)
            } else {
                expandedContent(width: width, mode: effectiveMode, cards: cards)
            }
        }
        .pageBackground()
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog(
            "End this session?",
            isPresented: Binding(
                get: { pendingEndSession != nil },
                set: { if !$0 { pendingEndSession = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("End session", role: .destructive) {
                // It may have been continued in another window meanwhile.
                if let session = pendingEndSession, app.unfinishedReview()?.id == session.id {
                    app.router.showToast(app.review.endSession(session)
                        ? "Session ended. Completed ratings were kept."
                        : "The session could not be updated.")
                }
                pendingEndSession = nil
            }
            Button("Continue learning", role: .cancel) { pendingEndSession = nil }
        } message: {
            Text("Completed ratings are kept. The ungraded card is discarded.")
        }
        .alert("Delete this word?", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), presenting: pendingDeletion) { card in
            Button("Delete word", role: .destructive) { delete(card) }
            Button("Cancel", role: .cancel) {}
        } message: { card in
            Text(verbatim: card.word + "\n\n" + L10n.text("The word, its examples, and its learning history will be removed from all surfaces."))
        }
        .task {
            isVisible = true
            now = Date()
            refreshListCacheIfNeeded(force: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                now = Date()
                refreshDueCount()
            }
        }
        .onAppear {
            isVisible = true
            refreshListCacheIfNeeded()
        }
        .onDisappear {
            isVisible = false
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            indexNeedsRefresh = true
            scheduleRefresh()
        }
        .onChange(of: app.router.reviewLaunch) { _, launch in
            if launch == nil { refreshListCacheIfNeeded() }
        }
        .onChange(of: app.router.editorTarget) { _, target in
            if target == nil { refreshListCacheIfNeeded() }
        }
        .onChange(of: app.router.path) { _, path in
            if path.isEmpty { refreshListCacheIfNeeded() }
        }
        .onChange(of: app.preferences.preferences.rules) { _, _ in
            indexNeedsRefresh = true
            refreshListCacheIfNeeded()
        }
        .onChange(of: stacks.map(\.id)) { _, _ in app.dropMissingStack() }
        .onChange(of: app.selectedStackID) { _, _ in
            visibleLimit = 150
            refreshDueCount()
        }
        .onChange(of: app.filter) { _, _ in
            visibleLimit = 150
        }
        .onChange(of: app.searchText) { _, _ in
            visibleLimit = 150
        }
    }

    /// "Difficult" takes a place only when there is something behind it.
    private var filters: [CardFilter] {
        let hasDifficult = summary.difficult > 0 || app.filter == .difficult
        return [.all, .learning, .learned, .new] + (hasDifficult ? [.difficult] : [])
    }

    // MARK: Cached library data

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            refreshListCacheIfNeeded()
        }
    }

    private func refreshListCacheIfNeeded(force: Bool = false) {
        guard force || (isVisible && indexNeedsRefresh) else { return }
        guard force || (app.router.reviewLaunch == nil
            && app.router.editorTarget == nil
            && !app.router.supportVisible
            && app.router.path.isEmpty) else { return }
        guard !isBuildingSnapshot else {
            if !force { indexNeedsRefresh = true }
            return
        }
        refreshListCache()
    }

    private func refreshListCache() {
        guard !isBuildingSnapshot else {
            indexNeedsRefresh = true
            return
        }
        isBuildingSnapshot = true
        indexNeedsRefresh = false
        // The snapshot brings a newer number.
        dueTask?.cancel()
        let scopeID = app.selectedStackID
        let rules = preferences.rules
        let now = Date()
        let calendar = app.maintenance.calendar
        Task { @MainActor in
            let snapshot = await app.library.buildListSnapshot(
                scopeID: scopeID,
                rules: rules,
                now: now,
                calendar: calendar
            )
            isBuildingSnapshot = false
            // Something changed meanwhile: a new pass follows, and this one could bring back a deleted word.
            let isOutdated = indexNeedsRefresh && !listIndex.entries.isEmpty
            if let snapshot, !isOutdated {
                listIndex = snapshot.index
                if app.selectedStackID == scopeID {
                    dueCountCache = snapshot.dueCount
                } else {
                    refreshDueCount()
                }
            }
            if indexNeedsRefresh {
                refreshListCacheIfNeeded()
            }
        }
    }

    private func refreshDueCount() {
        guard !indexNeedsRefresh else { return }
        dueTask?.cancel()
        let scopeID = app.selectedStackID
        let rules = preferences.rules
        let now = Date()
        let calendar = app.maintenance.calendar
        dueTask = Task { @MainActor in
            let due = await app.library.computeDueCount(
                scopeID: scopeID,
                rules: rules,
                now: now,
                calendar: calendar
            )
            guard !Task.isCancelled, app.selectedStackID == scopeID else { return }
            dueCountCache = due
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Words")
                    .font(AppFont.largeTitle())
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Menu {
                    Button {
                        selectScope(nil)
                    } label: {
                        if app.selectedStackID == nil {
                            Label("All stacks", systemImage: "checkmark")
                        } else {
                            Text("All stacks")
                        }
                    }
                    .accessibilityIdentifier("words.scope.all")

                    Divider()

                    ForEach(stacks, id: \.id) { stack in
                        Button {
                            selectScope(stack.id)
                        } label: {
                            if app.selectedStackID == stack.id {
                                Label(stack.displayName, systemImage: "checkmark")
                            } else {
                                Text(stack.displayName)
                            }
                        }
                        .accessibilityIdentifier("words.scope.\(stack.id.uuidString)")
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text(verbatim: scopeName)
                                .font(AppFont.font(13, .semibold))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .layoutPriority(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(AppColor.accentInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(AppColor.accentSoft, in: Capsule())
                        Text("\(summary.saved) saved · \(dueCount) due today")
                            .font(AppFont.font(13, .regular))
                            .foregroundStyle(AppColor.textSecondary)
                        if let selectedStack, dueCount > selectedStack.cardsPerSession {
                            Text("\(selectedStack.cardsPerSession) per session")
                                .font(AppFont.font(13, .regular))
                                .foregroundStyle(AppColor.textSecondary)
                        }
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(scopeName), \(summary.saved) saved, \(dueCount) due")
                .accessibilityHint("Choose stack")
                .accessibilityIdentifier("words.due")
            }
            Spacer(minLength: 4)
            Menu {
                Button("Review due cards") {
                    app.startReview(scopeID: app.selectedStackID)
                }
                if hasWords { Button("Cram") { app.startPractice() } }
                Button("Stacks") { app.router.push(.stacks) }
                Button("Statistics") { app.router.push(.statistics(nil)) }
                Button("Settings") { app.router.push(.settings) }
                Button("Widgets") { app.router.push(.widgets) }
                Button("Import & Export") { app.router.push(.importExport) }
                Button("Support") { app.router.supportVisible = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(AppColor.surface))
                    .overlay(Circle().stroke(AppColor.divider, lineWidth: 1))
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("words.more")

            CircleIconButton(systemName: "plus", accessibilityLabel: "Add word", filled: true) {
                app.router.presentEditor(.new(stackID: app.selectedStackID ?? app.library.defaultStack()?.id))
            }
            .accessibilityIdentifier("words.add")

            CircleIconButton(
                systemName: "play.fill",
                accessibilityLabel: "Review due cards",
                filled: true
            ) {
                app.startReview(scopeID: app.selectedStackID)
            }
            .accessibilityIdentifier("words.review")
        }
    }

    /// One row when it fits; otherwise the buttons move under the text, so long words (Russian, German)
    /// are never broken mid-word.
    private func activeSessionBanner(_ session: ReviewSession) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                activeSessionInfo(session)
                Spacer(minLength: 0)
                activeSessionActions(session)
            }
            VStack(alignment: .leading, spacing: 12) {
                activeSessionInfo(session)
                HStack(spacing: 12) {
                    activeSessionActions(session)
                }
                .padding(.leading, 36)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .raisedSurface(radius: 16)
    }

    private func activeSessionInfo(_ session: ReviewSession) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "play.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(AppColor.accentStrong)
            VStack(alignment: .leading, spacing: 2) {
                Text("Unfinished review")
                    .font(AppFont.font(14, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("\(app.review.totalReviewed(session)) answered · \(app.review.distinctCount(session)) in session")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func activeSessionActions(_ session: ReviewSession) -> some View {
        Button("Resume") {
            app.router.reviewLaunch = ReviewLaunch(id: session.id)
        }
        .font(AppFont.font(13, .semibold))
        .foregroundStyle(AppColor.onAccent)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Capsule().fill(AppColor.accentStrong))
        .accessibilityIdentifier("words.review.resume")
        Button("End") { pendingEndSession = session }
            .font(AppFont.font(13, .semibold))
            .foregroundStyle(AppColor.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 36)
    }

    // MARK: Compact

    private func compactContent(width: CGFloat, cards: [CardDisplayModel]) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if let session = app.unfinishedReview() {
                        activeSessionBanner(session)
                    }
                    if width >= 440 {
                        DueHero(due: dueCount, total: summary.saved, label: scopeName) {
                            app.startReview(scopeID: app.selectedStackID)
                        }
                    } else {
                        statCards
                    }
                    if hasWords { PracticeEntryRow { app.startPractice() } }
                    searchAndFilters
                }
                .padding(.top, 8)
                .padding(.bottom, 2)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            wordSection(cards: cards)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColor.page)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("words.list")
    }

    private var hasWords: Bool { !listIndex.entries.isEmpty }

    private var statCards: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    StatCard(count: summary.new, label: "New", accessibilityIdentifier: "words.stat.new")
                    StatCard(count: summary.learning, label: "Learning", accessibilityIdentifier: "words.stat.learning")
                    StatCard(count: summary.learned, label: "Learned", accessibilityIdentifier: "words.stat.learned")
                }
            } else {
                HStack(spacing: 11) {
                    StatCard(count: summary.new, label: "New", accessibilityIdentifier: "words.stat.new")
                    StatCard(count: summary.learning, label: "Learning", accessibilityIdentifier: "words.stat.learning")
                    StatCard(count: summary.learned, label: "Learned", accessibilityIdentifier: "words.stat.learned")
                }
            }
        }
    }

    private var searchAndFilters: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchField(placeholder: "Search words", text: Bindable(app).searchText)
            FlowLayout(spacing: 7) {
                ForEach(filters) { filter in
                    FilterChip(
                        title: filter.title,
                        count: filter == .all ? summary.saved : categories.first(where: { $0.filter == filter })?.count,
                        isSelected: app.shownWordSet == nil && app.filter == filter,
                        action: { select(filter) }
                    )
                }
            }
            if let set = app.shownWordSet {
                HStack(spacing: 8) {
                    Image(systemName: "bookmark.fill")
                    Text("Word set: \(set.name)")
                        .font(AppFont.font(12, .semibold))
                    Spacer()
                    Button("Show all") {
                        app.searchText = ""
                        select(.all)
                    }
                        .font(AppFont.font(12, .semibold))
                        .foregroundStyle(AppColor.accentStrong)
                        .frame(minHeight: 44)
                }
                .foregroundStyle(AppColor.accentInk)
                .padding(.horizontal, 12)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .contain)
            }
        }
    }

    @ViewBuilder
    private func wordSection(cards: [CardDisplayModel], showsChevron: Bool = true) -> some View {
        Section {
            if isBuildingSnapshot && listIndex.entries.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .listRowBackground(AppColor.surface)
                    .accessibilityIdentifier("words.loading")
            } else if cards.isEmpty {
                emptyState
                    .listRowBackground(AppColor.surface)
            } else {
                ForEach(Array(cards.enumerated()), id: \.element.id) { _, card in
                    WordRow(
                        card: card,
                        showsChevron: showsChevron,
                        longPressAction: {
                            app.haptics.impact(.light)
                            knowsHolding = true
                            app.startReview(scopeID: nil, singleCardID: card.id)
                        },
                        action: {
                            // Lifting the finger after a long press must not open the word on top of its review.
                            guard app.router.reviewLaunch == nil else { return }
                            app.router.presentEditor(.edit(card.id))
                        }
                    )
                    .accessibilityIdentifier("words.row")
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(AppColor.surface)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 72 }
                    .listRowSeparatorTint(AppColor.divider)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            pendingDeletion = card
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(AppColor.danger)
                    }
                    .onAppear {
                        loadMore(after: card.id, in: cards)
                    }
                }
            }
        } header: {
            if !knowsHolding, !cards.isEmpty {
                Text("Hold a word to review just this one.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .textCase(nil)
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("words.hint.hold")
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if summary.saved == 0 {
            EmptyStateView(
                title: "Your word list is empty",
                message: "Save a word and its translation to start practicing.",
                actionTitle: "Add your first word",
                action: {
                    app.router.presentEditor(.new(stackID: app.selectedStackID ?? app.library.defaultStack()?.id))
                }
            )
            .accessibilityIdentifier("words.empty")
        } else {
            EmptyStateView(
                title: app.searchText.isEmpty ? "No words here" : "No matches",
                message: app.searchText.isEmpty
                    ? "Try another filter or stack."
                    : "Try a different spelling or clear the search.",
                actionTitle: "Reset filters",
                action: resetFilters
            )
            .accessibilityIdentifier("words.empty.results")
        }
    }

    private func wordList(cards: [CardDisplayModel], showsChevron: Bool) -> some View {
        List {
            wordSection(cards: cards, showsChevron: showsChevron)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .accessibilityIdentifier("words.list")
    }

    private func loadMore(after id: UUID, in cards: [CardDisplayModel]) {
        guard id == cards.last?.id, cards.count >= visibleLimit else { return }
        visibleLimit += 150
    }

    private func delete(_ card: CardDisplayModel) {
        guard let model = app.library.card(id: card.id) else { return }
        switch app.library.deleteCard(model) {
        case .success:
            app.haptics.warning()
            // The row leaves at once; the refresh that follows every save brings the rest up to date.
            listIndex = listIndex.removing(cardID: card.id)
            app.router.showToast("Word deleted.")
        case .failure(let error):
            app.haptics.error()
            app.router.showToast(error.localizedDescription)
        }
    }

    // MARK: Expanded

    private func expandedContent(width: CGFloat, mode: AppMetrics.LayoutMode, cards: [CardDisplayModel]) -> some View {
        let gap = mode.gap
        // Wide enough for a word next to its progress; a narrower column breaks words in the middle.
        let leftWidth = min(380, width * 0.42)
        return VStack(alignment: .leading, spacing: 12) {
            header
                .padding(.horizontal, mode.inset)
                .padding(.top, 12)
            if let session = app.unfinishedReview() {
                activeSessionBanner(session)
                    .padding(.horizontal, mode.inset)
            }
            HStack(alignment: .top, spacing: gap) {
                VStack(alignment: .leading, spacing: 12) {
                    searchAndFilters
                    wordList(cards: cards, showsChevron: mode == .pad)
                }
                .frame(width: leftWidth)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        DueHero(
                            due: dueCount,
                            total: summary.saved,
                            label: scopeName,
                            ringSize: mode == .pad ? 150 : 130
                        ) {
                            app.startReview(scopeID: app.selectedStackID)
                        }
                        if hasWords { PracticeEntryRow { app.startPractice() } }
                        HStack(spacing: 11) {
                            StatCard(count: summary.new, label: "New")
                            StatCard(count: summary.learning, label: "Learning")
                            StatCard(count: summary.learned, label: "Learned")
                        }
                        SectionHeader(title: "Categories")
                        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(categories) { category in
                                CategoryTile(
                                    summary: category,
                                    total: summary.saved,
                                    isSelected: app.filter == category.filter
                                ) {
                                    select(category.filter)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, mode.inset)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: min(width, AppMetrics.maxWorkingWidth), alignment: .center)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Actions

    private func selectScope(_ id: UUID?) {
        app.haptics.selection()
        app.selectedStackID = id
    }

    private func select(_ filter: CardFilter) {
        app.haptics.selection()
        app.closeWordSet()
        app.filter = filter
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func resetFilters() {
        app.searchText = ""
        visibleLimit = 150
        app.filter = .all
        app.closeWordSet()
    }
}

struct ReviewScopePickerView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let picker: ScopePickerState

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Choose one stack for this session. Each stack keeps its own limits and learning rules.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)
                    GroupedSurface {
                        ForEach(Array(picker.stacks.enumerated()), id: \.element.id) { index, stack in
                            Button {
                                dismiss()
                                app.startReview(scopeID: stack.id)
                            } label: {
                                HStack(spacing: 12) {
                                    InitialTile(word: stack.name, id: stack.id, size: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(stack.name)
                                            .font(AppFont.fieldValue())
                                            .foregroundStyle(AppColor.textPrimary)
                                        Text("\(stack.savedCount) saved · \(stack.dueCount) due")
                                            .font(AppFont.caption())
                                            .foregroundStyle(AppColor.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(AppColor.textMuted)
                                }
                                .padding(.horizontal, 16)
                                .frame(height: 64)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if index < picker.stacks.count - 1 { SettingsDivider(inset: 68) }
                        }
                    }
                }
                .padding(20)
            }
            .pageBackground()
            .navigationTitle("Review due cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
