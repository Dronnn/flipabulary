import SwiftUI
import WidgetKit

struct CountEntry: TimelineEntry {
    let date: Date
    /// Nil until words have come from the phone.
    var waiting: Int?
    var learned = 0.0
    var week: [(day: Date, answers: Int)] = []
    var word: WidgetCardSnapshot?
    var languageCode: String?

    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .autoupdatingCurrent }

    /// How much of today's work is done.
    var progress: Double {
        let done = week.last?.answers ?? 0, all = done + (waiting ?? 0)
        return all > 0 ? Double(done) / Double(all) : 1
    }

    static var sample: CountEntry {
        let week = zip([8, 14, 5, 17, 12, 20, 7], 0...).map { (Calendar.current.date(byAdding: .day, value: $1 - 6, to: .now) ?? .now, $0) }
        return CountEntry(date: .now, waiting: 23, learned: 0.64, week: week, word: WordEntry.sample.card)
    }
}

/// Counted on the watch from the dates of the words: right also when the phone has not been near for days.
struct CountProvider: TimelineProvider {
    func placeholder(in context: Context) -> CountEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (CountEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entries(now: .now, changes: 0)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CountEntry>) -> Void) {
        completion(Timeline(entries: Self.entries(now: .now, changes: 30), policy: .atEnd))
    }

    /// Now, the next moments when words come back, every half hour for the word in the bezel, and midnight.
    private static func entries(now: Date, changes: Int) -> [CountEntry] {
        guard let words = WatchStore.loadWords() else { return [CountEntry(date: now)] }
        let calendar = Calendar.current, choice: WatchChoice = WatchStore.read(.choice) ?? .init()
        let source = words.snapshot.cards(of: choice.source) == nil ? .all : choice.source
        let cards = words.snapshot.cards(of: source) ?? []
        let midnight = calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86_400)
        let due = Set(cards.compactMap(\.dueAt)).filter { $0 > now && $0 < midnight }.sorted()
        // With more changes than that, the next entries are made at the last of these.
        let end = due.count > changes ? due.prefix(changes).last ?? now : midnight
        let halfHours = LockWordRotation.dates(from: now, interval: WatchWord.interval, calendar: calendar)
        let dates = changes > 0 ? [now] + Set(due + halfHours + [midnight]).filter { $0 > now && $0 <= end }.sorted() : [now]
        let learned = cards.isEmpty ? 0 : Double(cards.count { $0.lifecycle == "learned" }) / Double(cards.count)
        // One entry stands for all when there are no words.
        let shown = WordProvider.entries(dates, count: 1)
        return dates.enumerated().map { index, date in
            CountEntry(
                date: date, waiting: words.snapshot.waiting(among: cards, at: date).count, learned: learned,
                week: words.week(until: date), word: (shown.count > index ? shown[index] : shown[0]).card, languageCode: words.snapshot.languageCode
            )
        }
    }
}

struct WaitingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchWaiting", provider: CountProvider()) { entry in
            WaitingView(entry: entry).environment(\.locale, entry.locale)
        }
        .configurationDisplayName("Waiting for review")
        .description("How many words are waiting, and your answers of the last seven days.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular])
    }
}

struct LearnedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchLearned", provider: CountProvider()) { entry in
            LearnedView(entry: entry).environment(\.locale, entry.locale)
        }
        .configurationDisplayName("Learned")
        .description("How many of your words are learned.")
        .supportedFamilies([.accessoryCircular])
    }
}

private struct WaitingView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetLabel) private var hasLabel
    let entry: CountEntry

    var body: some View {
        if let waiting = entry.waiting {
            switch family {
            case .accessoryCorner:
                number(waiting, 24)
                    .widgetLabel { ProgressView(value: entry.progress).tint(WatchColor.accent) }
                    .containerBackground(for: .widget) { Color.clear }
            case .accessoryRectangular:
                WeekView(entry: entry, waiting: waiting).containerBackground(for: .widget) { WatchColor.ink }
            default:
                circle(waiting)
                    .widgetLabel { if let word = entry.word { Text(verbatim: "\(word.word) - \(word.translation)") } }
                    .containerBackground(for: .widget) { Color.clear }
            }
        } else {
            WidgetNoticeView(content: .openPhone)
        }
    }

    private func circle(_ waiting: Int) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            if waiting == 0 {
                Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)).foregroundStyle(WatchColor.success).widgetAccentable()
                    .accessibilityLabel("All reviewed")
            } else if hasLabel {
                RingView(value: entry.progress, color: WatchColor.accent)
                number(waiting, 17)
            } else {
                VStack(spacing: -1) {
                    Image(systemName: WatchSymbol.cards).font(.system(size: 12)).foregroundStyle(WatchColor.accent).widgetAccentable()
                        .accessibilityHidden(true)
                    number(waiting, 20)
                }
            }
        }
    }

    private func number(_ waiting: Int, _ size: CGFloat) -> some View {
        Text(verbatim: "\(waiting)").font(WatchFont.font(size, .bold)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(WatchColor.text)
            .padding(.horizontal, 3)
            .accessibilityLabel("Waiting for review: \(waiting)")
    }
}

private struct WeekView: View {
    @Environment(\.locale) private var locale
    let entry: CountEntry
    let waiting: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(waiting)").font(WatchFont.font(28, .bold)).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(WatchColor.accent).widgetAccentable()
                Text("waiting").font(WatchFont.font(12, .semibold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(WatchColor.secondary)
            }
            .frame(width: 48, alignment: .leading)
            chart
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Waiting for review: \(waiting)")
    }

    private var chart: some View {
        let most = max(1, entry.week.map(\.answers).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(entry.week.enumerated()), id: \.offset) { index, day in
                VStack(spacing: 2) {
                    GeometryReader { room in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(index == entry.week.count - 1 ? WatchColor.accent : WatchColor.success)
                            .frame(height: max(3, room.size.height * CGFloat(day.answers) / CGFloat(most)))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Text(day.day, format: .dateTime.weekday(.narrow).locale(locale)).font(WatchFont.font(9, .semibold)).foregroundStyle(WatchColor.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct LearnedView: View {
    let entry: CountEntry

    var body: some View {
        if entry.waiting == nil {
            WidgetNoticeView(content: .openPhone)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                RingView(value: entry.learned, color: WatchColor.success)
                Text(entry.learned, format: .percent.precision(.fractionLength(0))).font(WatchFont.font(13, .bold)).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(WatchColor.text).padding(.horizontal, 8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Learned")
            .accessibilityValue(Text(entry.learned, format: .percent.precision(.fractionLength(0))))
            .containerBackground(for: .widget) { Color.clear }
        }
    }
}

private struct RingView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let value: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(WatchColor.track.opacity(renderingMode == .fullColor ? 1 : 0.35), lineWidth: 4.5)
            Circle().trim(from: 0, to: value).stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round)).rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .padding(3)
    }
}

#if DEBUG
#Preview("Week", as: .accessoryRectangular) { WaitingWidget() } timeline: { CountEntry.sample }
#Preview("Waiting", as: .accessoryCircular) { WaitingWidget() } timeline: {
    CountEntry.sample
    CountEntry(date: .now, waiting: 0)
}
#Preview("Corner", as: .accessoryCorner) { WaitingWidget() } timeline: { CountEntry.sample }
#Preview("Learned", as: .accessoryCircular) { LearnedWidget() } timeline: { CountEntry.sample }
#endif
