import Foundation
import WatchConnectivity
import WidgetKit

/// Takes the words from the phone and asks for them.
final class WatchReceiver: NSObject, WCSessionDelegate, Sendable {
    private let received: @MainActor @Sendable (WatchCopy) -> Void
    private let checked: @MainActor @Sendable (Date) -> Void
    private let refused: @MainActor @Sendable () -> Void

    init(
        received: @escaping @MainActor @Sendable (WatchCopy) -> Void,
        checked: @escaping @MainActor @Sendable (Date) -> Void,
        refused: @escaping @MainActor @Sendable () -> Void
    ) {
        (self.received, self.checked, self.refused) = (received, checked, refused)
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Wakes the app on the phone when it is near. It sends the words when these are not the newest.
    func ask() {
        let session = WCSession.default
        guard session.activationState == .activated else { return session.activate() }
        guard session.isReachable else { return }
        session.sendMessage([WatchMessage.wantsWords: WatchStore.fingerprint], replyHandler: nil) { [refused] _ in
            Task { @MainActor in refused() }
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        read(session.receivedApplicationContext)
        ask()
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { read(applicationContext) }

    private func read(_ context: [String: Any]) {
        guard let date = context[WatchMessage.checked] as? Date else { return }
        Task { @MainActor in checked(date) }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { ask() }
    }

    /// The file is deleted as soon as this returns, and in the background the app may sleep then: the words are stored at once.
    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let data = try? Data(contentsOf: file.fileURL), let words = try? WatchCopy(encoded: data),
              (try? WatchStore.save(data, fingerprint: file.metadata?[WatchMessage.fingerprint] as? String)) != nil else { return }
        WidgetCenter.shared.reloadAllTimelines()
        Task { @MainActor in received(words) }
    }

    /// Keeps the app awake in the background until everything has arrived.
    static func finishDeliveries() async {
        let session = WCSession.default
        let end = Date.now.addingTimeInterval(15)
        while !Task.isCancelled, .now < end, session.activationState != .activated || session.hasContentPending {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }
}
