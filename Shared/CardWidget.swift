import AppIntents
import SwiftUI
import WidgetKit

/// Where one card stopped. Cards with different words go on independently.
struct WidgetCardPosition: Codable, Equatable, Sendable {
    var last: UUID?
    var place = LockScreenDeck.Place()
    /// Counts the turns: the card always turns on in the same direction.
    var turns = 0

    var showsBack: Bool { turns % 2 == 1 }

    private static func key(_ source: LockScreenSource) -> String { "flipabulary.card." + source.text }

    static func load(_ source: LockScreenSource, _ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) -> Self {
        defaults?.data(forKey: key(source)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    func save(_ source: LockScreenSource, _ defaults: UserDefaults? = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID)) {
        defaults?.set(try? JSONEncoder().encode(self), forKey: Self.key(source))
    }

    /// The word on the card. The one shown last stays, also when the library changed around it.
    func card(in deck: inout LockScreenDeck) -> WidgetCardSnapshot? {
        let round = deck.cards(at: .init(round: place.round), count: .max)
        return round.first { $0.id == last } ?? deck.cards(at: place, count: 1).first ?? round.first
    }

    /// The word to show. When another one had to take the place of a deleted or learned word, it shows its front.
    mutating func settle(in deck: inout LockScreenDeck) -> WidgetCardSnapshot? {
        let card = card(in: &deck)
        if card?.id != last, showsBack { turns += 1 }
        last = card?.id
        return card
    }

    mutating func turn(in deck: inout LockScreenDeck) {
        guard settle(in: &deck) != nil else { return }
        turns += 1
    }

    mutating func goOn(in deck: inout LockScreenDeck) {
        place = deck.place(after: settle(in: &deck)?.id, at: place, count: 1)
        last = deck.cards(at: place, count: 1).first?.id
        // The next word shows its front without turning back through the old one.
        turns += showsBack ? 1 : 0
    }
}

extension WidgetSnapshot {
    func cardDeck(_ source: LockScreenSource) -> LockScreenDeck? {
        LockScreenDeck(snapshot: self, source: source, words: .unlearned, order: .shuffled, at: .now)
    }

    /// The words of a widget: its own choice, or the one of the app while the widget has none.
    func source(_ chosen: WidgetSourceEntity?) -> LockScreenSource {
        switch chosen?.kind {
        case .all: .all
        case .stack: chosen?.stackID.map(LockScreenSource.stack) ?? .all
        case .wordSet: chosen?.wordSetID.map(LockScreenSource.wordSet) ?? .all
        case nil: wordSet(id: defaultWordSetID).map { .wordSet($0.id) } ?? stack(id: defaultStackID).map { .stack($0.id) } ?? .all
        }
    }
}

/// Changes only what the widget shows. Repetitions are counted in the app alone.
struct TurnWidgetCardIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn over"
    static let isDiscoverable = false

    @Parameter(title: "Source") var source: String
    @Parameter(title: "Next") var goesOn: Bool

    init() {}

    init(_ source: LockScreenSource, goesOn: Bool) {
        self.source = source.text
        self.goesOn = goesOn
    }

    /// On the main actor and without a pause: two quick taps never work on the same old place.
    @MainActor
    func perform() async throws -> some IntentResult {
        guard let source = LockScreenSource(text: source), let snapshot = WidgetSnapshotStore.shared.load(),
              var deck = snapshot.cardDeck(source) else { return .result() }
        var position = WidgetCardPosition.load(source)
        if goesOn {
            position.goOn(in: &deck)
        } else {
            position.turn(in: &deck)
        }
        position.save(source)
        return .result()
    }
}

struct WidgetCardEntry: TimelineEntry {
    enum Content: Hashable, Sendable {
        case card(WidgetCardSnapshot, turns: Int)
        case noWords, sourceDeleted
    }

    let date: Date
    let content: Content
    let source: LockScreenSource
    let look: WidgetLook
    let languageCode: String?

    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .current }

    var url: URL {
        switch content {
        case .card(let card, _): AppLinks.card(id: card.id)
        case .noWords: AppLinks.newWord
        case .sourceDeleted: AppLinks.words(stackID: nil)
        }
    }
}

struct CardProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WidgetCardEntry { Self.sample }

    func snapshot(for configuration: CardConfigurationIntent, in context: Context) async -> WidgetCardEntry {
        context.isPreview ? Self.sample : Self.entry(configuration)
    }

    func timeline(for configuration: CardConfigurationIntent, in context: Context) async -> Timeline<WidgetCardEntry> {
        // Without a snapshot, like before the first unlock after a restart, nobody would call again.
        Timeline(entries: [Self.entry(configuration)], policy: WidgetSnapshotStore.shared.load() == nil ? .after(.now.addingTimeInterval(900)) : .never)
    }

    private static func entry(_ configuration: CardConfigurationIntent) -> WidgetCardEntry {
        let snapshot = WidgetSnapshotStore.shared.load() ?? .empty
        let source = snapshot.source(configuration.source)
        return entry(snapshot, source: source, position: .load(source), look: configuration.look)
    }

    static func entry(_ snapshot: WidgetSnapshot, source: LockScreenSource, position: WidgetCardPosition, look: WidgetLook) -> WidgetCardEntry {
        var deck = snapshot.cardDeck(source), position = position
        let content: WidgetCardEntry.Content = if deck == nil { .sourceDeleted } else {
            position.settle(in: &deck!).map { .card($0, turns: position.turns) } ?? .noWords
        }
        return WidgetCardEntry(date: Date(), content: content, source: source, look: look, languageCode: snapshot.languageCode)
    }

    private static var sample: WidgetCardEntry {
        WidgetCardEntry(
            date: Date(), content: .card(WidgetSnapshot.galleryPlaceholder.stacks[0].cards[3], turns: 1), source: .all, look: .cards, languageCode: nil
        )
    }
}

struct FlipabularyCardWidget: Widget {
    static let kind = "FlipabularyCardWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: CardConfigurationIntent.self, provider: CardProvider()) { entry in
            CardWidgetView(entry: entry)
                .environment(\.locale, entry.locale)
                .containerBackground(for: .widget) { AppColor.page }
        }
        .configurationDisplayName("Word card")
        .description("One word at a time. Turn it over to see the translation. Your repetitions do not change.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct CardWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetCardEntry
    var familyOverride: WidgetFamily?

    private var isSmall: Bool { (familyOverride ?? family) == .systemSmall }

    var body: some View {
        Group {
            switch entry.content {
            case .card(let card, let turns):
                VStack(spacing: 8) {
                    face(card, turns: turns)
                    buttons
                }
            case .noWords: WidgetEmptyState(title: "No words yet", message: "Add words in Flipabulary.")
            case .sourceDeleted: WidgetEmptyState(title: "Deleted", message: "Choose other words in Edit Widget.")
            }
        }
        .padding(10)
        .widgetURL(entry.url)
    }

    private func face(_ card: WidgetCardSnapshot, turns: Int) -> some View {
        let showsBack = turns % 2 == 1
        let color = entry.look == .cards ? AppColor.initialColor(for: card.id) : AppColor.surface
        return GeometryReader { room in
            ZStack {
                side(card, back: false, room: room.size).mask { window(isOpen: !showsBack, room: room.size) }
                side(card, back: true, room: room.size).mask { window(isOpen: showsBack, room: room.size) }
                    .rotation3DEffect(.degrees(180), axis: (0, 1, 0))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetFill(color, radius: 16)
        .rotation3DEffect(.degrees(Double(turns) * 180), axis: (0, 1, 0), perspective: 0.4)
        .animation(.easeInOut(duration: 0.6), value: turns)
        // The next word comes in from the side.
        .id(card.id)
        .transition(.push(from: .trailing))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: showsBack ? "\(card.word), \(card.translation)" : card.word))
    }

    /// Twenty cards wide, so its end passes the words only while the card stands on its edge, and the sides never show through.
    /// It moves with the turn: an animation of its own would take the words off the card in a widget. Opacity from 10 to -9
    /// does the same in the app, but a widget multiplies the color with it, and dark words turn white.
    private func window(isOpen: Bool, room: CGSize) -> some View {
        let width = room.width * 20
        return Color.black.frame(width: width, height: room.height).offset(x: isOpen ? 0 : width)
    }

    private func side(_ card: WidgetCardSnapshot, back: Bool, room: CGSize) -> some View {
        let sizes = WidgetWordSizes(card, largest: isSmall ? 23 : 32, room: CGSize(width: room.width - 20, height: room.height - 15))
        return VStack(spacing: 3) {
            Text(verbatim: card.word)
                .font(AppFont.font(sizes.word, .bold, upTo: sizes.word))
                .foregroundStyle(AppColor.textPrimary)
                .widgetLines(sizes.wordLines)
            if back {
                Text(verbatim: card.translation)
                    .font(AppFont.font(sizes.translation, .medium, upTo: sizes.translation))
                    .foregroundStyle(AppColor.textPrimary.opacity(0.82))
                    .widgetLines(sizes.translationLines)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(intent: TurnWidgetCardIntent(entry.source, goesOn: false)) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90").font(.system(size: 14, weight: .bold))
                    if !isSmall { Text("Turn over").widgetButtonText() }
                }
                .frame(width: isSmall ? 44 : nil, height: 36)
                .frame(maxWidth: isSmall ? nil : .infinity)
                .foregroundStyle(AppColor.onAccent)
                .widgetFill(AppColor.accentStrong, radius: 18)
            }
            .accessibilityLabel("Turn over")
            Button(intent: TurnWidgetCardIntent(entry.source, goesOn: true)) {
                Text("Next").widgetButtonText()
                    .frame(maxWidth: .infinity).frame(height: 36)
                    .foregroundStyle(AppColor.accentInk)
                    .widgetFill(AppColor.accentSoft, radius: 18)
            }
        }
        .buttonStyle(.plain)
    }
}

extension View {
    func widgetButtonText() -> some View {
        font(AppFont.font(14, .bold, upTo: 14)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6)
    }
}
