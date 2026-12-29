import SwiftUI
import WidgetKit

struct SummaryProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FlipWidgetEntry {
        WidgetData.makeEntry(date: Date(), snapshot: .galleryPlaceholder)
    }

    func snapshot(for configuration: SummaryConfigurationIntent, in context: Context) async -> FlipWidgetEntry {
        WidgetData.snapshot(preview: context.isPreview).map { entry(configuration, $0, at: Date()) } ?? WidgetData.unavailable(at: Date())
    }

    func timeline(for configuration: SummaryConfigurationIntent, in context: Context) async -> Timeline<FlipWidgetEntry> {
        WidgetData.timeline(snapshot: WidgetData.snapshot(preview: context.isPreview), now: Date()) { entry(configuration, $0, at: $1) }
    }

    func entry(_ configuration: SummaryConfigurationIntent, _ snapshot: WidgetSnapshot, at date: Date) -> FlipWidgetEntry {
        WidgetData.makeEntry(
            date: date, snapshot: snapshot, requestedStack: configuration.stack
        )
    }
}

struct FlipabularySummaryWidget: Widget {
    static let kind = "FlipabularySummaryWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: Self.kind,
            intent: SummaryConfigurationIntent.self,
            provider: SummaryProvider()
        ) { entry in
            SummaryWidgetView(entry: entry)
                .environment(\.locale, entry.locale)
                .containerBackground(for: .widget) {
                    AppColor.page
                }
        }
        .configurationDisplayName("Vocabulary summary")
        .description("See due words, learned progress, and what is coming next.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

struct SummaryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlipWidgetEntry
    var familyOverride: WidgetFamily?

    var body: some View {
        let family = familyOverride ?? family
        VStack(alignment: .leading, spacing: 6) {
            if family != .systemSmall, let notice = entry.notice {
                notice
                    .font(AppFont.font(10, .medium, upTo: 12))
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            switch family {
            case .systemSmall: small
            case .systemLarge: large
            case .systemExtraLarge: extraLarge
            default: medium
            }
        }
        .widgetURL(entry.wordsURL)
        .accessibilityElement(children: .contain)
    }

    private var summary: WidgetSummary { entry.summary }

    private var isEmpty: Bool { summary.saved == 0 }

    private var words: [WidgetCardSnapshot] { summary.upcomingCards }

    // MARK: Sizes

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isEmpty { noWords } else {
                HStack(alignment: .top) {
                    dueCount(size: 40)
                    Spacer(minLength: 8)
                    WidgetRing(progress: summary.learnedProgress, size: 38, lineWidth: 6) { EmptyView() }
                        .accessibilityElement()
                        .accessibilityLabel("\(summary.learned) of \(summary.saved) words learned")
                }
                dueLabel(size: 13)
                Spacer(minLength: 6)
                list(1, columns: 1).frame(height: 46)
            }
        }
    }

    private var medium: some View {
        HStack(spacing: 16) {
            if isEmpty { noWords } else {
                learned(size: 100).frame(width: 116)
                VStack(alignment: .leading, spacing: 6) {
                    dueLine
                    list(2, columns: 1)
                }
            }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isEmpty { noWords } else {
                HStack(spacing: 20) {
                    learned(size: 104).frame(width: 120)
                    stats
                }
                .frame(height: 128)
                list(4, columns: 1)
            }
        }
    }

    private var extraLarge: some View {
        HStack(spacing: 28) {
            if isEmpty { noWords } else {
                VStack(spacing: 18) {
                    learned(size: 124)
                    stats
                }
                .frame(width: 210)
                list(10, columns: 2)
            }
        }
    }

    // MARK: Pieces

    private var noWords: some View {
        entry.isUnavailable ? .unavailable : WidgetEmptyState(title: "No words yet", message: "Add words in Flipabulary.")
    }

    private func dueCount(size: CGFloat) -> some View {
        Text(verbatim: "\(summary.due)")
            .font(AppFont.font(size, .bold, upTo: size))
            .foregroundStyle(AppColor.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .widgetAccentable()
    }

    private func dueLabel(size: CGFloat) -> some View {
        Text("to review")
            .font(AppFont.font(size, .semibold, upTo: size))
            .foregroundStyle(AppColor.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var dueLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            dueCount(size: 26)
            dueLabel(size: 14)
        }
    }

    /// The ring and its number say the same: how much is learned.
    private func learned(size: CGFloat) -> some View {
        VStack(spacing: 6) {
            WidgetRing(progress: summary.learnedProgress, size: size, lineWidth: 9) {
                Text(verbatim: "\(summary.learned)")
                    .font(AppFont.font(size * 0.34, .bold, upTo: size * 0.34))
                    .foregroundStyle(AppColor.textPrimary)
                    .monospacedDigit()
            }
            Text("of \(summary.saved) learned")
                .font(AppFont.font(12, .semibold, upTo: 12))
                .foregroundStyle(AppColor.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(summary.learned) of \(summary.saved) words learned")
    }

    private var stats: some View {
        VStack(spacing: 10) {
            stat("To review", summary.due)
            stat("Learning", summary.learning)
            stat("New", summary.new)
        }
    }

    private func stat(_ title: LocalizedStringKey, _ value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(AppFont.font(14, .semibold, upTo: 14))
                .foregroundStyle(AppColor.textSecondary)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 4)
            Text(verbatim: "\(value)")
                .font(AppFont.font(19, .bold, upTo: 19))
                .foregroundStyle(AppColor.textPrimary)
                .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func list(_ count: Int, columns: Int) -> some View {
        Group {
            if words.isEmpty {
                WidgetEmptyState(title: "All caught up", message: "Nothing due right now.")
            } else {
                let shown = Array(words.prefix(count))
                WidgetWordGrid(cards: shown, showTranslations: true, look: .calm, columns: shown.count > count / 2 ? columns : 1)
            }
        }
    }
}
