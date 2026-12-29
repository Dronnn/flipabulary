import SwiftUI
import WidgetKit

struct ListProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FlipWidgetEntry {
        WidgetData.makeEntry(date: Date(), snapshot: .galleryPlaceholder)
    }

    func snapshot(for configuration: ListConfigurationIntent, in context: Context) async -> FlipWidgetEntry {
        WidgetData.snapshot(preview: context.isPreview).map { entry(configuration, $0, at: Date()) } ?? WidgetData.unavailable(at: Date())
    }

    func timeline(for configuration: ListConfigurationIntent, in context: Context) async -> Timeline<FlipWidgetEntry> {
        WidgetData.timeline(snapshot: WidgetData.snapshot(preview: context.isPreview), now: Date()) { entry(configuration, $0, at: $1) }
    }

    func entry(_ configuration: ListConfigurationIntent, _ snapshot: WidgetSnapshot, at date: Date) -> FlipWidgetEntry {
        var entry = WidgetData.makeEntry(
            date: date, snapshot: snapshot, source: configuration.source,
            sortOverride: configuration.sort.model, translationsOverride: configuration.showTranslations
        )
        entry.look = configuration.look
        return entry
    }
}

struct FlipabularyListWidget: Widget {
    static let kind = "FlipabularyListWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: ListConfigurationIntent.self,
            provider: ListProvider()
        ) { entry in
            ListWidgetView(entry: entry)
                .environment(\.locale, entry.locale)
                .containerBackground(for: .widget) {
                    AppColor.page
                }
        }
        .configurationDisplayName("Word list")
        .description("Show a stack or your own word set. Add multiple widgets for different sets.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
        // The view takes the margins of iOS itself: cards need a narrower edge.
        .contentMarginsDisabled()
    }
}

struct ListWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlipWidgetEntry
    var familyOverride: WidgetFamily?

    var body: some View {
        let cards = Array(entry.cards.prefix(sizeClass.entryCapacity))
        VStack(alignment: .leading, spacing: 6) {
            if let notice = entry.notice {
                notice
                    .font(AppFont.font(10, .medium, upTo: 12))
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 6)
            }
            if cards.isEmpty {
                entry.isUnavailable ? .unavailable : WidgetEmptyState(title: "No words yet", message: "Add words in Flipabulary.")
            } else {
                WidgetWordGrid(
                    cards: cards, showTranslations: entry.showTranslations, look: entry.look,
                    columns: sizeClass.columns(for: cards.count), opensWords: familyOverride == nil
                )
            }
        }
        .modifier(WidgetEdge(look: entry.look, isExample: familyOverride != nil))
        .widgetURL(entry.wordsURL)
        .accessibilityElement(children: .contain)
    }

    private var sizeClass: WidgetSizeClass {
        switch familyOverride ?? family {
        case .systemSmall: .small
        case .systemLarge: .large
        case .systemExtraLarge: .extraLarge
        default: .medium
        }
    }
}
