import AVFoundation
import Observation
import UIKit

enum MicrophoneAccess: Equatable, Sendable {
    case notAsked, denied, granted
}

/// Microphone and speaker. Behind a protocol, so that tests neither listen nor make noise.
@MainActor
protocol WordSoundDevice: AnyObject {
    var microphoneAccess: MicrophoneAccess { get }
    func requestMicrophone() async
    func startRecording(limit: TimeInterval) async throws
    var isRecording: Bool { get }
    var recordedTime: TimeInterval { get }
    /// 0 is silence, 1 the loudest.
    var level: Double { get }
    /// Ends the recording and hands it over.
    func finishRecording() -> Data?
    func startPlaying(_ data: Data) async throws
    /// Says a word with the voice of the system. What comes by itself is quiet when the phone is.
    func startSpeaking(_ speech: Speech, isUnasked: Bool) async throws
    var isPlaying: Bool { get }
    /// 0...1
    var playedShare: Double { get }
    func stopPlaying()
    /// Lets the music of other apps go on.
    func release() async
}

/// Records the learner's own voice for a word and plays it. One for all windows: a new sound ends the one before.
@MainActor
@Observable
final class WordSoundService {
    static let limit: TimeInterval = 10
    /// Shorter is a slip of the finger.
    static let shortest: TimeInterval = 0.3
    static let barCount = 36

    enum Activity: Equatable {
        case idle
        case recording(owner: UUID)
        case playing(owner: UUID)
    }

    private(set) var activity = Activity.idle
    private(set) var microphoneAccess: MicrophoneAccess
    private(set) var recordedTime: TimeInterval = 0
    /// Loudness so far, one value for every bar of the wave.
    private(set) var levels: [Double] = []
    private(set) var playedShare: Double = 0

    @ObservationIgnored private let device: WordSoundDevice
    @ObservationIgnored private var onRecorded: ((Data) -> Void)?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private(set) var releasing: Task<Void, Never>?
    /// The newest request wins when the audio system answers late.
    @ObservationIgnored private var request = 0
    /// A call came in, the headphones were pulled out or the app was left: what was asked for before is not heard after it.
    @ObservationIgnored private(set) var interruptions = 0
    @ObservationIgnored nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init(device: WordSoundDevice? = nil) {
        let device = device ?? SystemWordSoundDevice()
        self.device = device
        microphoneAccess = device.microphoneAccess
        observe(AVAudioSession.interruptionNotification) { note in
            note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
        }
        // Headphones pulled out: the word must not go on aloud.
        observe(AVAudioSession.routeChangeNotification) { note in
            note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        }
        observe(UIApplication.didEnterBackgroundNotification) { _ in true }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private func observe(_ name: Notification.Name, when matters: @escaping @Sendable (Notification) -> Bool) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            guard matters(note) else { return }
            MainActor.assumeIsolated {
                self?.interruptions += 1
                self?.stop()
            }
        })
    }

    func isRecording(_ owner: UUID) -> Bool { activity == .recording(owner: owner) }
    func isPlaying(_ owner: UUID) -> Bool { activity == .playing(owner: owner) }

    // MARK: Microphone

    func refreshMicrophoneAccess() { microphoneAccess = device.microphoneAccess }

    func requestMicrophone() async {
        await device.requestMicrophone()
        refreshMicrophoneAccess()
    }

    // MARK: Recording

    /// `onRecorded` gets the sound when the learner stops, after ten seconds, or when a call comes in.
    func record(owner: UUID, onRecorded: @escaping (Data) -> Void) async -> Bool {
        stop()
        request += 1
        let request = request
        activity = .recording(owner: owner)
        recordedTime = 0
        levels = []
        do {
            try await device.startRecording(limit: Self.limit)
        } catch {
            guard request == self.request else { return true }
            end()
            return false
        }
        guard request == self.request else {
            // Stopped before it began.
            if case .recording = activity {} else { _ = device.finishRecording() }
            return true
        }
        self.onRecorded = onRecorded
        tick()
        return true
    }

    /// Ends what is going on. A recording is kept, unless it is too short to hold a word.
    func stop() {
        switch activity {
        case .idle:
            return
        case .recording:
            let isLongEnough = device.recordedTime >= Self.shortest || !device.isRecording && recordedTime >= Self.shortest
            let data = device.finishRecording()
            let onRecorded = onRecorded
            end()
            if isLongEnough, let data { onRecorded?(data) }
        case .playing:
            device.stopPlaying()
            end()
        }
    }

    /// A recording in another window goes on.
    func stopPlaying() {
        if case .playing = activity { stop() }
    }

    /// Ends the sound of this place only.
    func stop(owner: UUID) {
        if isRecording(owner) || isPlaying(owner) { stop() }
    }

    /// Throws the running recording away.
    func cancelRecording(owner: UUID) {
        guard isRecording(owner) else { return }
        onRecorded = nil
        stop()
    }

    // MARK: Playing

    func play(_ data: Data, owner: UUID) async -> Bool {
        await play(owner: owner) { try await $0.startPlaying(data) }
    }

    /// The same for the voice of the system.
    func say(_ speech: Speech, owner: UUID) async -> Bool {
        await play(owner: owner) { try await $0.startSpeaking(speech, isUnasked: false) }
    }

    private func play(owner: UUID, _ start: (WordSoundDevice) async throws -> Void) async -> Bool {
        stop()
        request += 1
        let request = request
        activity = .playing(owner: owner)
        do {
            try await start(device)
        } catch {
            guard request == self.request else { return true }
            end()
            return false
        }
        guard request == self.request else {
            if case .playing = activity {} else { device.stopPlaying() }
            return true
        }
        tick()
        return true
    }

    /// The card speaks by itself. A recording in another window is not cut off by it.
    func playUnasked(_ data: Data, owner: UUID) async {
        if case .recording = activity { return }
        _ = await play(data, owner: owner)
    }

    func sayUnasked(_ speech: Speech, owner: UUID) async {
        if case .recording = activity { return }
        _ = await play(owner: owner) { try await $0.startSpeaking(speech, isUnasked: true) }
    }

    private func end() {
        request += 1
        ticker?.cancel()
        ticker = nil
        onRecorded = nil
        activity = .idle
        playedShare = 0
        levels = []
        let request = request
        releasing = Task {
            // The next card may speak right away.
            try? await Task.sleep(for: .milliseconds(400))
            guard request == self.request else { return }
            await device.release()
        }
    }

    private func tick() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.update()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func update() {
        switch activity {
        case .idle:
            break
        case .recording:
            guard device.isRecording else { return stop() }
            recordedTime = min(device.recordedTime, Self.limit)
            let bars = min(Self.barCount, Int(recordedTime / Self.limit * Double(Self.barCount)) + 1)
            while levels.count < bars { levels.append(0) }
            levels[bars - 1] = max(levels[bars - 1], device.level)
        case .playing:
            guard device.isPlaying else { return stop() }
            playedShare = device.playedShare
        }
    }
}

/// Switching the audio system takes a moment, so it happens in the background, one switch after the other. One for the
/// words and the games.
actor AudioSessionSwitch {
    static let shared = AudioSessionSwitch()

    /// A word is recorded or heard.
    private var isTaken = false

    func activate(_ category: AVAudioSession.Category) throws {
        isTaken = true
        let session = AVAudioSession.sharedInstance()
        // Playback is heard in silent mode too: the learner asked for it.
        try session.setCategory(category, options: category == .playback ? .duckOthers : [])
        try session.setActive(true)
    }

    func deactivate() {
        isTaken = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        rest()
    }

    /// The tones of the games follow the silent switch and leave the music on, unless a word has the sound now.
    func rest() {
        let session = AVAudioSession.sharedInstance()
        if !isTaken, session.category != .ambient { try? session.setCategory(.ambient) }
    }
}

@MainActor
final class SystemWordSoundDevice: WordSoundDevice {
    private struct Failure: Error {}

    private let session = AudioSessionSwitch.shared
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    /// One for all words: a new one takes long to begin.
    private lazy var speaker = Speaker()
    /// Counts starts and stops: what was called off while the audio system was switching does not begin.
    private var turn = 0

    var microphoneAccess: MicrophoneAccess {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .notAsked
        }
    }

    func requestMicrophone() async { _ = await AVAudioApplication.requestRecordPermission() }

    func startRecording(limit: TimeInterval) async throws {
        turn += 1
        let turn = turn
        try await session.activate(.record)
        guard turn == self.turn else { throw CancellationError() }
        let url = FileManager.default.temporaryDirectory.appending(path: "word-\(UUID().uuidString).m4a")
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 24_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000
        ])
        recorder.isMeteringEnabled = true
        guard recorder.record(forDuration: limit) else {
            try? FileManager.default.removeItem(at: url)
            throw Failure()
        }
        self.recorder = recorder
    }

    var isRecording: Bool { recorder?.isRecording ?? false }
    var recordedTime: TimeInterval { recorder?.currentTime ?? 0 }

    var level: Double {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        // Speech lies between -50 and 0 decibels.
        return min(1, max(0, Double(recorder.averagePower(forChannel: 0)) / 50 + 1))
    }

    func finishRecording() -> Data? {
        turn += 1
        guard let recorder else { return nil }
        self.recorder = nil
        recorder.stop()
        defer { try? FileManager.default.removeItem(at: recorder.url) }
        // A file that broke off, for example on a full device, must not replace a good recording.
        guard let data = try? Data(contentsOf: recorder.url), let sound = try? AVAudioPlayer(data: data), sound.duration > 0 else { return nil }
        return data
    }

    func startPlaying(_ data: Data) async throws {
        turn += 1
        let turn = turn
        let player = try AVAudioPlayer(data: data)
        try await session.activate(.playback)
        guard turn == self.turn else { throw CancellationError() }
        guard player.play() else { throw Failure() }
        self.player = player
    }

    func startSpeaking(_ speech: Speech, isUnasked: Bool) async throws {
        turn += 1
        let turn = turn
        guard let utterance = AVSpeechUtterance.of(speech) else { throw Failure() }
        try await session.activate(isUnasked ? .ambient : .playback)
        guard turn == self.turn else { throw CancellationError() }
        speaker.say(utterance)
    }

    var isPlaying: Bool { player?.isPlaying ?? speaker.isSpeaking }

    var playedShare: Double {
        guard let player, player.duration > 0 else { return 0 }
        return player.currentTime / player.duration
    }

    func stopPlaying() {
        turn += 1
        player?.stop()
        player = nil
        speaker.stop()
    }

    func release() async { await session.deactivate() }
}

/// The voice of the system.
@MainActor
private final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var spoken: AVSpeechUtterance?

    var isSpeaking: Bool { spoken != nil }

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func say(_ utterance: AVSpeechUtterance) {
        stop()
        spoken = utterance
        synthesizer.speak(utterance)
    }

    func stop() {
        guard spoken != nil else { return }
        spoken = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    private nonisolated func ended(_ utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if spoken.map(ObjectIdentifier.init) == id { spoken = nil }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { ended(utterance) }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { ended(utterance) }
}

#if DEBUG
/// Records and plays nothing, at the speed of the real thing.
@MainActor
final class PreviewWordSoundDevice: WordSoundDevice {
    var microphoneAccess: MicrophoneAccess
    /// What the learner answers to the question of the system.
    var answer = MicrophoneAccess.granted
    var playingTime: TimeInterval = 3
    private(set) var played: [Data] = []
    private(set) var spoken: [Speech] = []
    private(set) var unasked = 0
    private var recordingSince: Date?
    private var playingSince: Date?
    private var limit: TimeInterval = 0

    init(microphoneAccess: MicrophoneAccess = .granted) { self.microphoneAccess = microphoneAccess }

    func requestMicrophone() async { microphoneAccess = answer }

    func startRecording(limit: TimeInterval) async throws {
        self.limit = limit
        recordingSince = Date()
    }

    var isRecording: Bool { recordingSince.map { Date().timeIntervalSince($0) < limit } ?? false }
    var recordedTime: TimeInterval { isRecording ? recordingSince.map { Date().timeIntervalSince($0) } ?? 0 : 0 }
    var level: Double { 0.5 + 0.4 * sin(recordedTime * 7) }

    func finishRecording() -> Data? {
        defer { recordingSince = nil }
        return recordingSince.map { Data("recorded at \($0.timeIntervalSince1970)".utf8) }
    }

    func startPlaying(_ data: Data) async throws {
        played.append(data)
        playingSince = Date()
    }

    func startSpeaking(_ speech: Speech, isUnasked: Bool) async throws {
        spoken.append(speech)
        if isUnasked { unasked += 1 }
        playingSince = Date()
    }

    var isPlaying: Bool { playingSince.map { Date().timeIntervalSince($0) < playingTime } ?? false }
    var playedShare: Double { playingSince.map { min(1, Date().timeIntervalSince($0) / playingTime) } ?? 0 }
    func stopPlaying() { playingSince = nil }
    func release() async {}
}
#endif
