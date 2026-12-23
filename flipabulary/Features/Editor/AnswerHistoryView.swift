import SwiftUI

protocol DatedAnswer: Identifiable {
    var date: Date { get }
}

extension WordReviewHistoryItem: DatedAnswer {}
extension PracticeHistoryItem: DatedAnswer {}

struct AnswerHistoryDay<Item: DatedAnswer>: Identifiable {
    let dayKey: String
    let date: Date
    var items: [Item]

    var id: String { dayKey }
}

enum AnswerHistoryGrouping {
    /// Answers keep their newest-first order and are split whenever the calendar day changes.
    static func groups<Item: DatedAnswer>(for items: [Item], calendar: Calendar) -> [AnswerHistoryDay<Item>] {
        var groups: [AnswerHistoryDay<Item>] = []
        for item in items {
            let key = CalendarTools.dayKey(for: item.date, calendar: calendar)
            if !groups.isEmpty, groups[groups.count - 1].dayKey == key {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append(
                    AnswerHistoryDay(
                        dayKey: key,
                        date: calendar.startOfDay(for: item.date),
                        items: [item]
                    )
                )
            }
        }
        return groups
    }

    static func title(for day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) {
            return L10n.text("Today")
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
           calendar.isDate(day, inSameDayAs: yesterday) {
            return L10n.text("Yesterday")
        }
        return L10n.day(day)
    }
}

/// The answers of a word by day, newest first, page by page. Only to read.
struct AnswerHistoryList<Item: DatedAnswer & Sendable, Header: View, Row: View>: View where Item.ID == UUID {
    @Environment(AppEnvironment.self) private var app
    let title: LocalizedStringKey
    /// One page of answers.
    let load: (_ offset: Int, _ limit: Int) async -> [Item]
    @ViewBuilder var header: Header
    @ViewBuilder var row: (Item) -> Row

    @State private var items: [Item] = []
    @State private var isLoading = false
    @State private var hasMore = true

    private let pageSize = 100

    var body: some View {
        let now = Date()
        let calendar = app.maintenance.calendar
        List {
            header
            if items.isEmpty, isLoading {
                Section {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
                .listRowBackground(Color.clear)
            }
            ForEach(AnswerHistoryGrouping.groups(for: items, calendar: calendar)) { group in
                Section {
                    ForEach(group.items) { item in
                        row(item)
                            .listRowBackground(AppColor.surface)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                            .listRowSeparatorTint(AppColor.divider)
                            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 16 }
                            .onAppear {
                                guard item.id == items.last?.id else { return }
                                Task { await loadNextPage() }
                            }
                    }
                } header: {
                    Text(verbatim: AnswerHistoryGrouping.title(for: group.date, now: now, calendar: calendar))
                        .font(AppFont.sectionLabel())
                        .foregroundStyle(AppColor.textSecondary)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AppColor.page)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if items.isEmpty { await loadNextPage() }
        }
    }

    private func loadNextPage() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        defer { isLoading = false }
        let page = await load(items.count, pageSize)
        guard !Task.isCancelled else { return }
        // An answer given meanwhile in another window moves the pages.
        let known = Set(items.map(\.id))
        items.append(contentsOf: page.filter { !known.contains($0.id) })
        hasMore = page.count == pageSize
    }
}

struct AnswerHistoryView: View {
    @Environment(AppEnvironment.self) private var app
    let cardID: UUID
    let statistics: WordStatistics

    private var totalsText: String {
        L10n.format(
            "%lld answers · Good %lld · Again %lld",
            statistics.totalGrades,
            statistics.goodCount,
            statistics.againCount
        )
    }

    var body: some View {
        AnswerHistoryList(title: "Answer history") {
            await app.library.answerHistory(cardID: cardID, offset: $0, limit: $1)
        } header: {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: statistics.word)
                        .font(AppFont.font(20, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: totalsText)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(statistics.word), \(totalsText)"))
            }
            .listRowBackground(AppColor.surface)
        } row: {
            historyRow($0)
        }
    }

    private func historyRow(_ item: WordReviewHistoryItem) -> some View {
        let timeText = L10n.time(item.date)
        let durationText = DurationFormatting.short(item.frontSeconds + item.backSeconds)
        return HStack(spacing: 10) {
            Image(systemName: item.grade == .good ? "arrow.right.circle.fill" : "arrow.left.circle.fill")
                .foregroundStyle(item.grade == .good ? AppColor.success : AppColor.danger)
            Text(LocalizedStringKey(item.grade.title))
                .font(AppFont.font(15, .medium))
                .foregroundStyle(AppColor.textPrimary)
            Spacer(minLength: 6)
            Text(verbatim: timeText)
                .font(AppFont.font(14, .regular))
                .foregroundStyle(AppColor.textSecondary)
            Text(verbatim: durationText)
                .font(AppFont.font(13, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .monospacedDigit()
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(L10n.text(item.grade.title)), \(timeText), \(durationText)"))
    }
}
