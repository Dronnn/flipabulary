import SwiftUI

/// Which words, in which order, and which side comes first.
struct ChoiceView: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let words = model.words {
                    row("All words", count: words.snapshot.stacks.reduce(0) { $0 + $1.cards.count }, .all)
                    ForEach(words.snapshot.stacks) { row(name: $0.name, count: $0.cards.count, .stack($0.id)) }
                    ForEach(words.snapshot.wordSets) { row(name: $0.name, count: $0.cards.count, .wordSet($0.id)) }
                    heading("Words to show")
                    ForEach(WatchChoice.Words.allCases, id: \.self) { kind in
                        WatchChoiceRow(
                            title: Text(kind == .all ? "All" : LocalizedStringKey(kind.title)),
                            count: kind == .all ? nil : words.cards(of: model.choice.source, words: kind, at: .now)?.count,
                            isChosen: model.choice.words == kind
                        ) { model.choice.words = kind }
                    }
                    heading("Order")
                    option("In order", isChosen: model.choice.order == .inOrder) { model.choice.order = .inOrder }
                    option("Shuffled", isChosen: model.choice.order == .shuffled) { model.choice.order = .shuffled }
                    heading("Shown first")
                    option("Word", isChosen: !model.choice.translationFirst) { model.choice.translationFirst = false }
                    option("Translation", isChosen: model.choice.translationFirst) { model.choice.translationFirst = true }
                    if let checked = model.checked, checked < .now.addingTimeInterval(-7 * 86_400) { oldWords(checked) }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 20)
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func row(_ title: LocalizedStringKey, count: Int, _ source: LockScreenSource) -> some View {
        WatchChoiceRow(title: Text(title), count: count, isChosen: model.choice.source == source) { model.choice.source = source }
    }

    private func row(name: String, count: Int, _ source: LockScreenSource) -> some View {
        WatchChoiceRow(title: Text(verbatim: name), count: count, isChosen: model.choice.source == source) { model.choice.source = source }
    }

    private func option(_ title: LocalizedStringKey, isChosen: Bool, action: @escaping () -> Void) -> some View {
        WatchChoiceRow(title: Text(title), count: nil, isChosen: isChosen, action: action)
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.system(.footnote, design: .rounded, weight: .semibold)).foregroundStyle(WatchColor.secondary)
            .padding(.leading, 8).padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func oldWords(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Words from \(date, format: .dateTime.day().month(.wide))").fontWeight(.semibold)
            Text("Open Flipabulary on your iPhone to update them.")
        }
        .font(.system(.footnote, design: .rounded))
        .foregroundStyle(WatchColor.secondary)
        .padding(.horizontal, 8)
        .padding(.top, 10)
    }
}
