import SwiftUI

extension PracticeStatistics {
    /// "14 answers · Mistakes: 3"
    var countText: String {
        L10n.format("%lld answers", answers) + " · " + L10n.format("Mistakes: %lld", mistakes)
    }
}

/// The answers of a word in Practice, by day. Only to read.
struct PracticeHistoryView: View {
    @Environment(AppEnvironment.self) private var app
    let cardID: UUID
    let statistics: WordStatistics

    @State private var items: [PracticeHistoryItem] = []
    @State private var isLoading = false
    @State private var hasMore = true

    private let pageSize = 100

    var body: some View {
        let now = Date()
        let calendar = app.maintenance.calendar
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(statistics.word) · \(statistics.translation)")
                        .font(AppFont.font(18, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: statistics.practice.countText + " · " + L10n.text("Accuracy") + " " + L10n.percent(statistics.practice.accuracy))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            } footer: {
                Text("Only first answers count, repeats after a mistake do not.")
                    .font(AppFont.caption())
            }
            .listRowBackground(AppColor.surface)

            ForEach(AnswerHistoryGrouping.groups(for: items, calendar: calendar)) { group in
                Section {
                    ForEach(group.items) { item in
                        row(item)
                            .listRowBackground(AppColor.surface)
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                            .listRowSeparatorTint(AppColor.divider)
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
        .navigationTitle("Cram")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard items.isEmpty else { return }
            await loadNextPage()
        }
    }

    private func row(_ item: PracticeHistoryItem) -> some View {
        let isRight = item.result.countsAsRight
        return HStack(spacing: 10) {
            Image(systemName: item.mode?.systemImage ?? "questionmark")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(item.mode?.title ?? "Another mode"))
                    .font(AppFont.font(15, .medium))
                    .foregroundStyle(AppColor.textPrimary)
                if item.isRepeat {
                    Text("Repeat")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            Spacer(minLength: 6)
            Text(verbatim: L10n.time(item.date))
                .font(AppFont.font(14, .regular))
                .foregroundStyle(AppColor.textSecondary)
            Label {
                Text(LocalizedStringKey(title(item.result)))
            } icon: {
                Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
            }
            .font(AppFont.font(13, .medium))
            .foregroundStyle(isRight ? AppColor.success : AppColor.danger)
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }

    private func title(_ result: PracticeResult) -> String {
        switch result {
        case .right: "Right"
        case .almost: "Almost right"
        case .helped: "With a hint"
        case .wrong: "Wrong"
        }
    }

    private func loadNextPage() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        defer { isLoading = false }
        let page = await app.library.practiceHistory(cardID: cardID, offset: items.count, limit: pageSize)
        guard !Task.isCancelled else { return }
        // An answer given meanwhile in another window moves the pages.
        let known = Set(items.map(\.id))
        items.append(contentsOf: page.filter { !known.contains($0.id) })
        hasMore = page.count == pageSize
    }
}
