import SwiftUI

enum LockScreenPage: Hashable {
    /// The three widgets and Live words, each with settings of its own.
    enum Kind: Hashable, CaseIterable {
        case underClock, aboveClock, due, live
    }

    case overview
    case settings(Kind)
    case source(Kind)
    /// The word that stays when it never changes.
    case word(Kind)
    case schedule
    case help
}

struct LockScreenView: View {
    let page: LockScreenPage

    var body: some View {
        switch page {
        case .overview: LockScreenOverview()
        case .settings(.live): LiveWordsSettingsView()
        case .settings(let kind): LockWidgetSettingsView(kind: kind)
        case .source(let kind): LockSourceView(kind: kind)
        case .word(let kind): LockWordChoiceView(kind: kind)
        case .schedule: LiveWordsScheduleView()
        case .help: LockScreenHelpView()
        }
    }
}

extension AppEnvironment {
    var lockScreen: LockScreenSettings { preferences.preferences.lockScreen }

    func changeLockScreen(_ change: (inout LockScreenSettings) -> Void) {
        haptics.selection()
        change(&preferences.preferences.lockScreen)
        // The widgets and the card follow from the published words.
        maintenance.publishSnapshot()
    }

    func open(_ page: LockScreenPage) { router.push(.lockScreen(page)) }

    func name(of source: LockScreenSource) -> String {
        switch source {
        case .all: L10n.text("All words")
        case .stack(let id): library.stack(id: id)?.displayName ?? L10n.text("Deleted")
        case .wordSet(let id): preferences.preferences.widgetWordSet(id: id)?.name ?? L10n.text("Deleted")
        }
    }

    func isMissing(_ source: LockScreenSource) -> Bool {
        switch source {
        case .all: false
        case .stack(let id): library.stack(id: id) == nil
        case .wordSet(let id): preferences.preferences.widgetWordSet(id: id) == nil
        }
    }
}

extension LockScreenSettings {
    func source(of kind: LockScreenPage.Kind) -> LockScreenSource {
        switch kind {
        case .underClock: underClock.source
        case .aboveClock: aboveClock.source
        case .due: dueSource
        case .live: live.source
        }
    }

    mutating func setSource(_ source: LockScreenSource, of kind: LockScreenPage.Kind) {
        // A set has an order of its own, everything else is best shuffled.
        let order: LockScreenOrder = if case .wordSet = source { .inOrder } else { .shuffled }
        switch kind {
        case .underClock, .aboveClock:
            guard self.source(of: kind) != source else { return }
            self[word: kind].source = source
            self[word: kind].order = order
            self[word: kind].cardID = nil
        case .due: dueSource = source
        case .live:
            live.source = source
            live.order = order
        }
    }

    subscript(word kind: LockScreenPage.Kind) -> LockWordSettings {
        get { kind == .aboveClock ? aboveClock : underClock }
        set { if kind == .aboveClock { aboveClock = newValue } else { underClock = newValue } }
    }
}

// MARK: - Parts of every page

/// A scrolling page that has the words of the learner at hand.
struct LockScreenPageBody<Content: View>: View {
    @Environment(AppEnvironment.self) private var app
    let title: LocalizedStringKey
    @ViewBuilder let content: (WidgetSnapshot) -> Content
    /// Nil until it is read for the first time.
    @State private var snapshot: WidgetSnapshot?

    private struct Trigger: Equatable {
        let sets: [WidgetWordSet]
        let isActive: Bool
        let dataVersion: Int
    }
    @State private var dataVersion = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let snapshot { content(snapshot) }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .pageBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .onLibraryChange { dataVersion += 1 }
        .task(id: Trigger(sets: app.preferences.preferences.widgetWordSets, isActive: app.isActive, dataVersion: dataVersion)) {
            guard let built = try? await app.maintenance.buildSnapshot().get(), !Task.isCancelled else { return }
            snapshot = built
        }
    }
}

struct LockScreenNote: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(AppFont.caption())
            .foregroundStyle(AppColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .padding(.top, -6)
    }
}

/// Something is wrong, and what can be done about it.
struct LockScreenProblem: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupedSurface {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(AppColor.danger)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(AppFont.fieldValue()).foregroundStyle(AppColor.textPrimary)
                        Text(text).font(AppFont.body()).foregroundStyle(AppColor.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .accessibilityElement(children: .combine)
            }
            PrimaryActionButton(title: button, action: action)
                .accessibilityIdentifier("lock.problem.action")
        }
    }
}

struct LockScreenHelpRow: View {
    @Environment(AppEnvironment.self) private var app

    var body: some View {
        GroupedSurface {
            SettingsRow(title: "How to add it") { app.open(.help) }
                .accessibilityIdentifier("lock.help")
        }
    }
}

struct ChoiceRow<Choice: Hashable>: View {
    let title: LocalizedStringKey
    let choices: [Choice]
    let selection: Choice
    let name: (Choice) -> String
    let identifier: String
    let choose: (Choice) -> Void

    var body: some View {
        MenuRow(title: title, value: name(selection)) {
            ForEach(choices, id: \.self) { choice in
                Button { choose(choice) } label: {
                    if choice == selection {
                        Label(name(choice), systemImage: "checkmark")
                    } else {
                        Text(verbatim: name(choice))
                    }
                }
            }
        }
        .accessibilityIdentifier(identifier)
    }
}

/// Source, which words, order and how many at once: the same for a widget and for Live words.
struct LockWordsRows: View {
    @Environment(AppEnvironment.self) private var app
    let kind: LockScreenPage.Kind
    let words: LockScreenWords
    let order: LockScreenOrder
    /// Nil hides the row.
    let count: Int?
    let maxCount: Int
    let setWords: (LockScreenWords) -> Void
    let setOrder: (LockScreenOrder) -> Void
    let setCount: (Int) -> Void

    private var source: LockScreenSource { app.lockScreen.source(of: kind) }

    var body: some View {
        LockSourceRow(kind: kind)
        SettingsDivider()
        ChoiceRow(
            title: "Which words", choices: LockScreenWords.allCases, selection: words,
            name: { L10n.text($0.title) }, identifier: "lock.words", choose: setWords
        )
        SettingsDivider()
        ChoiceRow(
            title: "Order", choices: LockScreenOrder.allCases, selection: order,
            name: orderName, identifier: "lock.order", choose: setOrder
        )
        if let count {
            SettingsDivider()
            ChoiceRow(
                title: "Words at once", choices: Array(1...maxCount), selection: count,
                name: { $0.formatted() }, identifier: "lock.count", choose: setCount
            )
        }
    }

    private func orderName(_ order: LockScreenOrder) -> String {
        if order == .inOrder, case .wordSet = source { return L10n.text("As in the set") }
        return L10n.text(order.title)
    }
}

struct LockSourceRow: View {
    @Environment(AppEnvironment.self) private var app
    let kind: LockScreenPage.Kind

    var body: some View {
        SettingsRow(title: "Source", value: app.name(of: app.lockScreen.source(of: kind))) { app.open(.source(kind)) }
            .accessibilityIdentifier("lock.source")
    }
}

/// What the choice of words leads to, when it is not what the learner would expect.
struct LockWordsNote: View {
    let snapshot: WidgetSnapshot
    let source: LockScreenSource
    let words: LockScreenWords

    var body: some View {
        if let text { LockScreenNote(text: text) }
    }

    private var text: String? {
        guard let deck = LockScreenDeck(snapshot: snapshot, source: source, words: words, at: Date()),
              let all = snapshot.cards(of: source)?.count, all > 0 else { return nil }
        if deck.isReplacement {
            return L10n.text(words == .due
                ? "Nothing is due right now. The words that come next are shown."
                : "Every word here is learned. All of them are shown.")
        }
        return deck.total < all ? L10n.format("%lld of %lld words are shown.", deck.total, all) : nil
    }
}

// MARK: - Overview

private struct LockScreenOverview: View {
    @Environment(AppEnvironment.self) private var app
    @State private var placed = PlacedLockWidgets()

    var body: some View {
        LockScreenPageBody(title: "Lock Screen") { snapshot in
            if snapshot.isEmpty {
                EmptyStateView(
                    title: "No words yet",
                    message: "First add words. Then put a widget on your Lock Screen.",
                    actionTitle: "Add words"
                ) { app.router.presentEditor(.new(stackID: app.library.defaultStack()?.id)) }
            } else {
                example(snapshot)
                rows
            }
            LockScreenHelpRow()
        }
        .task(id: app.isActive) {
            placed = await .current()
            await app.liveWords.refresh()
        }
    }

    private func example(_ snapshot: WidgetSnapshot) -> some View {
        func content(_ settings: LockWordSettings) -> LockWordContent {
            LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: [Date()])[0]
        }
        var line = ""
        if case .words(let cards) = content(app.lockScreen.aboveClock), let card = cards.first {
            line = LockWordTexts(card, app.lockScreen.aboveClock).line
        }
        return VStack(spacing: 10) {
            VStack(spacing: 18) {
                LockScreenExample(
                    line: line, words: content(app.lockScreen.underClock), settings: app.lockScreen.underClock,
                    due: .due(snapshot.dueCount(of: app.lockScreen.dueSource) ?? 0)
                )
                LiveWordsExample(snapshot: snapshot, settings: app.lockScreen.live)
            }
            .padding(.horizontal, 10)
            .padding(.top, 18)
            .padding(.bottom, 10)
            .background(LockScreenWallpaper())
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            Text("An example. You add the widgets to the screen yourself.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
    }

    private var rows: some View {
        GroupedSurface {
            row("Word under the clock", .underClock, placed.underClock)
            SettingsDivider()
            row("Line above the clock", .aboveClock, placed.aboveClock)
            SettingsDivider()
            row("Words to review", .due, placed.due)
            SettingsDivider()
            SettingsRow(title: "Live words", detail: liveText) { app.open(.settings(.live)) }
                .accessibilityIdentifier("lock.live")
        }
    }

    private func row(_ title: String, _ kind: LockScreenPage.Kind, _ placed: PlacedLockWidgets.Kind) -> some View {
        let source = placed.hasOwnSource && placed.count > 1
            ? L10n.text("Different sources") : app.name(of: app.lockScreen.source(of: kind))
        let detail = switch placed.count {
        case 0: L10n.text("Not added yet")
        case _ where placed.hasOwnSource && placed.count == 1: L10n.text("Added")
        case 1: L10n.text("Added") + " · " + source
        default: L10n.format("Added: %lld", placed.count) + " · " + source
        }
        return SettingsRow(title: title, detail: detail) { app.open(.settings(kind)) }
            .accessibilityIdentifier("lock.\(kind)")
    }

    private var liveText: String {
        if let end = app.liveWords.runningUntil { return L10n.format("Until %@", L10n.time(end)) }
        if let next = app.liveWords.planned.first { return L10n.format("Next: %@", L10n.dateTime(next)) }
        return L10n.text("Not started")
    }
}

// MARK: - Settings of a widget

private struct LockWidgetSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    let kind: LockScreenPage.Kind

    private var settings: LockWordSettings { app.lockScreen[word: kind] }
    private var source: LockScreenSource { app.lockScreen.source(of: kind) }

    private var title: LocalizedStringKey {
        switch kind {
        case .aboveClock: "Line above the clock"
        case .due: "Words to review"
        default: "Word under the clock"
        }
    }

    var body: some View {
        LockScreenPageBody(title: title) { snapshot in
            example(snapshot)
            if app.isMissing(source) {
                LockScreenProblem(
                    title: "Source not found", text: "Choose where the words come from.", button: "Choose source"
                ) { app.open(.source(kind)) }
            } else if kind == .due {
                GroupedSurface { LockSourceRow(kind: .due) }
                LockScreenNote(text: L10n.text("Tap the number to start or continue the review. A check mark means that nothing is due right now."))
            } else {
                choices(snapshot)
            }
            LockScreenHelpRow()
        }
    }

    private func example(_ snapshot: WidgetSnapshot) -> some View {
        let content = LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: [Date()])[0]
        return ZStack {
            LockScreenWallpaper()
            Group {
                switch kind {
                case .aboveClock:
                    LockWordLine(content: content, settings: settings)
                        .font(AppFont.font(18, .semibold, upTo: 20))
                        .lineLimit(1)
                        .frame(maxWidth: 250)
                case .due:
                    HStack(spacing: 24) {
                        LockDueCircle(content: .due(max(1, snapshot.dueCount(of: source) ?? 0)), isExample: true).frame(width: 72, height: 72)
                        LockDueCircle(content: .due(0), isExample: true).frame(width: 72, height: 72)
                    }
                default:
                    LockWordRectangle(content: content, settings: settings, isExample: true).frame(width: 160, height: 72)
                }
            }
            .foregroundStyle(.white)
            .allowsHitTesting(false)
        }
        .frame(height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lock.example")
    }

    @ViewBuilder
    private func choices(_ snapshot: WidgetSnapshot) -> some View {
        let stays = settings.interval == .never
        GroupedSurface {
            if stays {
                LockSourceRow(kind: kind)
            } else {
                LockWordsRows(
                    kind: kind, words: settings.words, order: settings.order,
                    count: kind == .underClock ? settings.count : nil, maxCount: 2,
                    setWords: { value in change { $0.words = value } },
                    setOrder: { value in change { $0.order = value } },
                    setCount: { value in change { $0.count = value } }
                )
            }
        }
        if !stays { LockWordsNote(snapshot: snapshot, source: source, words: settings.words) }

        GroupedSurface {
            ChoiceRow(
                title: "Change word", choices: LockScreenInterval.allCases, selection: settings.interval,
                name: { L10n.text($0.title) }, identifier: "lock.interval"
            ) { interval in
                let shown = LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: [Date()])[0]
                change {
                    // The word seen now is the one that stays.
                    if interval == .never, $0.interval != .never, case .words(let cards) = shown { $0.cardID = cards.first?.id }
                    $0.interval = interval
                }
            }
            if stays {
                SettingsDivider()
                SettingsRow(title: "Word", value: pinnedWord(snapshot)) { app.open(.word(kind)) }
                    .accessibilityIdentifier("lock.word")
            }
            SettingsDivider()
            LockDirectionRow(isTranslationFirst: settings.translationFirst) { value in change { $0.translationFirst = value } }
            SettingsDivider()
            SettingsToggleRow(
                title: settings.translationFirst ? "Show word" : "Show translation",
                isOn: Binding { settings.showsTranslation } set: { value in change { $0.showsTranslation = value } },
                accessibilityIdentifier: "lock.translation"
            )
            if kind == .underClock, settings.shownCount == 1 {
                SettingsDivider()
                LockTranscriptionRow(isOn: Binding { settings.showsTranscription } set: { value in change { $0.showsTranscription = value } })
            }
        }
        LockScreenNote(text: L10n.text(stays
            ? "This word stays until you choose another one. Widgets with a source of their own change every 30 minutes."
            : "iOS may change the word a few minutes later."))
        if kind == .aboveClock {
            LockScreenNote(text: L10n.text("There is room for about 25 letters. iOS cuts longer text. Tap the line to open the word."))
        }
    }

    private func pinnedWord(_ snapshot: WidgetSnapshot) -> String {
        guard case .words(let cards) = LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: [Date()])[0] else { return "" }
        return cards.first?.word ?? ""
    }

    private func change(_ edit: (inout LockWordSettings) -> Void) {
        app.changeLockScreen { edit(&$0[word: kind]) }
    }
}

struct LockDirectionRow: View {
    let isTranslationFirst: Bool
    let choose: (Bool) -> Void

    var body: some View {
        ChoiceRow(
            title: "Show first", choices: [false, true], selection: isTranslationFirst,
            name: { L10n.text($0 ? "Translation" : "Word") }, identifier: "lock.direction", choose: choose
        )
    }
}

struct LockTranscriptionRow: View {
    @Binding var isOn: Bool

    var body: some View {
        SettingsToggleRow(
            title: "Transcription", detail: "If you have written it for the word.", isOn: $isOn,
            accessibilityIdentifier: "lock.transcription"
        )
    }
}

// MARK: - Choosing the source and the word

private struct ChosenRow: View {
    let title: String
    var detail: String?
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(AppFont.fieldValue()).foregroundStyle(AppColor.textPrimary)
                    if let detail {
                        Text(verbatim: detail).font(AppFont.caption()).foregroundStyle(AppColor.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isChosen {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(AppColor.accentStrong)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct LockSourceView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let kind: LockScreenPage.Kind
    @State private var editor: WordSetEditing?

    var body: some View {
        LockScreenPageBody(title: "Source") { snapshot in
            GroupedSurface { row(.all, name: L10n.text("All words"), count: snapshot.stacks.reduce(0) { $0 + $1.cards.count }) }
            TitledGroup(title: "Stacks") {
                ForEach(Array(snapshot.stacks.enumerated()), id: \.element.id) { index, stack in
                    if index > 0 { SettingsDivider() }
                    row(.stack(stack.id), name: stack.name, count: stack.cards.count)
                }
            }
            // A review knows stacks only.
            if kind != .due {
                TitledGroup(title: "Word sets") {
                    ForEach(snapshot.wordSets) { set in
                        row(.wordSet(set.id), name: set.name, count: set.cards.count)
                        SettingsDivider()
                    }
                    ActionRow(title: "New word set", systemImage: "plus") {
                        editor = app.newWordSet()
                    }
                    .accessibilityIdentifier("lock.newSet")
                }
            }
        }
        .wordSetEditor($editor, app: app)
        .onChange(of: editor?.id) { closed, _ in
            // Closed without a word, the new set is not kept, and the source stays.
            guard editor == nil, let closed, app.preferences.preferences.widgetWordSet(id: closed)?.cardIDs.isEmpty == false else { return }
            app.changeLockScreen { $0.setSource(.wordSet(closed), of: kind) }
        }
    }

    private func row(_ source: LockScreenSource, name: String, count: Int) -> some View {
        ChosenRow(title: name, detail: L10n.format("%lld words", count), isChosen: app.lockScreen.source(of: kind) == source) {
            app.changeLockScreen { $0.setSource(source, of: kind) }
            dismiss()
        }
    }
}

private struct LockWordChoiceView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let kind: LockScreenPage.Kind
    @State private var search = ""

    var body: some View {
        LockScreenPageBody(title: "Word") { snapshot in
            SearchField(placeholder: "Search words", text: $search, accessibilityIdentifier: "lock.word.search")
            let cards = found(snapshot.cards(of: app.lockScreen.source(of: kind)) ?? [])
            LazyVStack(spacing: 0) {
                ForEach(cards) { card in
                    ChosenRow(title: card.word, detail: card.translation, isChosen: card.id == app.lockScreen[word: kind].cardID) {
                        app.changeLockScreen { $0[word: kind].cardID = card.id }
                        dismiss()
                    }
                    SettingsDivider()
                }
            }
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous))
        }
    }

    private func found(_ cards: [WidgetCardSnapshot]) -> [WidgetCardSnapshot] {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return cards }
        return cards.filter { $0.word.localizedStandardContains(text) || $0.translation.localizedStandardContains(text) }
    }
}
