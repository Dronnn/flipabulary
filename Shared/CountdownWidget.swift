import SwiftUI
import WidgetKit

/// The time until the learner should come back. It starts with the last answer, nobody has to start it.
enum WidgetCountdown: Hashable, Sendable {
    case running(from: Date, to: Date)
    /// How many words wait, none when only the chosen time is over.
    case due(Int)
    /// Everything is learned, or no word has a date yet.
    case nothing
    case noWords, sourceDeleted
    /// The words cannot be read, like before the first unlock after a restart.
    case unavailable

    init(_ snapshot: WidgetSnapshot, source: LockScreenSource, length: CountdownLength, at date: Date, calendar: Calendar = .current) {
        guard let cards = snapshot.cards(of: source) else { self = .sourceDeleted; return }
        guard !cards.isEmpty else { self = .noWords; return }
        var due: Int { snapshot.projected(at: date, calendar: calendar).dueCount(of: source) ?? 0 }
        let last = cards.compactMap(\.reviewedAt).filter { $0 <= date }.max()
        if let hours = length.hours {
            if let last, date < last.addingTimeInterval(Double(hours) * 3_600) {
                self = .running(from: last, to: last.addingTimeInterval(Double(hours) * 3_600))
                return
            }
            let count = due
            self = last == nil && count == 0 ? .nothing : .due(count)
        } else {
            let count = due
            guard count == 0 else { self = .due(count); return }
            let scheduled = cards.compactMap(\.dueAt).filter { $0 > date }.min()
            // New words that only the limit of today holds back come at midnight.
            let isHeldBack = cards.contains { $0.lifecycle == "new" } && snapshot.takesNewWords(of: source)
            let midnight = isHeldBack ? CalendarDay.end(of: date, calendar: calendar) : nil
            guard let next = [scheduled, midnight].compactMap(\.self).min() else { self = .nothing; return }
            self = .running(from: min(last ?? snapshot.generatedAt, date), to: next)
        }
    }

    /// Now, every step of what is shown and the moment it is over; afterwards the count follows the words.
    static func dates(_ snapshot: WidgetSnapshot, source: LockScreenSource, length: CountdownLength, now: Date, calendar: Calendar = .current) -> [Date] {
        let changes = WidgetData.changes(of: snapshot, now: now, calendar: calendar)
        guard case .running(let start, let end) = WidgetCountdown(snapshot, source: source, length: length, at: now, calendar: calendar) else { return changes }
        // Days and hours change with every full hour; two days of them are enough, then iOS asks again.
        let hours = stride(from: (end.timeIntervalSince(now) / 3_600).rounded(.up) - 1, through: 24, by: -1).map { end.addingTimeInterval($0 * -3_600) }
        if hours.count > 48 { return [now] + hours.prefix(48) }
        // The last day counts by itself, only the ring needs its steps.
        let lastDay = hours.last ?? now, step = max(60, end.timeIntervalSince(start) / 60)
        let steps = hours + stride(from: lastDay.timeIntervalSinceReferenceDate + step, to: end.timeIntervalSinceReferenceDate, by: step)
            .map(Date.init(timeIntervalSinceReferenceDate:))
        return [now] + steps + [end] + changes.filter { $0 > end }.prefix(30)
    }
}

private extension WidgetSnapshot {
    /// False where the learner set the new words of a day to none.
    func takesNewWords(of source: LockScreenSource) -> Bool {
        let ids = Set(cards(of: source)?.filter { $0.lifecycle == "new" }.map(\.id) ?? [])
        return stacks.contains { ($0.newCardsPerDay ?? 1) > 0 && $0.cards.contains { ids.contains($0.id) } }
    }
}

struct CountdownEntry: TimelineEntry {
    let date: Date
    let content: WidgetCountdown
    let source: LockScreenSource
    let languageCode: String?

    var locale: Locale { languageCode.map(Locale.init(identifier:)) ?? .current }
    var isWordSet: Bool { if case .wordSet = source { true } else { false } }

    var url: URL {
        switch content {
        case .due(let count) where count > 0:
            switch source {
            case .all: AppLinks.review(stackID: nil)
            case .stack(let id): AppLinks.review(stackID: id)
            // A review goes through stacks: the set opens with its own words.
            case .wordSet(let id): AppLinks.words(stackID: nil, wordSetID: id)
            }
        case .noWords: AppLinks.newWord
        case .due, .running, .nothing, .sourceDeleted, .unavailable:
            switch source {
            case .all: AppLinks.words(stackID: nil)
            case .stack(let id): AppLinks.words(stackID: id)
            case .wordSet(let id): AppLinks.words(stackID: nil, wordSetID: id)
            }
        }
    }
}

struct CountdownProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CountdownEntry { Self.sample }

    func snapshot(for configuration: CountdownConfigurationIntent, in context: Context) async -> CountdownEntry {
        guard !context.isPreview, let snapshot = WidgetSnapshotStore.shared.load() else { return Self.sample }
        return Self.entry(snapshot, source: snapshot.source(configuration.source), length: configuration.length, at: Date())
    }

    func timeline(for configuration: CountdownConfigurationIntent, in context: Context) async -> Timeline<CountdownEntry> {
        timeline(for: configuration)
    }

    func timeline(for configuration: CountdownConfigurationIntent, now: Date = Date()) -> Timeline<CountdownEntry> {
        guard let snapshot = WidgetSnapshotStore.shared.load() else {
            let entry = CountdownEntry(date: now, content: .unavailable, source: .all, languageCode: nil)
            return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(WidgetData.retry)))
        }
        let source = snapshot.source(configuration.source)
        let first = Self.entry(snapshot, source: source, length: configuration.length, at: now)
        return Timeline(entries: WidgetCountdown.dates(snapshot, source: source, length: configuration.length, now: now).map { date in
            // Until it is over nothing changes but the time: no need to go through all words again.
            if case .running(_, let end) = first.content, date < end {
                return CountdownEntry(date: date, content: first.content, source: source, languageCode: first.languageCode)
            }
            return Self.entry(snapshot, source: source, length: configuration.length, at: date)
        }, policy: .atEnd)
    }

    static func entry(_ snapshot: WidgetSnapshot, source: LockScreenSource, length: CountdownLength, at date: Date) -> CountdownEntry {
        CountdownEntry(
            date: date, content: WidgetCountdown(snapshot, source: source, length: length, at: date), source: source, languageCode: snapshot.languageCode
        )
    }

    private static var sample: CountdownEntry {
        let now = Date()
        return CountdownEntry(
            date: now, content: .running(from: now.addingTimeInterval(-2_700), to: now.addingTimeInterval(4_500)), source: .all, languageCode: nil
        )
    }
}

struct FlipabularyCountdownWidget: Widget {
    static let kind = "FlipabularyCountdownWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: CountdownConfigurationIntent.self, provider: CountdownProvider()) { entry in
            CountdownWidgetView(entry: entry)
                .environment(\.locale, entry.locale)
                .containerBackground(for: .widget) {
                    if case .due = entry.content { AppColor.accentStrong } else { AppColor.page }
                }
        }
        .configurationDisplayName("Next review")
        .description("Counts down to your next review and tells you when it is time.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CountdownWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CountdownEntry
    var familyOverride: WidgetFamily?

    private var isSmall: Bool { (familyOverride ?? family) == .systemSmall }

    var body: some View {
        Group {
            switch entry.content {
            case .running(let start, let end): running(from: start, to: end)
            case .due(let count): due(count)
            case .nothing: WidgetEmptyState(title: "All caught up", message: "Nothing due right now.")
            case .noWords: WidgetEmptyState(title: "No words yet", message: "Add words in Flipabulary.")
            case .sourceDeleted: WidgetEmptyState(title: "Deleted", message: "Choose other words in Edit Widget.")
            case .unavailable: WidgetEmptyState.unavailable
            }
        }
        .widgetURL(entry.url)
    }

    @ViewBuilder
    private func running(from start: Date, to end: Date) -> some View {
        let passed = entry.date.timeIntervalSince(start) / max(1, end.timeIntervalSince(start))
        if isSmall {
            VStack(spacing: 6) {
                GeometryReader { room in
                    let size = min(room.size.width, room.size.height)
                    ring(passed, start: start, end: end, size: size).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text("until your review")
                    .font(AppFont.font(13, .semibold, upTo: 13))
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        } else {
            HStack(spacing: 18) {
                ring(passed, start: start, end: end, size: 116)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Next review")
                        .font(AppFont.font(20, .bold, upTo: 20))
                        .foregroundStyle(AppColor.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Group {
                        if Calendar.current.isDate(end, inSameDayAs: entry.date) {
                            Text(end, format: .dateTime.hour().minute())
                        } else {
                            Text(end, format: .dateTime.weekday(.wide).hour().minute())
                        }
                    }
                    .font(AppFont.font(15, .medium, upTo: 15))
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func ring(_ passed: Double, start: Date, end: Date, size: CGFloat) -> some View {
        WidgetRing(progress: passed, size: size, lineWidth: 9) {
            Group {
                if end.timeIntervalSince(entry.date) >= 86_400 {
                    // More than a day: seconds would only be in the way.
                    Text(Duration.seconds(end.timeIntervalSince(entry.date)), format: .units(allowed: [.days, .hours], width: .narrow))
                } else {
                    Text(timerInterval: min(entry.date, end)...end, countsDown: true)
                }
            }
            .font(AppFont.font(size * 0.2, .bold, upTo: size * 0.2))
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .foregroundStyle(AppColor.textPrimary)
        }
    }

    private func due(_ count: Int) -> some View {
        VStack(spacing: 4) {
            Spacer(minLength: 0)
            Text("It’s time!")
                .font(AppFont.font(isSmall ? 28 : 34, .bold, upTo: isSmall ? 28 : 34))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if count > 0 {
                Text("\(count) words are waiting")
                    .font(AppFont.font(isSmall ? 14 : 17, .semibold, upTo: isSmall ? 14 : 17))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
            Text(count > 0 && !entry.isWordSet ? "Review" : "Open")
                .widgetButtonText()
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .foregroundStyle(AppColor.accentStrong)
                .widgetFill(AppColor.onAccent, radius: 18)
        }
        .foregroundStyle(AppColor.onAccent)
        .accessibilityElement(children: .combine)
    }
}
