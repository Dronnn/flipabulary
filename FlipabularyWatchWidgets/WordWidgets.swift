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

    static func entries(_ dates: [Date], count: Int) -> [WordEntry] {
        guard let words = WatchStore.loadWords() else { return [WordEntry(date: dates[0], content: .openPhone)] }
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
            WordWidgetView(entry: entry).environment(\.locale, entry.locale).widgetURL(entry.url)
        }
        .configurationDisplayName("Word and translation")
        .description("A new word every half hour.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .accessoryCorner])
    }
}

struct WordOnlyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchWordOnly", provider: WordProvider()) { entry in
            WordWidgetView(entry: entry, showsTranslation: false).environment(\.locale, entry.locale).widgetURL(entry.url)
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

    var body: some View {
        if case .words(let cards, let turns) = entry.content, let card = cards.first {
            switch family {
            case .accessoryInline:
                Label { Text(verbatim: line(card)) } icon: { Image(systemName: WatchSymbol.cards) }
                    .containerBackground(for: .widget) { Color.clear }
            case .accessoryCircular:
                ShortWordView(word: card.word).containerBackground(for: .widget) { Color.clear }
            case .accessoryCorner:
                Image(systemName: WatchSymbol.cards).font(.title3).foregroundStyle(WatchColor.accent).widgetAccentable()
                    .widgetLabel { Text(verbatim: card.word) }
                    .containerBackground(for: .widget) { Color.clear }
            default:
                if isInStack {
                    StackCardView(card: card, turns: isDimmed ? 0 : turns)
                        .containerBackground(for: .widget) { isDimmed ? WatchColor.ink : WatchColor.tile(card.id) }
                } else {
                    face(card).containerBackground(for: .widget) { Color.clear }
                }
            }
        } else {
            WidgetNoticeView(content: entry.content)
        }
    }

    private func line(_ card: WidgetCardSnapshot) -> String { showsTranslation ? "\(card.word) - \(card.translation)" : card.word }

    /// On the watch face: there are no buttons, a tap opens the card.
    private func face(_ card: WidgetCardSnapshot) -> some View {
        HStack(spacing: 7) {
            Capsule().fill(WatchColor.tile(card.id)).frame(width: 4).widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: card.word).font(WatchFont.font(18, .bold)).lineLimit(showsTranslation ? 1 : 2).minimumScaleFactor(0.6)
                    .foregroundStyle(WatchColor.text).widgetAccentable()
                if showsTranslation {
                    Text(verbatim: card.translation).font(WatchFont.font(16, .medium)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(WatchColor.text)
                }
                Group {
                    if let name = entry.sourceName { Text(verbatim: showsTranslation ? name : "\(name)  \(entry.position)") } else { Text(verbatim: entry.position) }
                }
                .font(WatchFont.font(12, .semibold)).lineLimit(1).foregroundStyle(WatchColor.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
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
                GeometryReader { room in
                    ZStack {
                        front.mask { window(isOpen: !showsBack, room: room.size) }
                        back.mask { window(isOpen: showsBack, room: room.size) }
                            .rotation3DEffect(.degrees(180), axis: (0, 1, 0))
                    }
                }
                .contentShape(.rect)
                .rotation3DEffect(.degrees(Double(turns) * 180), axis: (0, 1, 0), perspective: 0.4)
                .animation(.easeInOut(duration: 0.6), value: turns)
                .id(card.id)
                .transition(.push(from: .trailing))
            }
            .accessibilityLabel(Text(verbatim: showsBack ? "\(card.word), \(card.translation)" : card.word))
            .accessibilityHint("Turn over")
            if !isDimmed {
                Button(intent: TurnWatchWordIntent(turning: nil)) {
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold))
                        .frame(width: 34, height: 34)
                        .background(ink.opacity(0.14), in: .circle)
                }
                .accessibilityLabel("Next")
            }
        }
        .foregroundStyle(isDimmed ? WatchColor.secondary : ink)
        .buttonStyle(.plain)
    }
}

private extension StackCardView {
    var front: some View {
        Text(verbatim: card.word).font(WatchFont.font(18, .bold)).lineLimit(2).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    var back: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: card.word).font(WatchFont.font(14, .semibold)).lineLimit(1).minimumScaleFactor(0.7).opacity(0.8)
            Text(verbatim: card.translation).font(WatchFont.font(21, .bold)).lineLimit(2).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// The end of a very wide mask passes the words just while the card stands on its edge, as in the widget of the phone.
    func window(isOpen: Bool, room: CGSize) -> some View {
        Color.black.frame(width: room.width * 20, height: room.height).offset(x: isOpen ? 0 : room.width * 20)
    }
}

/// "der Zug": the small word above, the one that matters large.
private struct ShortWordView: View {
    let word: String

    var body: some View {
        let parts = word.split(separator: " ", maxSplits: 1)
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -2) {
                if parts.count == 2, parts[0].count <= 4 {
                    Text(verbatim: String(parts[0])).font(WatchFont.font(10, .semibold)).foregroundStyle(WatchColor.secondary)
                    main(String(parts[1]))
                } else {
                    main(word)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func main(_ text: String) -> some View {
        Text(verbatim: text).font(WatchFont.font(16, .bold)).lineLimit(1).minimumScaleFactor(0.45).foregroundStyle(WatchColor.text).widgetAccentable()
    }
}

private struct TwoWordsView: View {
    let entry: WordEntry

    var body: some View {
        if case .words(let cards, _) = entry.content {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(cards) { card in
                    HStack(spacing: 6) {
                        Capsule().fill(WatchColor.tile(card.id)).frame(width: 4).widgetAccentable()
                        Text(verbatim: card.word).font(WatchFont.font(15, .bold)).foregroundStyle(WatchColor.text).widgetAccentable().layoutPriority(1)
                        Text(verbatim: card.translation).font(WatchFont.font(13, .medium)).foregroundStyle(WatchColor.secondary)
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxHeight: 26)
                    .accessibilityElement(children: .combine)
                }
            }
            .containerBackground(for: .widget) { WatchColor.ink }
        } else {
            WidgetNoticeView(content: entry.content)
        }
    }
}

enum WatchSymbol {
    static let cards = "rectangle.portrait.on.rectangle.portrait.angled.fill"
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
