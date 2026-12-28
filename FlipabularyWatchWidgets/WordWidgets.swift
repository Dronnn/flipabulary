import AppIntents
import SwiftUI
import WidgetKit

struct WordEntry: TimelineEntry {
    enum Content: Hashable {
        /// One word, or two for the widget that shows two.
        case words([WidgetCardSnapshot], turns: Int)
        case noWords, sourceDeleted
        /// Nothing has come from the phone yet.
        case openPhone
    }

    let date: Date
    let content: Content
    var sourceName: String?
    var position = ""
    var languageCode: String?

    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .autoupdatingCurrent }
    var card: WidgetCardSnapshot? { if case .words(let cards, _) = content { cards.first } else { nil } }
    var url: URL? { card.map { AppLinks.card(id: $0.id) } }

    static let sample: WordEntry = {
        func card(_ word: String, _ translation: String) -> WidgetCardSnapshot {
            WidgetCardSnapshot(
                id: UUID(), word: word, translation: translation, lifecycle: "learning", repeatCount: 1, threshold: 13, createdAt: .now
            )
        }
        return WordEntry(date: .now, content: .words([card("la llave", "key"), card("el libro", "book")], turns: 0))
    }()
}

/// A new word every half hour, a day ahead: it changes without the app and without the phone.
struct WordProvider: TimelineProvider {
    var count = 1

    func placeholder(in context: Context) -> WordEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (WordEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entries([.now], count: count)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WordEntry>) -> Void) {
        let entries = Self.entries(LockWordRotation.dates(from: .now, interval: WatchWord.interval, calendar: .current), count: count)
        completion(Timeline(entries: entries, policy: entries.count > 1 ? .atEnd : .after(.now.addingTimeInterval(3_600))))
    }

    static func entries(_ dates: [Date], count: Int, words: WatchCopy? = WatchStore.loadWords()) -> [WordEntry] {
        guard let words else { return [WordEntry(date: dates[0], content: .openPhone)] }
        let choice: WatchChoice = WatchStore.read(.choice) ?? .init(), word: WatchWord = WatchStore.read(.word) ?? .init()
        guard var deck = words.wordDeck(choice.source, at: dates[0]) else {
            return [WordEntry(date: dates[0], content: .sourceDeleted, languageCode: words.snapshot.languageCode)]
        }
        guard deck.total > 0 else { return [WordEntry(date: dates[0], content: .noWords, languageCode: words.snapshot.languageCode)] }
        return dates.map { date in
            let step = word.step(at: date, calendar: .current), place = deck.place(ofTurn: step, count: count)
            let cards = deck.cards(at: place, count: count)
            return WordEntry(
                date: date, content: .words(cards, turns: cards.first.map { word.turns(of: $0.id, atStep: step) } ?? 0),
                sourceName: words.snapshot.name(of: choice.source), position: "\(place.start + 1)/\(deck.total)",
                languageCode: words.snapshot.languageCode
            )
        }
    }
}

struct WordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchWord", provider: WordProvider()) { entry in
            WordWidgetView(entry: entry).environment(\.locale, entry.locale)
        }
        .configurationDisplayName("Word and translation")
        .description("A new word every half hour.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .accessoryCorner])
    }
}

struct WordOnlyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchWordOnly", provider: WordProvider()) { entry in
            WordWidgetView(entry: entry, showsTranslation: false).environment(\.locale, entry.locale)
        }
        .configurationDisplayName("Word only")
        .description("A new word every half hour. A tap opens the card with the translation.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct TwoWordsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchTwoWords", provider: WordProvider(count: 2)) { entry in
            TwoWordsView(entry: entry).environment(\.locale, entry.locale).widgetURL(entry.url)
        }
        .configurationDisplayName("Two words")
        .description("Two words with their translations.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct WordWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var isInStack
    @Environment(\.isLuminanceReduced) private var isDimmed
    let entry: WordEntry
    var showsTranslation = true

    /// The round and the corner widget have room for the word only.
    private var hidesAnswer: Bool { !showsTranslation || family == .accessoryCircular || family == .accessoryCorner }

    var body: some View { content.widgetURL(hidesAnswer ? entry.url?.withAnswer : entry.url) }

    @ViewBuilder
    private var content: some View {
        if case .words(let cards, let turns) = entry.content, let card = cards.first {
            switch family {
            case .accessoryInline:
                Label { Text(verbatim: line(card)) } icon: { Image(systemName: WatchSymbol.cards) }
                    .containerBackground(for: .widget) { Color.clear }
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    WatchShortWord(word: card.word)
                }
                .containerBackground(for: .widget) { Color.clear }
            case .accessoryCorner:
                Image(systemName: WatchSymbol.cards).font(.title3).foregroundStyle(WatchColor.accent).widgetAccentable()
                    .widgetLabel { Text(verbatim: card.word) }
                    .containerBackground(for: .widget) { Color.clear }
            default:
                if isInStack {
                    StackCardView(card: card, turns: isDimmed ? 0 : turns)
                        .containerBackground(for: .widget) { isDimmed ? WatchColor.ink : WatchColor.tile(card.id) }
                } else {
                    WatchFaceWord(card: card, showsTranslation: showsTranslation, note: note).containerBackground(for: .widget) { Color.clear }
                }
            }
        } else {
            WidgetNoticeView(content: entry.content)
        }
    }

    private var note: String {
        guard let name = entry.sourceName else { return entry.position }
        return showsTranslation ? name : "\(name)  \(entry.position)"
    }

    private func line(_ card: WidgetCardSnapshot) -> String { showsTranslation ? "\(card.word) - \(card.translation)" : card.word }
}

/// In the Smart Stack: a tap turns the card, the round button goes on.
private struct StackCardView: View {
    @Environment(\.isLuminanceReduced) private var isDimmed
    @Environment(\.widgetRenderingMode) private var renderingMode
    let card: WidgetCardSnapshot
    let turns: Int

    private var showsBack: Bool { turns % 2 == 1 }
    private var ink: Color { isDimmed || renderingMode != .fullColor ? WatchColor.text : WatchColor.ink }

    var body: some View {
        HStack(spacing: 6) {
            Button(intent: TurnWatchWordIntent(turning: card.id)) {
                WatchTurningWord(card: card, turns: turns)
                .id(card.id)
                .transition(.push(from: .trailing))
            }
            .accessibilityLabel(Text(verbatim: showsBack ? "\(card.word), \(card.translation)" : card.word))
            .accessibilityHint("Turn over")
            if !isDimmed {
                Button(intent: TurnWatchWordIntent(turning: nil)) {
                    WatchNextSymbol(ink: ink)
                }
                .accessibilityLabel("Next")
            }
        }
        .foregroundStyle(isDimmed ? WatchColor.secondary : ink)
        .buttonStyle(.plain)
    }
}

private struct TwoWordsView: View {
    let entry: WordEntry

    var body: some View {
        if case .words(let cards, _) = entry.content {
            WatchTwoWords(cards: cards)
                .containerBackground(for: .widget) { WatchColor.ink }
        } else {
            WidgetNoticeView(content: entry.content)
        }
    }
}

struct WidgetNoticeView: View {
    @Environment(\.widgetFamily) private var family
    let content: WordEntry.Content

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                HStack(spacing: 8) {
                    Image(systemName: icon).font(.title2).foregroundStyle(WatchColor.accent).widgetAccentable()
                    Text(text).font(WatchFont.font(14, .semibold)).foregroundStyle(WatchColor.text).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
            case .accessoryInline: Text(text)
            default: Image(systemName: icon).font(.title3).foregroundStyle(WatchColor.accent).widgetAccentable()
            }
        }
        .containerBackground(for: .widget) { WatchColor.ink }
    }

    private var icon: String {
        switch content {
        case .openPhone: "iphone"
        case .sourceDeleted: "trash.fill"
        case .noWords, .words: "tray.fill"
        }
    }

    private var text: LocalizedStringKey {
        switch content {
        case .openPhone: "Open Flipabulary on your iPhone"
        case .sourceDeleted: "Choose other words."
        case .noWords, .words: "No words yet"
        }
    }
}

#if DEBUG
private struct SampleProvider {
    static func entry(_ turns: Int) -> WordEntry {
        guard case .words(let cards, _) = WordEntry.sample.content else { return .sample }
        return WordEntry(date: .now, content: .words(cards, turns: turns), sourceName: "Español A2", position: "4/25")
    }
}

#Preview("Word", as: .accessoryRectangular) { WordWidget() } timeline: {
    SampleProvider.entry(0)
    SampleProvider.entry(1)
    WordEntry(date: .now, content: .openPhone)
}
#Preview("Word only", as: .accessoryRectangular) { WordOnlyWidget() } timeline: { SampleProvider.entry(0) }
#Preview("Two words", as: .accessoryRectangular) { TwoWordsWidget() } timeline: { SampleProvider.entry(0) }
#Preview("Inline", as: .accessoryInline) { WordWidget() } timeline: { SampleProvider.entry(0) }
#Preview("Circle", as: .accessoryCircular) { WordWidget() } timeline: { SampleProvider.entry(0) }
#Preview("Corner", as: .accessoryCorner) { WordWidget() } timeline: { SampleProvider.entry(0) }
#endif
