import SwiftUI
import WidgetKit

// MARK: - A word under the clock or above it

struct LockWordEntry: TimelineEntry {
    let date: Date
    let content: LockWordContent
    let settings: LockWordSettings
    let languageCode: String?

    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .current }
}

struct LockWordProvider: AppIntentTimelineProvider {
    let settings: @Sendable (LockScreenSettings) -> LockWordSettings

    func placeholder(in context: Context) -> LockWordEntry { sample }

    func snapshot(for configuration: LockWordIntent, in context: Context) async -> LockWordEntry {
        let entry = entries(configuration, dates: { _ in [Date()] })[0]
        // The gallery shows what the widget looks like, also before there are words.
        if context.isPreview, case .words = entry.content { return entry }
        return context.isPreview ? sample : entry
    }

    func timeline(for configuration: LockWordIntent, in context: Context) async -> Timeline<LockWordEntry> { timeline(for: configuration) }

    func timeline(for configuration: LockWordIntent, now: Date = Date()) -> Timeline<LockWordEntry> {
        let entries = entries(configuration) { LockWordRotation.dates(from: now, interval: $0.interval, calendar: .current) }
        guard entries.count > 1 else {
            // Before the first unlock after a restart the words cannot be read, and nobody else would ask again soon.
            let wait: TimeInterval = entries.first?.content == .unavailable ? 900 : 21_600
            return Timeline(entries: entries, policy: .after(now.addingTimeInterval(wait)))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func entries(_ configuration: LockWordIntent, dates: (LockWordSettings) -> [Date]) -> [LockWordEntry] {
        guard let snapshot = WidgetSnapshotStore.shared.load() else {
            return [LockWordEntry(date: Date(), content: .unavailable, settings: .init(), languageCode: nil)]
        }
        let settings = configuration.settings(over: settings(snapshot.lockScreen))
        let dates = dates(settings)
        return zip(dates, LockWordRotation.contents(snapshot: snapshot, settings: settings, dates: dates)).map {
            LockWordEntry(date: $0, content: $1, settings: settings, languageCode: snapshot.languageCode)
        }
    }

    private var sample: LockWordEntry {
        let snapshot = WidgetSnapshot.galleryPlaceholder
        return LockWordEntry(date: Date(), content: .words([snapshot.stacks[0].cards[3]]), settings: .init(), languageCode: nil)
    }
}

/// The two texts of a word in the order the learner chose.
struct LockWordTexts {
    let first: String
    let second: String?
    let phonetic: String?

    init(_ card: WidgetCardSnapshot, _ settings: LockWordSettings) {
        first = settings.translationFirst ? card.translation : card.word
        second = settings.showsTranslation ? (settings.translationFirst ? card.word : card.translation) : nil
        // Without the word its sound would give it away.
        let showsWord = !settings.translationFirst || settings.showsTranslation
        phonetic = settings.showsTranscription && settings.shownCount == 1 && showsWord ? card.phonetic.flatMap { $0.isEmpty ? nil : $0 } : nil
    }

    var line: String { [first, second].compactMap(\.self).joined(separator: " – ") }
}

/// iOS draws its background only on the Lock Screen itself.
private struct LockWidgetBackground: View {
    let isExample: Bool

    var body: some View {
        if isExample { Color.white.opacity(0.18) } else { AccessoryWidgetBackground() }
    }
}

struct LockWordRectangle: View {
    let content: LockWordContent
    let settings: LockWordSettings
    var isExample = false

    var body: some View {
        ZStack {
            LockWidgetBackground(isExample: isExample)
            text
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var text: some View {
        switch content {
        case .words(let cards) where settings.shownCount == 2:
            VStack(alignment: .leading, spacing: 0) {
                ForEach(cards) { card in
                    Link(destination: AppLinks.card(id: card.id).fromLockScreen) {
                        Text(verbatim: LockWordTexts(card, settings).line)
                            .font(AppFont.font(14, .semibold, upTo: 16))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
            }
            .privacySensitive()
        case .words(let cards):
            if let card = cards.first {
                let texts = LockWordTexts(card, settings)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: texts.first)
                        .font(AppFont.font(18, .bold, upTo: 20))
                        // A long word may take the line of the transcription.
                        .lineLimit(texts.phonetic == nil ? 2 : 1)
                        .minimumScaleFactor(0.75)
                        .widgetAccentable()
                    if let second = texts.second {
                        Text(verbatim: second)
                            .font(AppFont.font(14, .medium, upTo: 16))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .opacity(0.9)
                    }
                    if let phonetic = texts.phonetic {
                        Text(verbatim: phonetic)
                            .font(AppFont.font(11.5, .regular, upTo: 13))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .opacity(0.75)
                    }
                }
                .accessibilityElement(children: .combine)
                .privacySensitive()
            }
        case .noWords: message("No words", "Add them in Flipabulary")
        case .sourceDeleted: message("Source not found", "Choose another one")
        case .unavailable: message("Flipabulary", "Open the app once")
        }
    }

    private func message(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(AppFont.font(15, .bold, upTo: 17))
            Text(text).font(AppFont.font(12, .medium, upTo: 14)).opacity(0.9)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }
}

struct LockWordLine: View {
    let content: LockWordContent
    let settings: LockWordSettings

    var body: some View {
        switch content {
        case .words(let cards):
            Text(verbatim: cards.first.map { LockWordTexts($0, settings).line } ?? "").privacySensitive()
        case .noWords: Text("Add words")
        case .sourceDeleted: Text("Source not found")
        case .unavailable: Text(verbatim: "Flipabulary")
        }
    }
}

extension LockWordContent {
    /// Opens the word that was seen. Without one, the place where it can be repaired.
    var url: URL {
        switch self {
        case .words(let cards): cards.first.map { AppLinks.card(id: $0.id) } ?? AppLinks.words(stackID: nil)
        case .noWords, .unavailable: AppLinks.words(stackID: nil)
        case .sourceDeleted: AppLinks.lockScreen
        }
    }
}

struct LockWordUnderClockWidget: Widget {
    static let kind = "FlipabularyLockWord"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind, intent: LockWordIntent.self, provider: LockWordProvider { $0.underClock }
        ) { entry in
            LockWordRectangle(content: entry.content, settings: entry.settings)
                .environment(\.locale, entry.locale)
                .widgetURL(entry.content.url.fromLockScreen)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Word under the clock")
        .description("One of your words with its translation.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

struct LockWordAboveClockWidget: Widget {
    static let kind = "FlipabularyLockLine"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind, intent: LockWordIntent.self, provider: LockWordProvider { $0.aboveClock }
        ) { entry in
            LockWordLine(content: entry.content, settings: entry.settings)
                .environment(\.locale, entry.locale)
                .widgetURL(entry.content.url.fromLockScreen)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Line above the clock")
        .description("One of your words with its translation.")
        .supportedFamilies([.accessoryInline])
    }
}

// MARK: - How many words are due

struct LockDueEntry: TimelineEntry {
    enum Content: Hashable {
        case due(Int), noWords, sourceDeleted, unavailable
    }

    let date: Date
    let content: Content
    let source: LockScreenSource
    let languageCode: String?

    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .current }

    var url: URL {
        switch content {
        case .due(let count) where count > 0:
            if case .stack(let id) = source { AppLinks.review(stackID: id) } else { AppLinks.review(stackID: nil) }
        case .noWords: AppLinks.newWord
        case .due, .unavailable: AppLinks.words(stackID: nil)
        case .sourceDeleted: AppLinks.lockScreen
        }
    }
}

struct LockDueProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LockDueEntry { sample }

    func snapshot(for configuration: LockDueIntent, in context: Context) async -> LockDueEntry {
        guard !context.isPreview, let snapshot = WidgetSnapshotStore.shared.load() else { return sample }
        return Self.entry(snapshot, configuration, at: Date())
    }

    func timeline(for configuration: LockDueIntent, in context: Context) async -> Timeline<LockDueEntry> { timeline(for: configuration) }

    func timeline(for configuration: LockDueIntent, now: Date = Date()) -> Timeline<LockDueEntry> {
        guard let snapshot = WidgetSnapshotStore.shared.load() else {
            let entry = LockDueEntry(date: now, content: .unavailable, source: .all, languageCode: nil)
            return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(900)))
        }
        return Timeline(entries: WidgetData.changes(of: snapshot, now: now).map { Self.entry(snapshot, configuration, at: $0) }, policy: .atEnd)
    }

    static func entry(_ snapshot: WidgetSnapshot, _ configuration: LockDueIntent, at date: Date) -> LockDueEntry {
        let source = configuration.source?.source ?? snapshot.lockScreen.dueSource
        let content: LockDueEntry.Content = switch snapshot.cards(of: source) {
        case nil: .sourceDeleted
        case let cards? where cards.isEmpty: .noWords
        default: .due(snapshot.projected(at: date).dueCount(of: source) ?? 0)
        }
        return LockDueEntry(date: date, content: content, source: source, languageCode: snapshot.languageCode)
    }

    private var sample: LockDueEntry { LockDueEntry(date: Date(), content: .due(12), source: .all, languageCode: nil) }
}

struct LockDueCircle: View {
    let content: LockDueEntry.Content
    var isExample = false

    var body: some View {
        ZStack {
            LockWidgetBackground(isExample: isExample)
            VStack(spacing: -1) {
                switch content {
                case .due(let count) where count > 0:
                    Text(verbatim: count > 999 ? "999+" : "\(count)")
                        .font(AppFont.font(24, .bold, upTo: 26))
                        .monospacedDigit()
                    label("to review")
                case .due: sign("checkmark", "done")
                case .noWords: sign("plus", "add")
                case .sourceDeleted, .unavailable: sign("exclamationmark", "open")
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 6)
        }
        .clipShape(Circle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func sign(_ name: String, _ text: LocalizedStringKey) -> some View {
        Image(systemName: name)
            .font(.system(size: 20, weight: .bold))
            .frame(height: 26)
            .accessibilityHidden(true)
        label(text)
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(AppFont.font(10, .bold, upTo: 11))
    }
}

struct LockDueWidget: Widget {
    static let kind = "FlipabularyLockDue"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: LockDueIntent.self, provider: LockDueProvider()) { entry in
            LockDueCircle(content: entry.content)
                .environment(\.locale, entry.locale)
                .widgetURL(entry.url.fromLockScreen)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Words to review")
        .description("How many words are waiting. A tap starts the review.")
        .supportedFamilies([.accessoryCircular])
    }
}
