import AVFoundation
import Observation

/// Reads a word aloud with a voice of the watch.
@MainActor
@Observable
final class WatchSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    var isSpeaking: Bool { turn != nil }
    /// The newest tap; nil when nothing is heard.
    private var turn: UUID?
    /// Nil until they are read.
    private var voices: [SpeechVoice]?
    @ObservationIgnored private var spoken: AVSpeechUtterance?
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let session = SessionSwitch()

    /// Takes a moment, so it happens in the background, one switch after the other.
    private actor SessionSwitch {
        func activate() throws {
            try AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true)
        }

        func deactivate() { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    override init() {
        super.init()
        synthesizer.delegate = self
        Task {
            await readVoices()
            // A voice was downloaded or deleted.
            for await _ in NotificationCenter.default.notifications(named: AVSpeechSynthesizer.availableVoicesDidChangeNotification).map({ _ in }) {
                await readVoices()
            }
        }
    }

    private func readVoices() async { voices = await Task.detached { SpeechVoice.onThisDevice() }.value }

    func canSpeak(_ language: String) -> Bool { voices?.contains { $0.speaks(language) } == true }

    func toggle(_ word: String, in language: String) {
        guard !isSpeaking else { return stop() }
        let voice = SpeechVoice.best(of: voices ?? [], for: language, regions: [Locale.current.region?.identifier].compactMap { $0 })
        guard let text = Speech.text(of: word), let utterance = AVSpeechUtterance.of(Speech(text: text, languageCode: language, voiceID: voice?.id)) else { return }
        let turn = UUID()
        self.turn = turn
        Task {
            let isReady = (try? await session.activate()) != nil
            guard turn == self.turn else { return }
            // During a call, for example: the button is a speaker again.
            guard isReady else { return self.turn = nil }
            spoken = utterance
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        guard isSpeaking else { return }
        turn = nil
        spoken = nil
        synthesizer.stopSpeaking(at: .immediate)
        release()
    }

    /// Music of other apps goes on. Another word tapped at once keeps the sound on.
    private func release() {
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if turn == nil { await session.deactivate() }
        }
    }

    private nonisolated func ended(_ utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            // An older word that ends late changes nothing.
            guard spoken.map(ObjectIdentifier.init) == id else { return }
            (turn, spoken) = (nil, nil)
            release()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { ended(utterance) }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { ended(utterance) }
}
