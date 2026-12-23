import SwiftUI
import WidgetKit

struct ListProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FlipWidgetEntry {
        WidgetData.makeEntry(date: Date(), snapshot: .galleryPlaceholder)
    }

    func snapshot(for configuration: ListConfigurationIntent, in context: Context) async -> FlipWidgetEntry {
        entry(configuration, WidgetData.snapshot(preview: context.isPreview), at: Date())
    }

    func timeline(for configuration: ListConfigurationIntent, in context: Context) async -> Timeline<FlipWidgetEntry> {
        let snapshot = WidgetData.snapshot(preview: context.isPreview)
        return WidgetData.timeline(snapshot: snapshot, now: Date()) { entry(configuration, snapshot, at: $0) }
    }

    private func entry(_ configuration: ListConfigurationIntent, _ snapshot: WidgetSnapshot, at date: Date) -> FlipWidgetEntry {
        WidgetData.makeEntry(
            date: date, snapshot: snapshot, source: configuration.source,
            sortOverride: configuration.sort.model, translationsOverride: configuration.showTranslations
        )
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
    }
}

struct ListWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlipWidgetEntry
    var familyOverride: WidgetFamily?

    var body: some View {
        Group {
            switch sizeClass {
            case .small: small
            case .large: large
            case .extraLarge: extraLarge
            case .medium: medium
            }
        }
        .widgetURL(entry.wordsURL)
        .accessibilityElement(children: .contain)
    }

    private var cards: [WidgetCardSnapshot] {
        Array(entry.cards.prefix(sizeClass.entryCapacity))
    }

    private var sizeClass: WidgetSizeClass {
        switch familyOverride ?? family {
        case .systemSmall: .small
        case .systemLarge: .large
        case .systemExtraLarge: .extraLarge
        default: .medium
        }
    }

    // MARK: Small

    private var small: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                WidgetWordmark()
                Spacer()
                Text("\(entry.summary.due) due")
                    .font(AppFont.font(9, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
            }
            if cards.isEmpty {
                emptyState("Open Flipabulary to add more.")
            } else {
                VStack(spacing: 5) {
                    ForEach(cards) { card in
                        WidgetListRow(card: card, showTranslation: entry.showTranslations, compact: true)
                    }
                }
                Spacer(minLength: 0)
                (entry.isStale ? Text("Open app to refresh") : Text("\(entry.summary.due) due · \(entry.scopeName)"))
                    .font(AppFont.font(8, .medium))
                    .foregroundStyle(AppColor.textMuted)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .accessibilityLabel("\(entry.scopeName), \(cards.count) words shown, \(entry.summary.due) due")
    }

    // MARK: Medium

    private var medium: some View {
        VStack(alignment: .leading, spacing: 7) {
            header
            if cards.isEmpty {
                emptyState("Nothing due right now.")
            } else {
                let split = (cards.count + 1) / 2
                HStack(alignment: .top, spacing: 10) {
                    column(cards.prefix(split), compact: true)
                    Rectangle().fill(AppColor.divider).frame(width: 1)
                    column(cards.dropFirst(split), compact: true)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
    }

    // MARK: Large

    private var large: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if cards.isEmpty {
                emptyState("Nothing due right now.")
            } else {
                let split = (cards.count + 1) / 2
                HStack(alignment: .top, spacing: 14) {
                    column(cards.prefix(split), compact: false)
                    Rectangle().fill(AppColor.divider).frame(width: 1)
                    column(cards.dropFirst(split), compact: false)
                }
                Spacer(minLength: 0)
                staleFooter
            }
        }
        .padding(16)
    }

    // MARK: Extra large

    private var extraLarge: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if cards.isEmpty {
                emptyState("Nothing due right now.")
            } else {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 4)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        VStack(spacing: 0) {
                            row(card, padding: 8)
                            if index < cards.count - 4 {
                                Rectangle().fill(AppColor.divider).frame(height: 1)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                staleFooter
            }
        }
        .padding(18)
    }

    // MARK: Shared pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("Words")
                    .font(AppFont.font(18, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer()
                Text("\(entry.scopeName) · \(entry.summary.due) due")
                    .font(AppFont.font(10, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                    .monospacedDigit()
            }
            if entry.missingConfiguredWordSet {
                Text("Configured word set unavailable. Showing \(entry.scopeName).")
                    .font(AppFont.font(8.5, .medium))
                    .foregroundStyle(AppColor.textSecondary)
            } else if entry.missingConfiguredStack {
                Text("Configured stack unavailable. Showing \(entry.scopeName).")
                    .font(AppFont.font(8.5, .medium))
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
    }

    private func column(_ cards: ArraySlice<WidgetCardSnapshot>, compact: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                row(card, compact: compact, padding: compact ? 4 : 7)
                if index < cards.count - 1 {
                    Rectangle()
                        .fill(AppColor.divider)
                        .frame(height: 1)
                        .padding(.leading, compact ? 31 : 37)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var staleFooter: some View {
        if entry.isStale {
            Text("Open Flipabulary to refresh this snapshot.")
                .font(AppFont.font(8, .medium))
                .foregroundStyle(AppColor.textMuted)
        }
    }

    private func emptyState(_ message: String) -> some View {
        WidgetEmptyState(
            title: entry.summary.saved == 0 ? "No words yet" : "All caught up",
            message: entry.summary.saved == 0 ? "Add words in Flipabulary." : message
        )
    }

    private func row(_ card: WidgetCardSnapshot, compact: Bool = false, padding: CGFloat) -> some View {
        Link(destination: AppLinks.card(id: card.id)) {
            WidgetListRow(card: card, showTranslation: entry.showTranslations, compact: compact)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, padding)
        }
    }
}
