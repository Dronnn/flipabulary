import SwiftUI
import WidgetKit

struct CountEntry: TimelineEntry {
    let date: Date
    /// Nil when there is nothing to count: then `notice` says why.
    var waiting: Int?
    var notice = WordEntry.Content.openPhone
    /// Answers of today to the words that are counted here.
    var done = 0
    var learned = 0.0
    var week: [(day: Date, answers: Int)] = []
    var word: WidgetCardSnapshot?
    var languageCode: String?

    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .autoupdatingCurrent }

    /// How much of today's work is done.
    var progress: Double {
        let all = done + (waiting ?? 0)
        return all > 0 ? Double(done) / Double(all) : 1
    }

    static var sample: CountEntry {
        let week = zip([8, 14, 5, 17, 12, 20, 7], 0...).map { (Calendar.current.date(byAdding: .day, value: $1 - 6, to: .now) ?? .now, $0) }
        return CountEntry(date: .now, waiting: 23, done: 7, learned: 0.64, week: week, word: WordEntry.sample.card)
    }
}

/// Counted on the watch from the dates of the words: right also when the phone has not been near for days.
struct CountProvider: TimelineProvider {
    /// What is learned changes only with new words from the phone, and then all widgets are made anew.
    var followsClock = true

    func placeholder(in context: Context) -> CountEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (CountEntry) -> Void) {
        completion(context.isPreview ? .sample : Self.entries(now: .now, changes: 0, showsWord: true)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CountEntry>) -> Void) {
        // Only the round widget can stand below a bezel with a word.
        let entries = Self.entries(now: .now, changes: followsClock ? 30 : 0, showsWord: followsClock && context.family == .accessoryCircular)
        // Without words it looks again: the file cannot be read before the watch was unlocked for the first time.
        let isCounted = entries[0].waiting != nil
        completion(Timeline(entries: entries, policy: !isCounted ? .after(.now.addingTimeInterval(3_600)) : followsClock ? .atEnd : .never))
    }

    /// Now, the next moments when words come back, every half hour for the word in the bezel, and midnight.
    private static func entries(now: Date, changes: Int, showsWord: Bool) -> [CountEntry] {
        guard let words = WatchStore.loadWords() else { return [CountEntry(date: now)] }
        let calendar = Calendar.current, choice: WatchChoice = WatchStore.read(.choice) ?? .init()
        guard let cards = words.snapshot.cards(of: choice.source) else {
            return [CountEntry(date: now, notice: .sourceDeleted, languageCode: words.snapshot.languageCode)]
        }
        let midnight = calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86_400)
        let due = Set(cards.compactMap(\.dueAt)).filter { $0 > now && $0 < midnight }.sorted()
        // With more changes than that, the next entries are made at the last of these.
        let end = due.count > changes ? due.prefix(changes).last ?? now : midnight
        let halfHours = !showsWord ? [] : LockWordRotation.dates(from: now, interval: WatchWord.interval, calendar: calendar)
        let dates = changes > 0 ? [now] + Set(due + halfHours + [midnight]).filter { $0 > now && $0 <= end }.sorted() : [now]
        let learned = cards.isEmpty ? 0 : Double(cards.count { $0.lifecycle == "learned" }) / Double(cards.count)
        // One entry stands for all when there are no words.
        let shown = showsWord ? WordProvider.entries(dates, count: 1, words: words) : []
        // Between two of these moments the number stays the same.
        let recounted = Set(due + [now, midnight])
        let done = words.answers(to: cards, on: now)
        var waiting = 0
        return dates.enumerated().map { index, date in
            if recounted.contains(date) { waiting = words.snapshot.waiting(among: cards, at: date).count }
            return CountEntry(
                date: date, waiting: waiting, done: date < midnight ? done : 0, learned: learned, week: words.week(until: date),
                word: (shown.count > index ? shown[index] : shown.first)?.card, languageCode: words.snapshot.languageCode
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
        StaticConfiguration(kind: "WatchLearned", provider: CountProvider(followsClock: false)) { entry in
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
            WidgetNoticeView(content: entry.notice)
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
            WidgetNoticeView(content: entry.notice)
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
