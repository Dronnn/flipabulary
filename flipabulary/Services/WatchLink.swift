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
    /// How often in a row the words could not even be prepared.
    private var unprepared = 0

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
        sending = Task.withBackgroundTime {
            while self.needsSending {
                if self.reported == nil { try? await Task.sleep(for: .seconds(3)) }
                // The words are read after this: all changes and questions until here get the same answer.
                let isPublished = await self.maintenance.isPublished()
                let reported = self.reported
                (self.needsSending, self.reported) = (false, nil)
                let isAnswered = isPublished ? await self.send(through: session, reported: reported) : false
                if isAnswered { self.unprepared = 0 } else { self.preparationFailed(asked: reported != nil, session) }
            }
            self.sending = nil
        }
    }

    /// False when the words could not be prepared.
    private func send(through session: WCSession, reported: String?) async -> Bool {
        let watch = session.watchDirectoryURL
        let now = maintenance.clock.now
        guard let words = await Self.words(
            container: maintenance.container, store: maintenance.snapshotStore, now: now, calendar: maintenance.calendar,
            speech: maintenance.preferences.preferences.speech
        ) else { return false }
        // Another watch by now: its activation asks for the words anew.
        guard session.watchDirectoryURL == watch else { return true }
        let underway = session.outstandingFileTransfers
        guard !underway.contains(where: { $0.file.metadata?[WatchMessage.fingerprint] as? String == words.fingerprint }) else { return true }
        // With other words underway the watch may get those after all: then these go out once more.
        if underway.isEmpty, words.fingerprint == reported ?? Self.sentFingerprint(session) {
            try? session.updateApplicationContext([WatchMessage.checked: now])
            return true
        }
        guard let url = await Self.file(words.copy) else { return false }
        guard session.watchDirectoryURL == watch else {
            Self.delete(url)
            return true
        }
        // Only the newest words matter.
        session.outstandingFileTransfers.forEach { $0.cancel() }
        session.transferFile(url, metadata: [WatchMessage.fingerprint: words.fingerprint])
        return true
    }

    // MARK: The file

    private static func words(
        container: ModelContainer, store: WidgetSnapshotStore, now: Date, calendar: Calendar, speech: SpeechSettings
    ) async -> (copy: WatchCopy, fingerprint: String)? {
        await Task.detached(priority: .utility) {
            guard let snapshot = store.load(), let copy = try? WatchCopy(snapshot, in: ModelContext(container), now: now, calendar: calendar, speech: speech),
                  let fingerprint = try? copy.fingerprint() else { return nil }
            return (copy, fingerprint)
        }.value
    }

    private static func file(_ copy: WatchCopy) async -> URL? {
        await Task.detached(priority: .utility) {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString)")
            return (try? copy.encoded().write(to: url)) != nil ? url : nil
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

    /// A question of the watch stays open. What it has was remembered when it asked.
    private func preparationFailed(asked: Bool, _ session: WCSession) {
        guard unprepared < 3 else { return unprepared = 0 }
        unprepared += 1
        Task {
            try? await Task.sleep(for: .seconds(30))
            self.wordsChanged(reported: asked ? Self.sentFingerprint(session) ?? "" : nil)
        }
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
    init(_ snapshot: WidgetSnapshot, in context: ModelContext, now: Date, calendar: Calendar, speech: SpeechSettings = SpeechSettings()) throws {
        let recent = try context.recentGrades()
        var examples: [UUID: String] = [:], difficult = Set<UUID>()
        for card in try context.fetch(FetchDescriptor<VocabularyCard>()) {
            if let example = card.sourceExample.nonBlank { examples[card.id] = example }
            if card.difficultOverride ?? recent[card.id, default: []].isDifficult { difficult.insert(card.id) }
        }
        self.init(
            snapshot: snapshot, examples: examples, difficult: difficult,
            answers: try context.answers(onLast: 7, until: now, calendar: calendar),
            today: try context.answersToday(now, calendar: calendar),
            // Recordings stay on the phone, so the watch reads those words as well.
            languages: speech.engine == .off ? [:] : Dictionary(
                try context.fetch(FetchDescriptor<VocabularyStack>()).compactMap { stack in stack.wordLanguageCode.map { (stack.id, $0) } },
                uniquingKeysWith: { first, _ in first }
            ),
            silent: Set(speech.words.filter { $0.value == .silent }.keys)
        )
    }

    /// Says whether the watch would show the same. What follows from the clock is left out, the watch counts it itself.
    func fingerprint() throws -> String {
        var copy = self
        copy.snapshot.generatedAt = .distantPast
        for index in copy.snapshot.stacks.indices { copy.snapshot.stacks[index].dueCount = 0 }
        for index in copy.snapshot.wordSets.indices { copy.snapshot.wordSets[index].dueCount = 0 }
        return try SHA256.hash(data: copy.json()).map { String(format: "%02x", $0) }.joined()
    }
}
