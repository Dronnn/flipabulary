import SwiftUI

/// All words of the choice. The translations are covered until they are asked for.
struct WordListView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var isDimmed
    @State private var opened: Set<UUID> = []
    @State private var top: UUID?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(model.round) { card in
                    WordRow(card: card, translationFirst: model.choice.translationFirst, isOpen: model.opensAll || opened.contains(card.id))
                        .onTapGesture { toggle(card.id) }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 8)
            .padding(.bottom, 44)
        }
        .scrollPosition(id: $top, anchor: .top)
        .onAppear { top = model.card?.id }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cards", systemImage: "rectangle.portrait.on.rectangle.portrait.angled.fill") {
                    model.show(top)
                    model.showsList = false
                }
                .opacity(isDimmed ? 0 : 1)
                .accessibilityIdentifier("list.cards")
            }
        }
        .overlay(alignment: .bottomTrailing) { if !isDimmed { eye } }
        .ignoresSafeArea(edges: .bottom)
        .onChange(of: isDimmed) { if isDimmed { opened = [] } }
    }

    private func toggle(_ id: UUID) {
        guard !model.opensAll else { return }
        withAnimation(.easeInOut(duration: 0.2)) { opened.formSymmetricDifference([id]) }
    }

    private var eye: some View {
        Button {
            opened = []
            withAnimation(.easeInOut(duration: 0.2)) { model.opensAll.toggle() }
        } label: {
            Image(systemName: model.opensAll ? "eye.slash.fill" : "eye.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WatchColor.ink)
                .frame(width: 42, height: 42)
                .background(WatchColor.accent, in: .circle)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 14)
        .padding(.bottom, 14)
        .accessibilityLabel(model.opensAll ? "Hide translations" : "Show translations")
        .accessibilityIdentifier("list.eye")
    }
}

private struct WordRow: View {
    let card: WidgetCardSnapshot
    let translationFirst: Bool
    let isOpen: Bool

    private var question: String { translationFirst ? card.translation : card.word }
    private var answer: String { translationFirst ? card.word : card.translation }

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(WatchColor.tile(card.id)).frame(width: 4, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: question.hyphenated(from: 9)).font(.system(.body, design: .rounded, weight: .bold)).foregroundStyle(WatchColor.text)
                Text(verbatim: answer).font(.system(.footnote, design: .rounded, weight: .medium)).foregroundStyle(WatchColor.secondary)
                    .opacity(isOpen ? 1 : 0)
                    .overlay(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18)).frame(width: 84, height: 9).opacity(isOpen ? 0 : 1)
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(WatchColor.row, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: isOpen ? "\(question), \(answer)" : question))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("list.row")
    }
}
