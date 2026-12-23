import SwiftUI

extension PracticeStatistics {
    /// "14 answers · Mistakes: 3"
    var countText: String {
        L10n.format("%lld answers", answers) + " · " + L10n.inLine(L10n.format("Mistakes: %lld", mistakes))
    }
}

/// The answers of a word in Practice, by day. Only to read.
struct PracticeHistoryView: View {
    @Environment(AppEnvironment.self) private var app
    let cardID: UUID
    let statistics: WordStatistics

    var body: some View {
        AnswerHistoryList(title: "Cram") {
            await app.library.practiceHistory(cardID: cardID, offset: $0, limit: $1)
        } header: {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(statistics.word) · \(statistics.translation)")
                        .font(AppFont.font(17, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: statistics.practice.countText + " · " + L10n.inLine("Accuracy") + " " + L10n.percent(statistics.practice.accuracy))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(Color.clear)
        } row: {
            row($0)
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
                    .font(AppFont.font(15, .semibold))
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
            .font(AppFont.font(12.5, .semibold))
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
}
