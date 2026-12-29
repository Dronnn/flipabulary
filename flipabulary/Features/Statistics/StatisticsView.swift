import SwiftUI
import Charts

struct StatisticsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let stackID: UUID?

    @State private var rangeDays: Int
    @State private var statistics: LibraryStatistics?
    @State private var dataVersion = 0
    /// The newest question; an older one that takes longer is not shown over it.
    @State private var loading = 0

    init(stackID: UUID?, rangeDays: Int = 30) {
        self.stackID = stackID
        _rangeDays = State(initialValue: rangeDays)
    }

    private var scopeName: String {
        guard let stackID else { return L10n.text("Statistics") }
        return app.library.stack(id: stackID)?.displayName ?? L10n.text("Stack statistics")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let statistics {
                    rangePicker
                    summary(statistics)
                    learnedChart(statistics)
                    timeChart(statistics)
                    answersChart(statistics)
                    if stackID == nil {
                        stackBreakdown(statistics)
                    }
                    if statistics.practice.seconds > 0 { practice(statistics.practice) }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
            .padding(20)
        }
        .pageBackground()
        .navigationTitle(Text(verbatim: scopeName))
        .navigationBarTitleDisplayMode(.large)
        .task(id: rangeDays) {
            repeat {
                await load()
                try? await Task.sleep(for: .seconds(30))
            } while !Task.isCancelled
        }
        .task(id: dataVersion) {
            // Several saves in a row are read once.
            guard dataVersion > 0, (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            await load()
        }
        .onLibraryChange { dataVersion += 1 }
    }

    private func load() async {
        loading += 1
        let number = loading, range = rangeDays
        let live = stackID == nil ? app.services.currentAppUsageInterval() : nil
        // When the library cannot be read, the last numbers stay.
        let result = try? await app.library.libraryStatistics(
            stackID: stackID,
            rangeDays: range,
            now: app.maintenance.clock.now,
            calendar: app.maintenance.calendar,
            liveAppUsage: live
        )
        guard !Task.isCancelled, number == loading, let result else { return }
        statistics = result
    }

    private var rangePicker: some View {
        Picker("Range", selection: $rangeDays) {
            Text("7 days").tag(7)
            Text("30 days").tag(30)
            Text("90 days").tag(90)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("statistics.range")
    }

    private func summary(_ stats: LibraryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Summary")
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: isLargeText ? 1 : 2),
                spacing: 10
            ) {
                if stackID == nil {
                    metricTile(
                        title: "App time",
                        value: DurationFormatting.short(stats.totalAppSeconds),
                        systemImage: "iphone"
                    )
                }
                metricTile(
                    title: "Review time",
                    value: DurationFormatting.short(stats.totalReviewSeconds),
                    systemImage: "clock"
                )
                if stackID != nil, let stack = stats.stacks.first {
                    metricTile(
                        title: "Session time",
                        value: DurationFormatting.short(stack.activeSessionSeconds),
                        systemImage: "timer"
                    )
                }
                metricTile(
                    title: "Reviews",
                    value: "\(stats.totalReviews)",
                    systemImage: "checkmark.message"
                )
                metricTile(
                    title: "Accuracy",
                    value: L10n.percent(stats.accuracy),
                    systemImage: "target"
                )
                metricTile(
                    title: "Good",
                    value: "\(stats.totalGood)",
                    systemImage: "arrow.right.circle.fill"
                )
                metricTile(
                    title: "Again",
                    value: "\(stats.totalAgain)",
                    systemImage: "arrow.left.circle.fill"
                )
            }
            GroupedSurface {
                Text(verbatim: [
                    L10n.format("%lld saved", stats.saved),
                    L10n.format("%lld learned", stats.learned),
                    L10n.format("%lld fully learned", stats.mastered)
                ].joined(separator: "  ·  "))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func metricTile(title: String, value: String, systemImage: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppColor.accentStrong)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(11, .medium))
                    .foregroundStyle(AppColor.textSecondary)
                Text(value)
                    .font(AppFont.font(19, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .raisedSurface(radius: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text(title)), \(value)"))
    }

    @ViewBuilder
    private func learnedChart(_ stats: LibraryStatistics) -> some View {
        if stats.days.contains(where: { $0.learned > 0 }) {
            TitledGroup(title: "Learned words") {
                LearnedWordsChart(days: stats.days)
                    .frame(height: 190)
                    .padding(16)
            }
            .accessibilityIdentifier("statistics.learned")
        }
    }

    private func practice(_ practice: PracticeStatistics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Cram")
            let facts = isLargeText ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 0))
            facts {
                practiceFact("Answers", practice.answers.formatted(.number.locale(L10n.locale)))
                practiceDivider
                practiceFact("Accuracy", practice.answers > 0 ? L10n.percent(practice.accuracy) : "-")
                practiceDivider
                practiceFact("Time", Duration.seconds(practice.seconds).formatted(.time(pattern: practice.seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
            }
            .padding(.vertical, 14)
            .raisedSurface()
            GroupedSurface {
                ForEach(Array(practice.modes.enumerated()), id: \.element.id) { index, mode in
                    if index > 0 { SettingsDivider(inset: 52) }
                    HStack(spacing: 12) {
                        Image(systemName: mode.mode.systemImage)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppColor.accentInk)
                            .frame(width: 30, height: 30)
                            .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)
                        Text(LocalizedStringKey(mode.mode.title))
                            .font(AppFont.font(14.5, .semibold))
                            .foregroundStyle(AppColor.textPrimary)
                        Spacer(minLength: 8)
                        if !isLargeText {
                            Capsule()
                                .fill(AppColor.divider)
                                .overlay(alignment: .leading) { Capsule().fill(AppColor.accent).frame(width: 130 * mode.accuracy) }
                                .frame(width: 130, height: 8)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: L10n.percent(mode.accuracy))
                            .font(AppFont.font(12.5, .semibold))
                            .foregroundStyle(AppColor.textPrimary)
                            .monospacedDigit()
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Only first answers count, repeats after a mistake do not.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
        }
        .accessibilityIdentifier("statistics.practice")
    }

    private var isLargeText: Bool { dynamicTypeSize.isAccessibilitySize }

    @ViewBuilder
    private var practiceDivider: some View {
        if !isLargeText { Rectangle().fill(AppColor.divider).frame(width: 1, height: 40) }
    }

    private func practiceFact(_ title: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(LocalizedStringKey(title))
                .sectionLabelStyle()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(verbatim: value)
                .font(AppFont.font(20, .bold, relativeTo: .title3))
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func timeChart(_ stats: LibraryStatistics) -> some View {
        TitledGroup(title: "Time per day") {
            if stats.days.allSatisfy({ $0.reviewSeconds == 0 && $0.appSeconds == 0 && $0.practiceSeconds == 0 }) {
                Text("No statistics yet")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                let appLabel = L10n.text("App time")
                let reviewLabel = L10n.text("Review time")
                let practiceLabel = L10n.text("Cram")
                let hasPractice = stats.practice.seconds > 0
                let labels: [String] = (stackID == nil ? [appLabel] : []) + [reviewLabel] + (hasPractice ? [practiceLabel] : [])
                let appColor = AppColor.accent.opacity(0.4)
                let colors: [Color] = (stackID == nil ? [appColor] : []) + [AppColor.accentStrong] + (hasPractice ? [AppColor.success] : [])
                Chart(stats.days) { day in
                    if stackID == nil {
                        BarMark(
                            x: .value("Day", day.date),
                            y: .value("Minutes", day.appSeconds / 60)
                        )
                        .foregroundStyle(by: .value("Kind", appLabel))
                        LineMark(
                            x: .value("Day", day.date),
                            y: .value("Minutes", day.reviewSeconds / 60),
                            series: .value("Kind", reviewLabel)
                        )
                        .foregroundStyle(by: .value("Kind", reviewLabel))
                    } else {
                        BarMark(
                            x: .value("Day", day.date),
                            y: .value("Minutes", day.reviewSeconds / 60)
                        )
                        .foregroundStyle(by: .value("Kind", reviewLabel))
                    }
                    if hasPractice {
                        LineMark(
                            x: .value("Day", day.date),
                            y: .value("Minutes", day.practiceSeconds / 60),
                            series: .value("Kind", practiceLabel)
                        )
                        .foregroundStyle(by: .value("Kind", practiceLabel))
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    }
                }
                .chartForegroundStyleScale(
                    domain: labels,
                    range: colors
                )
                .chartYAxisLabel("Minutes")
                .chartTextSize()
                .frame(height: 190)
                .padding(16)
            }
        }
    }

    private func answersChart(_ stats: LibraryStatistics) -> some View {
        TitledGroup(title: "Answers per day") {
            if stats.days.allSatisfy({ $0.reviews == 0 }) {
                Text("No statistics yet")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                let goodLabel = L10n.text("Good")
                let againLabel = L10n.text("Again")
                Chart(stats.days) { day in
                    BarMark(
                        x: .value("Day", day.date),
                        y: .value("Count", day.good)
                    )
                    .foregroundStyle(by: .value("Answer", goodLabel))
                    BarMark(
                        x: .value("Day", day.date),
                        y: .value("Count", day.again)
                    )
                    .foregroundStyle(by: .value("Answer", againLabel))
                }
                .chartForegroundStyleScale([
                    goodLabel: AppColor.success,
                    againLabel: AppColor.danger
                ])
                .chartTextSize()
                .frame(height: 190)
                .padding(16)
            }
        }
    }

    private func stackBreakdown(_ stats: LibraryStatistics) -> some View {
        TitledGroup(title: "By stack") {
            ForEach(Array(stats.stacks.enumerated()), id: \.element.id) { index, stack in
                NavigationLink(value: AppRoute.statistics(stack.id, rangeDays: rangeDays)) {
                    HStack(spacing: 12) {
                        InitialTile(word: stack.name, id: stack.id, size: 38)
                        AdaptiveRow {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(stack.name)
                                    .font(AppFont.fieldValue())
                                    .foregroundStyle(AppColor.textPrimary)
                                    .lineLimit(isLargeText ? nil : 1)
                                Text(verbatim: L10n.format("%lld reviews", stack.reviews) + " · " + DurationFormatting.short(stack.reviewSeconds))
                                    .font(AppFont.caption())
                                    .foregroundStyle(AppColor.textSecondary)
                            }
                            Spacer(minLength: 0)
                            Text(verbatim: L10n.percent(stack.accuracy))
                                .font(AppFont.font(13, .semibold))
                                .foregroundStyle(AppColor.textSecondary)
                                .monospacedDigit()
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppColor.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .frame(minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if index < stats.stacks.count - 1 {
                    SettingsDivider(inset: 66)
                }
            }
        }
    }
}

private extension View {
    /// The numbers at the axes cover each other when they are larger. VoiceOver reads them.
    func chartTextSize() -> some View { dynamicTypeSize(...DynamicTypeSize.xxLarge) }
}

/// Learned words at the end of each day. Also in the onboarding.
struct LearnedWordsChart: View {
    let days: [DayStatistics]

    var body: some View {
        Chart(days) { day in
            BarMark(x: .value("Day", day.date, unit: .day), y: .value("Count", day.learned))
                .foregroundStyle(day.id == days.last?.id ? AppColor.accentStrong : AppColor.accent)
                .accessibilityLabel(Text(verbatim: L10n.day(day.date)))
                .accessibilityValue(Text(verbatim: L10n.text("Learned words") + ": \(day.learned)"))
        }
        .chartTextSize()
    }
}
