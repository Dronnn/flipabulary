import SwiftUI

/// The way to the AI from a screen that is not its own: age, consent and purchase, each only when it is missing.
struct AIDoor {
    fileprivate var checksAge = false
    fileprivate var hasCheckedAge = false
    fileprivate var showsConsent = false
    fileprivate var showsPurchase = false
    /// The window has done its part: the work goes on when it is closed.
    fileprivate var isPassed = false

    /// False when a window comes up first. Once it is passed, `aiDoor` goes on by itself.
    @MainActor
    mutating func isOpen(for sets: TopicSets) -> Bool {
        guard hasCheckedAge else {
            checksAge = true
            return false
        }
        showsConsent = sets.gate != .open
        return !showsConsent
    }

    mutating func offerPurchase() { showsPurchase = true }
}

extension View {
    /// The windows of the door. `goOn` repeats what the learner wanted.
    func aiDoor(_ door: Binding<AIDoor>, goOn: @escaping () -> Void) -> some View { modifier(AIDoorWindows(door: door, goOn: goOn)) }
}

private struct AIDoorWindows: ViewModifier {
    @Environment(AppEnvironment.self) private var app
    @Binding var door: AIDoor
    let goOn: () -> Void

    func body(content: Content) -> some View {
        content
            .checksAge($door.checksAge) { isSettled in
                guard isSettled else { return app.router.showToast(L10n.text("No internet")) }
                door.hasCheckedAge = true
                goOn()
            }
            .fullScreenCover(isPresented: $door.showsConsent, onDismiss: closed) {
                TopicSetGateView(close: { door.showsConsent = false }, addWord: { door.showsConsent = false }, goBack: { door.showsConsent = false })
                    .background(AppColor.page)
                    .environment(app)
                    .onChange(of: app.services.topicSets.gate) { _, gate in
                        guard gate == .open else { return }
                        door.isPassed = true
                        door.showsConsent = false
                    }
            }
            .fullScreenCover(isPresented: $door.showsPurchase, onDismiss: closed) {
                TopicSetPurchaseView { door.isPassed = true }
                    .environment(app)
            }
    }

    private func closed() {
        guard door.isPassed else { return }
        door.isPassed = false
        goOn()
    }
}
