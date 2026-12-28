import Foundation
import WatchConnectivity

/// Takes the words from the phone and asks for them.
final class WatchReceiver: NSObject, WCSessionDelegate, Sendable {
    private let received: @MainActor @Sendable (Data) -> Void
    private let checked: @MainActor @Sendable (Date) -> Void
    private let refused: @MainActor @Sendable () -> Void

    init(
        received: @escaping @MainActor @Sendable (Data) -> Void,
        checked: @escaping @MainActor @Sendable (Date) -> Void,
        refused: @escaping @MainActor @Sendable () -> Void
    ) {
        (self.received, self.checked, self.refused) = (received, checked, refused)
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Wakes the app on the phone when it is near. `hasNone`: the watch has no words yet.
    func ask(hasNone: Bool) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage([WatchMessage.wantsWords: hasNone], replyHandler: nil) { [refused] _ in
            Task { @MainActor in refused() }
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let hasNone = WatchStore.loadWords() == nil
        read(session.receivedApplicationContext)
        ask(hasNone: hasNone)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { read(applicationContext) }

    private func read(_ context: [String: Any]) {
        guard let date = context[WatchMessage.checked] as? Date else { return }
        Task { @MainActor in checked(date) }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { ask(hasNone: WatchStore.loadWords() == nil) }
    }

    /// The file is deleted as soon as this returns.
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let data = try? Data(contentsOf: file.fileURL) else { return }
        Task { @MainActor in received(data) }
    }
}
