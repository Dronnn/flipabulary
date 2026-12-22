import SwiftUI
import SwiftData
import Charts
import Combine

struct StatisticsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let stackID: UUID?

    @State private var rangeDays: Int
    @State private var statistics: LibraryStatistics?
    @State private var isLoading = true
    @State private var refreshTask: Task<Void, Never>?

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
                } else if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    EmptyStateView(
                        title: "No statistics yet",
                        message: "Complete a review to see your progress."
                    )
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
            await load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await load()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
            scheduleReload()
        }
    }

    private func scheduleReload() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func load() async {
        let live = stackID == nil ? app.services.currentAppUsageInterval() : nil
        let result = await app.library.libraryStatistics(
            stackID: stackID,
            rangeDays: rangeDays,
            now: Date(),
            calendar: app.maintenance.calendar,
            liveAppUsage: live
        )
        guard !Task.isCancelled else { return }
        statistics = result
        isLoading = false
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
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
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
                HStack(spacing: 12) {
                    Text(String(format: app.localized("%lld saved"), stats.saved))
                    Text(verbatim: "·")
                    Text(String(format: app.localized("%lld learned"), stats.learned))
                    Text(verbatim: "·")
                    Text(String(format: app.localized("%lld fully learned"), stats.mastered))
                }
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .padding(16)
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
        .raisedSurface(radius: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text(title)), \(value)"))
    }

    @ViewBuilder
    private func learnedChart(_ stats: LibraryStatistics) -> some View {
        if stats.days.contains(where: { $0.learned > 0 }) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Learned words")
                GroupedSurface {
                    LearnedWordsChart(days: stats.days)
                        .frame(height: 190)
                        .padding(16)
                }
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
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Time per day")
            GroupedSurface {
                if stats.days.allSatisfy({ $0.reviewSeconds == 0 && $0.appSeconds == 0 && $0.practiceSeconds == 0 }) {
                    Text("No statistics yet")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    let appLabel = app.localized("App time")
                    let reviewLabel = app.localized("Review time")
                    let practiceLabel = app.localized("Cram")
                    let hasPractice = stats.practice.seconds > 0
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
                        domain: (stackID == nil ? [appLabel] : []) + [reviewLabel] + (hasPractice ? [practiceLabel] : []),
                        range: (stackID == nil ? [AppColor.accentSoft] : []) + [AppColor.accentStrong] + (hasPractice ? [AppColor.success] : [])
                    )
                    .chartYAxisLabel("Minutes")
                    .frame(height: 190)
                    .padding(16)
                }
            }
        }
    }

    private func answersChart(_ stats: LibraryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Answers per day")
            GroupedSurface {
                if stats.days.allSatisfy({ $0.reviews == 0 }) {
                    Text("No statistics yet")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    let goodLabel = app.localized("Good")
                    let againLabel = app.localized("Again")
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
                    .frame(height: 190)
                    .padding(16)
                }
            }
        }
    }

    private func stackBreakdown(_ stats: LibraryStatistics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "By stack")
            GroupedSurface {
                ForEach(Array(stats.stacks.enumerated()), id: \.element.id) { index, stack in
                    NavigationLink(value: AppRoute.statistics(stack.id, rangeDays: rangeDays)) {
                        HStack(spacing: 12) {
                            InitialTile(word: stack.name, id: stack.id, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(stack.name)
                                    .font(AppFont.fieldValue())
                                    .foregroundStyle(AppColor.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: 4) {
                                    Text(String(format: app.localized("%lld reviews"), stack.reviews))
                                    Text(verbatim: "·")
                                    Text(DurationFormatting.short(stack.reviewSeconds))
                                }
                                .font(AppFont.caption())
                                .foregroundStyle(AppColor.textSecondary)
                            }
                            Spacer(minLength: 8)
                            Text(verbatim: L10n.percent(stack.accuracy))
                                .font(AppFont.font(13, .semibold))
                                .foregroundStyle(AppColor.textSecondary)
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppColor.textMuted)
                        }
                        .padding(.horizontal, 16)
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
    }
}
