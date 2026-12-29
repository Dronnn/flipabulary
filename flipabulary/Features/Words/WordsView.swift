import SwiftUI
import SwiftData
import UIKit

struct WordsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: [
        SortDescriptor(\VocabularyStack.sortOrder),
        SortDescriptor(\VocabularyStack.createdAt)
    ]) private var stacks: [VocabularyStack]

    /// Told until the learner has held a word once.
    @AppStorage("flipabulary.hint.holdWord.done") private var knowsHolding = false
    @State private var pendingEndSession: ReviewSession?
    @State private var pendingDeletion: CardDisplayModel?
    @State private var listIndex = CardListIndex()
    @State private var dueCount = 0
    /// Counts the saves; the list is read again when it runs ahead of the one the list was read at.
    @State private var dataVersion = 0
    @State private var shownInput: ListInput?
    @State private var visibleLimit = Self.pageSize

    private static let pageSize = 150

    private struct ListInput: Equatable {
        var version: Int
        var rules: LearningRules
    }

    private var listInput: ListInput { ListInput(version: dataVersion, rules: app.preferences.preferences.rules) }

    /// After the first time nothing is read for a list that is out of sight.
    private var isOutOfSight: Bool {
        shownInput != nil && (app.router.reviewLaunch != nil || app.router.editorTarget != nil
            || app.router.supportVisible || app.router.aiHelperVisible || !app.router.path.isEmpty)
    }

    private var selectedStack: VocabularyStack? {
        guard let id = app.selectedStackID else { return nil }
        return stacks.first(where: { $0.id == id })
    }

    private var summary: LibraryAggregate { listIndex.aggregate(stackID: app.selectedStackID) }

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
            if isLibraryEmpty || effectiveMode == .compact {
                compactContent(width: width, cards: cards)
            } else {
                expandedContent(width: width, mode: effectiveMode, cards: cards)
            }
        }
        .pageBackground()
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog(
            "End this session?",
            isPresented: $pendingEndSession.isPresent(),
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
        .asksToDelete($pendingDeletion, word: \.word, delete: delete)
        .onChange(of: pendingDeletion != nil || pendingEndSession != nil) { _, asks in app.router.listAsks = asks }
        .task(id: isOutOfSight ? shownInput : listInput) { await reload() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                refreshDueCount()
            }
        }
        .onLibraryChange {
            dataVersion += 1
        }
        .onChange(of: stacks.map(\.id)) { _, _ in app.dropMissingStack() }
        .onChange(of: app.selectedStackID) { _, _ in
            visibleLimit = Self.pageSize
            refreshDueCount()
        }
        .onChange(of: app.filter) { _, _ in
            visibleLimit = Self.pageSize
        }
        .onChange(of: app.searchText) { _, _ in
            visibleLimit = Self.pageSize
        }
    }

    /// "Difficult" takes a place only when there is something behind it.
    private var filters: [CardFilter] {
        let hasDifficult = summary.difficult > 0 || app.filter == .difficult
        return [.all, .learning, .learned, .new] + (hasDifficult ? [.difficult] : [])
    }

    // MARK: Cached library data

    private func reload() async {
        let input = listInput
        guard !isOutOfSight, input != shownInput else { return }
        if shownInput != nil {
            // Several saves in a row are read once.
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
        }
        guard let index = await app.library.buildListIndex(rules: input.rules) else { return }
        // Something changed meanwhile: the next pass follows, and this one could bring back a deleted word.
        guard input == listInput || shownInput == nil else { return }
        listIndex = index
        shownInput = input
        refreshDueCount()
    }

    private func refreshDueCount() {
        dueCount = app.maintenance.dueCount(scopeID: app.selectedStackID) ?? dueCount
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
                    scopeButton(L10n.text("All stacks"), id: nil)
                        .accessibilityIdentifier("words.scope.all")
                    Divider()
                    ForEach(stacks, id: \.id) { stack in
                        scopeButton(stack.displayName, id: stack.id)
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
                        if !isLibraryEmpty {
                            Text("\(summary.saved) saved")
                                .font(AppFont.font(13, .regular))
                                .foregroundStyle(AppColor.textSecondary)
                        }
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isLibraryEmpty ? Text(verbatim: scopeName) : Text("\(scopeName), \(summary.saved) saved, \(dueCount) due"))
                .accessibilityHint("Choose stack")
                .accessibilityIdentifier("words.due")
            }
            Spacer(minLength: 4)
            Menu {
                Button("Games") { app.router.push(.games) }
                Button("Statistics") { app.router.push(.statistics(nil)) }
                Divider()
                Button("Stacks") { app.router.push(.stacks) }
                Button("Import & Export") { app.router.push(.importExport) }
                if app.services.topicSets.isOffered {
                    Button("AI helper") { app.router.aiHelperVisible = true }
                }
                Divider()
                Button("Widgets") { app.router.push(.widgets) }
                Button("Lock Screen") { app.router.push(.lockScreen(.overview)) }
                Divider()
                if let id = app.selectedStackID { Button("Stack settings") { app.router.push(.stackSettings(id)) } }
                Button("App settings") { app.router.push(.settings) }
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

            Menu {
                Button("New word", systemImage: "plus", action: addWord)
                    .accessibilityIdentifier("words.add.word")
                Button("Import a list", systemImage: "square.and.arrow.down") { app.router.push(.importExport) }
                    .accessibilityIdentifier("words.add.import")
                if app.services.topicSets.isOffered {
                    Button("Words by topic", systemImage: "sparkles") { app.openTopicSets() }
                        .accessibilityIdentifier("words.add.topic")
                }
                if app.services.topicSets.showsOwnAI {
                    Button("A stack from your own AI", systemImage: "bubble.left") { app.router.push(.ownAI) }
                        .accessibilityIdentifier("words.add.ownAI")
                }
            } label: {
                CircleIconButton(systemName: "plus", accessibilityLabel: "Add word", filled: true) {}
            }
            .accessibilityLabel("Add word")
            .accessibilityIdentifier("words.add")
        }
    }

    private func scopeButton(_ name: String, id: UUID?) -> some View {
        Button {
            app.haptics.selection()
            app.selectedStackID = id
        } label: {
            if app.selectedStackID == id {
                Label(name, systemImage: "checkmark")
            } else {
                Text(verbatim: name)
            }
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
                Text("\(app.review.totalReviewed(session)) answered · \(session.distinctCount) in session")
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
        .buttonStyle(TapAreaStyle(pill: (AppColor.accentStrong, 12)))
        .accessibilityIdentifier("words.review.resume")
        Button("End") { pendingEndSession = session }
            .font(AppFont.font(13, .semibold))
            .foregroundStyle(AppColor.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .buttonStyle(TapAreaStyle())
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
                    // Without a word there is nothing to count, to learn or to look for.
                    if !isLibraryEmpty {
                        if width >= 440 {
                            DueHero(due: dueCount, total: summary.saved, label: scopeName)
                        } else {
                            statCards
                        }
                        startTiles
                        searchAndFilters
                    }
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
    /// Known only after the library was read.
    private var isLibraryEmpty: Bool { shownInput != nil && !hasWords }

    @ViewBuilder
    private var startTiles: some View {
        if hasWords {
            StartTiles(due: dueCount, perSession: selectedStack.map(\.cardsPerSession).flatMap { dueCount > $0 ? $0 : nil })
            if dueCount == 0, let stackID = app.selectedStackID, app.offersMoreWords(for: stackID) {
                MoreWordsButton(isRow: true) { app.openMoreWords(for: stackID) }
                    .accessibilityIdentifier("words.moreOnTopic")
            }
        }
    }

    private var statCards: some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 11))
        return layout {
            StatCard(count: summary.new, label: "New", accessibilityIdentifier: "words.stat.new")
            StatCard(count: summary.learning, label: "Learning", accessibilityIdentifier: "words.stat.learning")
            StatCard(count: summary.learned, label: "Learned", accessibilityIdentifier: "words.stat.learned")
        }
        // All as high as the highest one.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var searchAndFilters: some View {
        VStack(alignment: .leading, spacing: 10) {
            SearchField(placeholder: "Search words", text: Bindable(app).searchText)
            FlowLayout(spacing: 7) {
                ForEach(filters) { filter in
                    FilterChip(
                        title: filter.title,
                        count: summary.count(of: filter),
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
                        .buttonStyle(TapAreaStyle())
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
            if shownInput == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .listRowBackground(AppColor.surface)
                    .accessibilityIdentifier("words.loading")
            } else if cards.isEmpty {
                emptyState
                    .listRowBackground(AppColor.surface)
            } else {
                ForEach(cards) { card in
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

    private var importLink: some View {
        TextLinkButton(title: "Import a list") { app.router.push(.importExport) }
            .accessibilityIdentifier("words.empty.import")
    }

    @ViewBuilder
    private var emptyState: some View {
        if summary.saved == 0, app.services.topicSets.isOffered {
            VStack(spacing: 10) {
                Text("Your word list is empty")
                    .font(AppFont.font(18, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Text("Write a topic and get 20 words with translations and examples.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                PrimaryActionButton(title: "Words by topic", systemImage: "sparkles") { app.openTopicSets() }
                    .padding(.top, 14)
                    .accessibilityIdentifier("words.empty.topic")
                TextLinkButton(title: "Add a word myself", action: addWord)
                    .accessibilityIdentifier("words.empty.add")
                importLink
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("words.empty")
        } else if summary.saved == 0 {
            VStack(spacing: 0) {
                EmptyStateView(
                    title: "Your word list is empty",
                    message: "Save a word and its translation to start practicing.",
                    actionTitle: "Add your first word",
                    action: {
                        addWord()
                    }
                )
                .accessibilityIdentifier("words.empty")
                importLink
            }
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
        visibleLimit += Self.pageSize
    }

    private func delete(_ card: CardDisplayModel) {
        guard let model = app.library.card(id: card.id) else { return }
        switch app.library.deleteCard(model, shown: .init(card.word, card.translation)) {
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
                        )
                        startTiles
                        statCards
                        SectionHeader(title: "Categories")
                        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach([CardFilter.new, .learning, .learned, .difficult]) { filter in
                                CategoryTile(
                                    filter: filter,
                                    count: summary.count(of: filter),
                                    total: summary.saved,
                                    isSelected: app.filter == filter
                                ) {
                                    select(filter)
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

    private func addWord() {
        app.router.presentEditor(.new(stackID: app.selectedStackID ?? app.library.defaultStack()?.id))
    }

    private func select(_ filter: CardFilter) {
        app.haptics.selection()
        app.closeWordSet()
        app.filter = filter
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func resetFilters() {
        app.searchText = ""
        visibleLimit = Self.pageSize
        app.filter = .all
        app.closeWordSet()
    }
}

extension View {
    /// The question before a word is deleted, with the word as it was shown.
    func asksToDelete<Shown>(_ shown: Binding<Shown?>, word: @escaping (Shown) -> String, delete: @escaping (Shown) -> Void) -> some View {
        alert("Delete this word?", isPresented: shown.isPresent(), presenting: shown.wrappedValue) { card in
            Button("Delete word", role: .destructive) { delete(card) }
            Button("Cancel", role: .cancel) {}
        } message: { card in
            Text(verbatim: word(card) + "\n\n" + L10n.text("The word, its examples, and its learning history will be removed from all surfaces."))
        }
    }
}
