import AVFoundation
import UIKit
import XCTest
@testable import flipabulary

/// What comes between a learner and the recording: calls, headphones, the limit, a slow or missing microphone.
@MainActor
final class WordSoundFlowTests: XCTestCase {
    private final class Device: WordSoundDevice {
        struct Refused: Error {}

        var microphoneAccess = MicrophoneAccess.granted
        var refuses = false
        /// A file that broke off cannot be read.
        var breaksOff = false
        /// How long the learner has been speaking.
        var spoken: TimeInterval = 0
        private(set) var limit: TimeInterval = 0
        private var hasRecorder = false
        var level = 0.5
        var isPlaying = false
        var playedShare = 0.0
        private(set) var played: [Data] = []
        func startSpeaking(_ speech: Speech, isUnasked: Bool) async throws { isPlaying = true }
        private(set) var releases = 0
        /// The audio system answers when the test says so.
        var isSlow = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        var waitingCount: Int { waiting.count }
        /// As in the real one: what was called off meanwhile does not begin.
        private var turn = 0

        func answer(_ index: Int = 0) { waiting.remove(at: index).resume() }

        private func begin() async throws {
            turn += 1
            let turn = turn
            if isSlow { await withCheckedContinuation { waiting.append($0) } }
            guard turn == self.turn else { throw CancellationError() }
            if refuses { throw Refused() }
        }

        func requestMicrophone() async {}
        func startRecording(limit: TimeInterval) async throws {
            try await begin()
            self.limit = limit
            spoken = 0
            hasRecorder = true
        }
        /// The recorder ends by itself at the limit and is at the beginning then.
        var isRecording: Bool { hasRecorder && spoken < limit }
        var recordedTime: TimeInterval { isRecording ? spoken : 0 }
        func finishRecording() -> Data? {
            turn += 1
            defer { hasRecorder = false }
            return hasRecorder && !breaksOff ? Data("sound".utf8) : nil
        }
        func startPlaying(_ data: Data) async throws {
            try await begin()
            played.append(data)
            isPlaying = true
        }
        func stopPlaying() {
            turn += 1
            isPlaying = false
        }
        func release() async { releases += 1 }
    }

    private struct TimedOut: Error {}

    private let device = Device()
    private lazy var sound = WordSoundService(device: device)
    private let owner = UUID()
    private var recorded: [Data] = []

    private func record() async -> Bool { await sound.record(owner: owner) { self.recorded.append($0) } }

    private func eventually(_ message: String, line: UInt = #line, _ condition: () -> Bool) async throws {
        let end = Date().addingTimeInterval(8)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        guard !condition() else { return }
        XCTFail(message, line: line)
        throw TimedOut()
    }

    private func interrupt(_ type: AVAudioSession.InterruptionType) {
        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification, object: nil, userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue]
        )
    }

    private func changeRoute(_ reason: AVAudioSession.RouteChangeReason) {
        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [AVAudioSessionRouteChangeReasonKey: reason.rawValue]
        )
    }

    func testACallKeepsWhatWasSaidSoFar() async throws {
        _ = await record()
        device.spoken = 2
        interrupt(.ended)
        XCTAssertTrue(sound.isRecording(owner), "the end of a call stops nothing")
        interrupt(.began)
        try await eventually("the recording ends") { sound.activity == .idle }
        XCTAssertEqual(recorded.count, 1)
        XCTAssertFalse(device.isRecording)
    }

    func testLeavingTheAppKeepsTheRecording() async throws {
        _ = await record()
        device.spoken = 2
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        try await eventually("the microphone is off") { !device.isRecording }
        XCTAssertEqual(recorded.count, 1)
    }

    func testTheRecordingEndsByItselfAfterTenSecondsAndIsKept() async throws {
        _ = await record()
        XCTAssertEqual(device.limit, 10)
        device.spoken = 9.99
        try await eventually("the clock runs") { sound.recordedTime == 9.99 }
        XCTAssertEqual(sound.levels.count, WordSoundService.barCount, "the wave is full, not longer")
        device.spoken = 10
        try await eventually("the recording ends by itself") { sound.activity == .idle }
        XCTAssertEqual(recorded.count, 1)
    }

    func testABrokenNewRecordingLeavesTheOldOneInTheWord() async throws {
        let harness = try TestHarness()
        defer { harness.finish() }
        var draft = CardDraft()
        draft.word = "sunrise"
        draft.translation = "dawn"
        draft.stackID = harness.makeStack().id
        draft.recording = Data("old".utf8)
        try harness.save()
        let card = try harness.library.saveCard(draft: draft, existing: nil).get()

        var opened = CardDraft(card: card)
        device.breaksOff = true
        _ = await sound.record(owner: owner) { opened.recording = $0 }
        device.spoken = 2
        sound.stop()
        XCTAssertEqual(sound.activity, .idle)
        opened.translation = "daybreak"
        let saved = try harness.library.saveCard(draft: opened, existing: card).get()
        XCTAssertEqual(CardDraft(card: saved).recording, Data("old".utf8))
        XCTAssertEqual(saved.translation, "daybreak")

        device.breaksOff = false
        _ = await sound.record(owner: owner) { opened.recording = $0 }
        device.spoken = 2
        sound.stop()
        XCTAssertEqual(opened.recording, Data("sound".utf8), "the next try replaces it")
    }

    func testPulledOutHeadphonesSilenceTheWord() async throws {
        _ = await sound.play(Data([1]), owner: owner)
        changeRoute(.newDeviceAvailable)
        XCTAssertTrue(sound.isPlaying(owner), "other headphones may go on")
        changeRoute(.oldDeviceUnavailable)
        try await eventually("silence") { !device.isPlaying }
        XCTAssertEqual(sound.activity, .idle)
    }

    func testPlayingAnotherWordFinishesTheRecordingFirst() async throws {
        _ = await record()
        device.spoken = 2
        let other = UUID()
        let plays = await sound.play(Data([1]), owner: other)
        XCTAssertTrue(plays)
        XCTAssertEqual(recorded.count, 1, "what was said is not lost")
        XCTAssertFalse(device.isRecording)
        XCTAssertTrue(sound.isPlaying(other))
    }

    func testARefusedMicrophoneOrSpeakerIsToldAndTheNextTryWorks() async throws {
        device.refuses = true
        let hasBegun = await record()
        XCTAssertFalse(hasBegun)
        XCTAssertEqual(sound.activity, .idle)
        let plays = await sound.play(Data([1]), owner: owner)
        XCTAssertFalse(plays)
        XCTAssertEqual(sound.activity, .idle)

        device.refuses = false
        let second = await record()
        XCTAssertTrue(second)
        XCTAssertTrue(sound.isRecording(owner))
        XCTAssertTrue(recorded.isEmpty)
    }

    func testStoppedBeforeTheMicrophoneIsReadyRecordsNothing() async throws {
        device.isSlow = true
        let start = Task { await record() }
        try await eventually("the audio system is asked") { device.waitingCount == 1 }
        sound.stop()
        device.answer()
        let isFine = await start.value
        XCTAssertTrue(isFine, "no error for what the learner stopped")
        XCTAssertFalse(device.isRecording, "the microphone does not stay on")
        XCTAssertEqual(sound.activity, .idle)
        XCTAssertTrue(recorded.isEmpty)
    }

    func testALateAnswerForTheOldWordDoesNotStopTheNewOne() async throws {
        device.isSlow = true
        let first = Task { await sound.play(Data([1]), owner: owner) }
        try await eventually("the first word is asked for") { device.waitingCount == 1 }
        let other = UUID()
        let second = Task { await sound.play(Data([2]), owner: other) }
        try await eventually("the second word is asked for") { device.waitingCount == 2 }
        device.answer(1)
        _ = await second.value
        device.answer()
        let isFine = await first.value
        XCTAssertTrue(isFine, "no error for a word that was passed over")
        XCTAssertTrue(sound.isPlaying(other))
        XCTAssertTrue(device.isPlaying)
        XCTAssertEqual(device.played, [Data([2])], "the old word is never heard")
    }

    func testTheMusicOfOtherAppsReturnsOnceAfterTheLastWord() async throws {
        _ = await sound.play(Data([1]), owner: owner)
        sound.stop()
        let first = try XCTUnwrap(sound.releasing)
        _ = await sound.play(Data([2]), owner: owner)
        await first.value
        XCTAssertEqual(device.releases, 0, "not between two words")
        XCTAssertTrue(device.isPlaying)
        sound.stop()
        await sound.releasing?.value
        XCTAssertEqual(device.releases, 1)
    }
}
