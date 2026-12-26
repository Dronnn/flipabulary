import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - What the card holds

/// "Live words": a card with own words on the Lock Screen. The button "Next" changes them, nothing else does.
struct LiveWordsAttributes: ActivityAttributes {
    typealias ContentState = LiveWordsState

    let startsAt: Date
}

struct LiveWordsState: Codable, Hashable, Sendable {
    struct Word: Codable, Hashable, Identifiable, Sendable {
        let id: UUID
        let word: String
        let translation: String
        let phonetic: String?
    }

    /// Here and not in the attributes: the duration can be changed while the card is up.
    var endsAt: Date
    var words: [Word]
    var place: LockScreenDeck.Place
    var total: Int
    var sourceName: String?
    /// Room for so many words, also when the last ones of a round are fewer.
    var count: Int
    var translationFirst: Bool
    var translation: LiveWordsTranslation
    var color: LiveWordsColor
    var isRevealed = false
    var languageCode: String?
    /// The appearance of iOS when the card was changed last. The card cannot ask itself: on the Lock Screen iOS says
    /// "dark" in both appearances, also to colors of the asset catalog (iOS 26 and 27).
    var isDark: Bool?

    var showsSecond: Bool { translation == .shown || (translation == .byTap && isRevealed) }
    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .current }
}

extension LiveWordsState {
    /// All of it has to fit into 4 KB, in any script: one emoji can take 25 bytes.
    private static let longestText = 90, mostBytes = 300

    /// Nil when there is nothing to show.
    init?(
        snapshot: WidgetSnapshot, settings: LiveWordsSettings, after last: UUID?, place: LockScreenDeck.Place, startsAt: Date, now: Date
    ) {
        guard var deck = LockScreenDeck(
            snapshot: snapshot, source: settings.source, words: settings.words, order: settings.order, at: now
        ), deck.total > 0 else { return nil }
        let next = deck.place(after: last, at: place, count: settings.count)
        self.init(deck: &deck, place: next, snapshot: snapshot, settings: settings, startsAt: startsAt)
    }

    /// The same words with changed settings or texts. When they are not there any more, the next ones.
    func refreshed(snapshot: WidgetSnapshot, settings: LiveWordsSettings, startsAt: Date, now: Date) -> LiveWordsState? {
        guard var deck = LockScreenDeck(
            snapshot: snapshot, source: settings.source, words: settings.words, order: settings.order, at: now
        ), deck.total > 0 else { return nil }
        let round = deck.cards(at: .init(round: place.round), count: .max)
        var start = round.firstIndex { $0.id == words.first?.id } ?? (place.start < round.count ? place.start : 0)
        // Room for more words is filled, also near the end of the round.
        if settings.count != count { start = min(start, max(0, round.count - settings.count)) }
        var state = LiveWordsState(
            deck: &deck, place: .init(round: place.round, start: start), snapshot: snapshot, settings: settings, startsAt: startsAt
        )
        state.isRevealed = isRevealed && state.words.first?.id == words.first?.id
        return state
    }

    private init(
        deck: inout LockScreenDeck, place: LockScreenDeck.Place, snapshot: WidgetSnapshot, settings: LiveWordsSettings, startsAt: Date
    ) {
        func short(_ text: String) -> String {
            guard text.count > Self.longestText || text.utf8.count > Self.mostBytes else { return text }
            var short = String(text.prefix(Self.longestText - 1))
            while short.utf8.count > Self.mostBytes { short.removeLast() }
            return short + "…"
        }
        endsAt = startsAt.addingTimeInterval(Double(settings.hours) * 3_600)
        words = deck.cards(at: place, count: settings.count).map { card in
            Word(
                id: card.id, word: short(card.word), translation: short(card.translation),
                phonetic: settings.showsTranscription && settings.count == 1 ? card.phonetic.flatMap { $0.isEmpty ? nil : short($0) } : nil
            )
        }
        self.place = place
        total = deck.total
        sourceName = snapshot.name(of: settings.source).map(short)
        count = settings.count
        translationFirst = settings.translationFirst
        translation = settings.translation
        color = settings.color
        languageCode = snapshot.languageCode
    }
}

extension LiveWordsState {
    @MainActor
    func inSystemAppearance() -> Self {
        var state = self
        state.isDark = LiveWords.isSystemDark
        return state
    }
}

/// Where the learner stopped, so that the next card goes on from there.
struct LiveWordsPosition: Codable, Equatable, Sendable {
    var last: UUID?
    var place = LockScreenDeck.Place()

    private static let key = "flipabulary.liveWords.position"

    static func load(_ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) -> LiveWordsPosition {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    init() {}

    init(_ state: LiveWordsState) {
        last = state.words.last?.id
        place = state.place
    }

    func save(_ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) {
        defaults?.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

// MARK: - Starting and changing

enum LiveWords {
    typealias Card = Activity<LiveWordsAttributes>

    enum Problem: Error, Equatable {
        case noWords, switchedOff, refused
    }

    static var cards: [Card] { Card.activities.filter { !isPlanned($0) } }

    static var running: Card? {
        cards.first { ($0.activityState == .active || $0.activityState == .stale) && $0.content.state.endsAt > Date() }
    }

    /// Waits for its day.
    static func isPlanned(_ card: Card) -> Bool {
        if #available(iOS 26, *) { card.activityState == .pending } else { false }
    }

    /// The appearance of iOS, not the one chosen in the app: the Lock Screen belongs to iOS.
    @MainActor
    static var isSystemDark: Bool { UIScreen.main.traitCollection.userInterfaceStyle == .dark }

    static func content(_ state: LiveWordsState) -> ActivityContent<LiveWordsState> {
        ActivityContent(state: state, staleDate: state.endsAt)
    }

    @MainActor private static var last: Task<Void, Never>?

    /// The buttons, a start and a refresh of the app change the card one after the other: each one builds on what
    /// the one before has left.
    @MainActor
    static func inTurn<Result: Sendable>(_ work: @escaping @MainActor () async -> Result) async -> Result {
        let before = last
        let task = Task { @MainActor in
            await before?.value
            return await work()
        }
        last = Task { _ = await task.value }
        return await task.value
    }

    /// One card at a time: a new start replaces the old card and the planned ones it would overlap. When iOS refuses,
    /// the old card stays.
    static func start() async throws(Problem) {
        if let problem = await inTurn({ await startCard() }) { throw problem }
    }

    @MainActor
    private static func startCard() async -> Problem? {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return .switchedOff }
        let now = Date(), position = LiveWordsPosition.load()
        guard let snapshot = WidgetSnapshotStore.shared.load(), let state = LiveWordsState(
            snapshot: snapshot, settings: snapshot.lockScreen.live, after: position.last, place: position.place, startsAt: now, now: now
        )?.inSystemAppearance() else { return .noWords }
        func request() throws -> Card {
            try Card.request(attributes: LiveWordsAttributes(startsAt: now), content: content(state))
        }
        var card: Card?
        do {
            card = try request()
        } catch ActivityAuthorizationError.targetMaximumExceeded, ActivityAuthorizationError.globalMaximumExceeded {
            // The planned ones may take all the room. The app plans them again.
            for planned in Card.activities where isPlanned(planned) { await planned.end(nil, dismissalPolicy: .immediate) }
            card = try? request()
        } catch {}
        guard let card else { return .refused }
        for other in Card.activities where other.id != card.id && (!isPlanned(other) || other.attributes.startsAt < state.endsAt) {
            await other.end(nil, dismissalPolicy: .immediate)
        }
        LiveWordsPosition(state).save()
        return nil
    }

    /// Planned ones stay.
    static func end() async {
        await inTurn { await endCards() }
    }

    @MainActor
    private static func endCards() async {
        for card in cards { await card.end(nil, dismissalPolicy: .immediate) }
    }

    /// iOS takes an update over a moment after the call has returned. Until then the card still tells its old state, and
    /// the next change would build on that. False when the card never shows it, like one that was swiped away.
    @MainActor @discardableResult
    static func change(_ card: Card, to state: LiveWordsState) async -> Bool {
        await card.update(content(state))
        for _ in 0..<50 {
            if card.activityState == .ended || card.activityState == .dismissed { return false }
            if card.content.state == state { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    static func next() async {
        await inTurn {
            guard let card = running else { return await endCards() }
            let shown = card.content.state
            guard let snapshot = WidgetSnapshotStore.shared.load(), let state = LiveWordsState(
                snapshot: snapshot, settings: snapshot.lockScreen.live,
                after: shown.words.last?.id, place: shown.place, startsAt: card.attributes.startsAt, now: Date()
            )?.inSystemAppearance() else { return }
            LockScreenUsage.recordNow()
            // A word nobody saw comes again.
            if await change(card, to: state) { LiveWordsPosition(state).save() }
        }
    }

    static func toggleTranslation() async {
        await inTurn {
            guard let card = running else { return await endCards() }
            var state = card.content.state.inSystemAppearance()
            state.isRevealed.toggle()
            await change(card, to: state)
        }
    }
}

struct NextLiveWordsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Next words"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await LiveWords.next()
        return .result()
    }
}

struct ShowLiveTranslationIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Show translation"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await LiveWords.toggleTranslation()
        return .result()
    }
}

/// For the Shortcuts app: on iOS 18 it can start the card at a chosen time.
struct StartLiveWordsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Live words"
    static let description = IntentDescription("Puts your words on the Lock Screen.")

    func perform() async throws -> some IntentResult {
        try await LiveWords.start()
        return .result()
    }
}

// MARK: - The card

struct LiveWordsPalette {
    /// Background, text, secondary text, button, soft button, text on the button.
    typealias Tones = [String]

    let background, text, secondary, button, soft, onButton: Color

    /// A color is a pair: the dark one belongs to the dark appearance of iOS.
    init(_ color: LiveWordsColor, isDark: Bool) {
        self.init(isDark ? Self.dark(color) : Self.light(color))
    }

    init(_ state: LiveWordsState) {
        self.init(state.color, isDark: state.isDark ?? false)
    }

    static func light(_ color: LiveWordsColor) -> Tones {
        switch color {
        case .cream: ["#FBF3E4", "#4A4843", "#75715F", "#8A6A3A", "#EADBC1", "#FFFFFF"]
        case .mint: ["#CDE8D5", "#2F4A39", "#4A6656", "#2F6B49", "#B3D8BF", "#FFFFFF"]
        case .blue: ["#BFDDF3", "#28425A", "#46617A", "#2B628F", "#A2CAE8", "#FFFFFF"]
        case .sand: ["#F4E3B5", "#4E4220", "#6C5C36", "#7A5E14", "#E6CF92", "#FFFFFF"]
        case .lavender: ["#DDD6F3", "#3F3660", "#605781", "#5B4A9C", "#C7BDE9", "#FFFFFF"]
        }
    }

    static func dark(_ color: LiveWordsColor) -> Tones {
        switch color {
        case .cream: ["#1C1915", "#F3EDE2", "#B9AE98", "#D3A96D", "#383127", "#1C1915"]
        case .mint: ["#1D3328", "#E6F3EA", "#A5C4B1", "#8CCBA3", "#2F4D3D", "#1D3328"]
        case .blue: ["#182F45", "#E4F0FA", "#9FBDD6", "#86BFEB", "#284963", "#182F45"]
        case .sand: ["#3D3113", "#F8EDD0", "#D0BD8C", "#E5C264", "#594920", "#3D3113"]
        case .lavender: ["#2C2444", "#ECE7FA", "#B6ABD6", "#B9A6F0", "#433863", "#2C2444"]
        }
    }

    /// The Dynamic Island is always black, and so is the screen when it is dimmed.
    static let dark = LiveWordsPalette(["#15130F", "#F3EDE2", "#B9AE98", "#D3A96D", "#2F2A22", "#1E1B17"])

    private init(_ tones: Tones) {
        let colors = tones.map { Color(uiColor: UIColor(hex: $0)) }
        background = colors[0]
        text = colors[1]
        secondary = colors[2]
        button = colors[3]
        soft = colors[4]
        onButton = colors[5]
    }
}

/// Drawn on the Lock Screen, in the Dynamic Island and as the example in the app.
struct LiveWordsCard: View {
    /// In the app the buttons work without the system.
    struct Actions {
        let reveal: () -> Void
        let next: () -> Void
    }

    let state: LiveWordsState
    let palette: LiveWordsPalette
    var isIsland = false
    var hidesButtons = false
    var actions: Actions?

    private var isSingle: Bool { state.count == 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // In the Dynamic Island both stand beside the camera.
            if !isIsland {
                HStack(spacing: 8) {
                    LiveWordsSource(state: state, palette: palette)
                    Spacer(minLength: 0)
                    LiveWordsPlace(state: state, palette: palette)
                }
                .padding(.horizontal, 4)
            }

            if isSingle { single } else { several }
            Spacer(minLength: 4)
            if hidesButtons {
                if isSingle, state.showsSecond, let word = state.words.first { second(word).padding(.horizontal, 4) }
            } else {
                buttons
            }
        }
        .environment(\.locale, state.locale)
    }

    private var secondSize: CGFloat { isIsland ? 12 : 13 }

    private func first(_ word: LiveWordsState.Word) -> String { state.translationFirst ? word.translation : word.word }

    private func second(_ word: LiveWordsState.Word) -> some View {
        Text(verbatim: state.translationFirst ? word.word : word.translation)
            .font(AppFont.font(isSingle ? 19 : secondSize, .medium, upTo: isSingle ? (isIsland ? 19 : 21) : (isIsland ? 12 : 14)))
            .foregroundStyle(palette.secondary)
            .lineLimit(isSingle ? 2 : 1)
            .minimumScaleFactor(0.7)
            .privacySensitive()
    }

    @ViewBuilder
    private var single: some View {
        if let word = state.words.first {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: first(word))
                    .font(AppFont.font(isIsland ? 26 : 30, .bold, upTo: 32))
                    .foregroundStyle(palette.text)
                    .minimumScaleFactor(0.5)
                if let phonetic = word.phonetic, !state.translationFirst || state.showsSecond {
                    Text(verbatim: phonetic)
                        .font(AppFont.font(13, .medium, upTo: 14))
                        .foregroundStyle(palette.secondary)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .privacySensitive()
        }
    }

    private var several: some View {
        // Always the same height, so "Next" stays under the finger.
        let rows = state.count > 2 ? 2 : 1
        return VStack(spacing: isIsland ? 1 : 4) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(0..<2, id: \.self) { column in
                        cell(row * 2 + column).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, isIsland ? 0 : 3)
    }

    private func cell(_ index: Int) -> some View {
        let word = index < state.words.count ? state.words[index] : nil
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: word.map(first) ?? " ")
                .font(AppFont.font(isIsland ? 16 : 17, .bold, upTo: isIsland ? 16 : 18))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .privacySensitive()
            ZStack(alignment: .leading) {
                Text(verbatim: " ").font(AppFont.font(secondSize, .medium, upTo: isIsland ? 12 : 14))
                if let word {
                    if state.showsSecond {
                        second(word)
                    } else if state.translation == .byTap {
                        Capsule().fill(palette.soft).frame(width: 60 + CGFloat(index * 23 % 40), height: 9)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHidden(word == nil)
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if isSingle {
                if state.showsSecond, let word = state.words.first {
                    second(word).padding(.leading, 4)
                    Spacer(minLength: 0)
                } else if state.translation == .byTap {
                    button(ShowLiveTranslationIntent(), actions?.reveal) {
                        label(palette.soft, palette.button) {
                            Image(systemName: "eye")
                            Text(state.translationFirst ? "Show word" : "Show translation")
                        }
                    }
                } else {
                    Spacer(minLength: 0)
                }
            } else {
                if state.translation == .byTap {
                    button(ShowLiveTranslationIntent(), actions?.reveal) {
                        label(palette.soft, palette.button) { Image(systemName: state.isRevealed ? "eye.slash" : "eye") }
                            .frame(width: 62)
                    }
                    .accessibilityLabel(revealLabel)
                }
                Spacer(minLength: 0)
            }
            button(NextLiveWordsIntent(), actions?.next) {
                label(palette.button, palette.onButton) {
                    Text("Next")
                    Image(systemName: "arrow.right")
                }
                .frame(width: 130)
            }
        }
        .frame(height: isSingle ? (isIsland ? 40 : 44) : isIsland && state.count > 2 ? 32 : 36)
    }

    @ViewBuilder
    private func button(_ intent: some LiveActivityIntent, _ action: (() -> Void)?, @ViewBuilder label: () -> some View) -> some View {
        if let action {
            Button(action: action, label: label).buttonStyle(.plain)
        } else {
            Button(intent: intent, label: label).buttonStyle(.plain)
        }
    }

    private var revealLabel: Text {
        if state.isRevealed { return Text("Hide") }
        return state.translationFirst ? Text("Show all words") : Text("Show all translations")
    }

    private func label(_ background: Color, _ ink: Color, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 7, content: content)
            .font(AppFont.font(15, .bold, upTo: 16))
            .foregroundStyle(ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Where the words come from.
private struct LiveWordsSource: View {
    let state: LiveWordsState
    let palette: LiveWordsPalette

    var body: some View {
        Group {
            if let name = state.sourceName { Text(verbatim: name).privacySensitive() } else { Text("All words") }
        }
        .font(AppFont.font(12, .bold, upTo: 13))
        .foregroundStyle(palette.secondary)
        .lineLimit(1)
        .environment(\.locale, state.locale)
    }
}

private struct LiveWordsPlace: View {
    let state: LiveWordsState
    let palette: LiveWordsPalette

    var body: some View {
        let first = state.place.start + 1, last = state.place.start + state.words.count
        (first == last ? Text("\(first) of \(state.total)") : Text("\(first)–\(last) of \(state.total)"))
            .monospacedDigit()
            .font(AppFont.font(12, .medium, upTo: 13))
            .foregroundStyle(palette.secondary)
            .lineLimit(1)
            .environment(\.locale, state.locale)
    }
}

/// The time is over, and nobody has taken the card away yet.
private struct LiveWordsEnded: View {
    let palette: LiveWordsPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Live words have ended")
                .font(AppFont.font(18, .bold, upTo: 20))
                .foregroundStyle(palette.text)
            Text("Tap to open Flipabulary")
                .font(AppFont.font(14, .medium, upTo: 16))
                .foregroundStyle(palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(4)
    }
}

private extension ActivityViewContext<LiveWordsAttributes> {
    /// The word on the card. After the end the list of words.
    var url: URL? {
        (isStale ? AppLinks.words(stackID: nil) : state.words.first.map { AppLinks.card(id: $0.id) })?.fromLockScreen
    }
}

private struct LiveWordsLockScreen: View {
    @Environment(\.isLuminanceReduced) private var isDimmed
    let context: ActivityViewContext<LiveWordsAttributes>

    var body: some View {
        let palette = isDimmed ? .dark : LiveWordsPalette(context.state)
        Group {
            if context.isStale {
                LiveWordsEnded(palette: palette)
                    .environment(\.locale, context.state.locale)
            } else {
                LiveWordsCard(state: context.state, palette: palette, hidesButtons: isDimmed)
                    .frame(height: context.state.count == 1 ? 128 : context.state.count == 2 ? 104 : 138)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        // iOS changes its tint later than the texts, so the dark background of the dimmed screen is drawn here.
        .background(palette.background)
        .activityBackgroundTint(LiveWordsPalette(context.state).background)
        .activitySystemActionForegroundColor(LiveWordsPalette(context.state).text)
        .widgetURL(context.url)
    }
}

struct LiveWordsWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveWordsAttributes.self) { context in
            LiveWordsLockScreen(context: context)
        } dynamicIsland: { context in
            let word = context.isStale ? nil : context.state.words.first
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if !context.isStale { LiveWordsSource(state: context.state, palette: .dark).padding(.leading, 10) }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.isStale { LiveWordsPlace(state: context.state, palette: .dark).padding(.trailing, 10) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        LiveWordsEnded(palette: .dark).environment(\.locale, context.state.locale)
                    } else {
                        LiveWordsCard(state: context.state, palette: .dark, isIsland: true)
                            // iOS cuts the whole island at 160 points, about 105 are left under the camera.
                            .frame(height: context.state.count > 2 ? 104 : context.state.count == 2 ? 84 : 96)
                            .padding(.horizontal, 6)
                    }
                }
            } compactLeading: {
                sign
            } compactTrailing: {
                Text(verbatim: word.map { context.state.translationFirst ? $0.translation : $0.word } ?? "")
                    .font(AppFont.font(14, .bold, upTo: 15))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 76)
                    .privacySensitive()
            } minimal: {
                sign
            }
            .widgetURL(context.url)
        }
    }

    private var sign: some View {
        Text(verbatim: "F")
            .font(AppFont.font(18, .bold, upTo: 18))
            .foregroundStyle(LiveWordsPalette.dark.button)
            .frame(width: 23, height: 23)
            .accessibilityLabel(Text(verbatim: "Flipabulary"))
    }
}
