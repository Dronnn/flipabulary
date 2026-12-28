import CryptoKit
import Foundation
import SwiftData
import WatchConnectivity

/// Sends the words to the watch app. The watch only asks for them, it never changes the library.
@MainActor
final class WatchLink: NSObject {
    private let maintenance: MaintenanceService
    private let session: WCSession?
    private var sending: Task<Void, Never>?
    private var needsSending = false
    /// The words the watch says it has, while its question is open.
    private var reported: String?
    /// Words that did not get through are sent again a few times, not without end.
    private var failed: (fingerprint: String, times: Int)?

    init(maintenance: MaintenanceService) {
        self.maintenance = maintenance
        session = WCSession.isSupported() && !DebugLaunch.hostsUnitTests ? .default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    /// Several changes in a row go out as one file. `reported`: the watch asks and wants an answer now.
    func wordsChanged(reported: String? = nil) {
        // Whoever asks is installed, also when iOS has not noticed yet.
        guard let session, session.activationState == .activated, reported != nil || (session.isPaired && session.isWatchAppInstalled) else { return }
        needsSending = true
        self.reported = reported ?? self.reported
        guard sending == nil else { return }
        sending = Task.finishingInBackground {
            while self.needsSending {
                if self.reported == nil { try? await Task.sleep(for: .seconds(3)) }
                let reported = self.reported
                (self.needsSending, self.reported) = (false, nil)
                await self.send(through: session, reported: reported)
            }
            self.sending = nil
        }
    }

    private func send(through session: WCSession, reported: String?) async {
        guard await maintenance.isPublished() else { return }
        let now = maintenance.clock.now
        guard let file = await Self.file(
            container: maintenance.container, store: maintenance.snapshotStore, now: now, calendar: maintenance.calendar
        ) else { return }
        let underway = session.outstandingFileTransfers
        guard !underway.contains(where: { $0.file.metadata?[WatchMessage.fingerprint] as? String == file.fingerprint }) else {
            return Self.delete(file.url)
        }
        // With other words underway the watch may get those after all: then these go out once more.
        if underway.isEmpty, file.fingerprint == reported ?? Self.sentFingerprint(session) {
            Self.delete(file.url)
            try? session.updateApplicationContext([WatchMessage.checked: now])
            return
        }
        // Only the newest words matter.
        underway.forEach { $0.cancel() }
        session.transferFile(file.url, metadata: [WatchMessage.fingerprint: file.fingerprint])
    }

    // MARK: The file

    private struct File: Sendable {
        let url: URL
        let fingerprint: String
    }

    private static func file(container: ModelContainer, store: WidgetSnapshotStore, now: Date, calendar: Calendar) async -> File? {
        await Task.detached(priority: .utility) {
            guard let snapshot = store.load(), let copy = try? WatchCopy(snapshot, in: ModelContext(container), now: now, calendar: calendar),
                  let data = try? copy.encoded(), let fingerprint = try? copy.fingerprint() else { return nil }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString)")
            guard (try? data.write(to: url)) != nil else { return nil }
            return File(url: url, fingerprint: fingerprint)
        }.value
    }

    nonisolated private static func delete(_ url: URL) { try? FileManager.default.removeItem(at: url) }

    /// iOS empties this folder when the watch app is deleted: then everything is sent anew.
    nonisolated private static func fingerprintURL(_ session: WCSession) -> URL? { session.watchDirectoryURL?.appendingPathComponent("sent-words") }

    nonisolated private static func sentFingerprint(_ session: WCSession) -> String? {
        fingerprintURL(session).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    nonisolated private static func remember(_ fingerprint: String, _ session: WCSession) {
        if let url = fingerprintURL(session) { try? fingerprint.write(to: url, atomically: true, encoding: .utf8) }
    }

    private func transferFailed(_ fingerprint: String) {
        let times = failed?.fingerprint == fingerprint ? failed?.times ?? 0 : 0
        guard times < 3 else { return }
        failed = (fingerprint, times + 1)
        Task {
            try? await Task.sleep(for: .seconds(30))
            self.wordsChanged()
        }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.wordsChanged() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The learner has changed to another watch.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.wordsChanged() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { answer(message, session) }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { answer(userInfo, session) }

    /// The watch says which words it has. It knows better than the last transfer: storing them there may have failed.
    nonisolated private func answer(_ message: [String: Any], _ session: WCSession) {
        guard let fingerprint = message[WatchMessage.wantsWords] as? String else { return }
        Self.remember(fingerprint, session)
        Task { @MainActor in
            self.maintenance.refresh()
            self.wordsChanged(reported: fingerprint)
        }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        Self.delete(fileTransfer.file.fileURL)
        guard let fingerprint = fileTransfer.file.metadata?[WatchMessage.fingerprint] as? String else { return }
        if error == nil { Self.remember(fingerprint, session) } else { Task { @MainActor in self.transferFailed(fingerprint) } }
    }
}

extension WatchCopy {
    /// Adds what the widgets of the phone do not need.
    init(_ snapshot: WidgetSnapshot, in context: ModelContext, now: Date, calendar: Calendar) throws {
        let recent = context.recentGrades()
        var examples: [UUID: String] = [:], difficult = Set<UUID>()
        for card in try context.fetch(FetchDescriptor<VocabularyCard>()) {
            if let example = card.sourceExample.nonBlank { examples[card.id] = example }
            if card.difficultOverride ?? recent[card.id, default: []].isDifficult { difficult.insert(card.id) }
        }
        self.init(
            snapshot: snapshot, examples: examples, difficult: difficult,
            answers: try context.answers(onLast: 7, until: now, calendar: calendar)
        )
    }

    /// Says whether the watch would show the same. What follows from the clock is left out, the watch counts it itself.
    func fingerprint() throws -> String {
        var copy = self
        copy.snapshot.generatedAt = .distantPast
        for index in copy.snapshot.stacks.indices { copy.snapshot.stacks[index].dueCount = 0 }
        for index in copy.snapshot.wordSets.indices { copy.snapshot.wordSets[index].dueCount = 0 }
        return try SHA256.hash(data: copy.encoded()).map { String(format: "%02x", $0) }.joined()
    }
}
