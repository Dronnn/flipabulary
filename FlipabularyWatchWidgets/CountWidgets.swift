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
                WatchWeek(waiting: waiting, caption: Text("waiting"), week: entry.week)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Waiting for review: \(waiting)")
                    .containerBackground(for: .widget) { WatchColor.ink }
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
                WatchRing(value: entry.progress, color: WatchColor.accent)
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

private struct LearnedView: View {
    let entry: CountEntry

    var body: some View {
        if entry.waiting == nil {
            WidgetNoticeView(content: .openPhone)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                WatchRing(value: entry.learned, color: WatchColor.success)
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

#if DEBUG
#Preview("Week", as: .accessoryRectangular) { WaitingWidget() } timeline: { CountEntry.sample }
#Preview("Waiting", as: .accessoryCircular) { WaitingWidget() } timeline: {
    CountEntry.sample
    CountEntry(date: .now, waiting: 0)
}
#Preview("Corner", as: .accessoryCorner) { WaitingWidget() } timeline: { CountEntry.sample }
#Preview("Learned", as: .accessoryCircular) { LearnedWidget() } timeline: { CountEntry.sample }
#endif
