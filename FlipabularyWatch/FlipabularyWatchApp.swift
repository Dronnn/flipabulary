import SwiftUI

@main
struct FlipabularyWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .environment(\.locale, model.locale)
        }
        .backgroundTask(.watchConnectivity) { await WatchReceiver.finishDeliveries() }
    }
}

struct WatchRootView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var isChoosing = WatchDebug.shows("choice")

    var body: some View {
        NavigationStack {
            Group {
                if let empty = model.empty {
                    EmptyStateView(state: empty) { action in
                        switch action {
                        case .choose: isChoosing = true
                        case .showAll: model.choice.words = .all
                        }
                    }
                } else if model.showsList {
                    WordListView()
                } else {
                    CardsView { isChoosing = true }
                }
            }
            .navigationDestination(isPresented: $isChoosing) { ChoiceView() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.becameActive() }
        }
        .onOpenURL { url in
            guard case .card(let id)? = AppDestination.parse(url) else { return }
            isChoosing = false
            model.open(id, withAnswer: url.isWithAnswer)
        }
    }
}
