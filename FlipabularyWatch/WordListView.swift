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
                    WatchWordRow(card: card, translationFirst: model.choice.translationFirst, isOpen: model.opensAll || opened.contains(card.id))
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
        #if DEBUG
        .onAppear { if WatchDebug.shows("one"), let first = model.round.first { opened = [first.id] } }
        #endif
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
            WatchEye(isOpen: model.opensAll)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 14)
        .padding(.bottom, 14)
        .accessibilityLabel(model.opensAll ? "Hide translations" : "Show translations")
        .accessibilityIdentifier("list.eye")
    }
}
