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
        var isRecording = false
        var recordedTime: TimeInterval = 0
        var level = 0.5
        var isPlaying = false
        var playedShare = 0.0
        var played: [Data] = []
        var releases = 0
        /// The audio system answers when the test says so.
        var isSlow = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        var waitingCount: Int { waiting.count }

        func answer(_ index: Int = 0) { waiting.remove(at: index).resume() }

        private func begin() async throws {
            if isSlow { await withCheckedContinuation { waiting.append($0) } }
            if refuses { throw Refused() }
        }

        func requestMicrophone() async {}
        func startRecording(limit: TimeInterval) async throws {
            try await begin()
            isRecording = true
        }
        func finishRecording() -> Data? {
            defer { isRecording = false; recordedTime = 0 }
            return Data("sound".utf8)
        }
        func startPlaying(_ data: Data) async throws {
            try await begin()
            played.append(data)
            isPlaying = true
        }
        func stopPlaying() { isPlaying = false }
        func release() async { releases += 1 }
    }

    private let device = Device()
    private lazy var sound = WordSoundService(device: device)
    private let owner = UUID()
    private var recorded: [Data] = []

    private func record() async -> Bool { await sound.record(owner: owner) { self.recorded.append($0) } }

    private func eventually(_ message: String, line: UInt = #line, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(8)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), message, line: line)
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

    func testACallKeepsWhatWasSaidSoFar() async {
        _ = await record()
        device.recordedTime = 2
        interrupt(.ended)
        XCTAssertTrue(sound.isRecording(owner), "the end of a call stops nothing")
        interrupt(.began)
        await eventually("the recording ends") { sound.activity == .idle }
        XCTAssertEqual(recorded.count, 1)
        XCTAssertFalse(device.isRecording)
    }

    func testLeavingTheAppKeepsTheRecording() async {
        _ = await record()
        device.recordedTime = 2
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        await eventually("the microphone is off") { !device.isRecording }
        XCTAssertEqual(recorded.count, 1)
    }

    /// The recorder stops by itself and then says that it is at the beginning.
    func testTheLimitEndsTheRecordingAndKeepsIt() async {
        _ = await record()
        device.recordedTime = WordSoundService.limit
        await eventually("the clock reaches the limit") { sound.recordedTime == WordSoundService.limit }
        XCTAssertEqual(sound.levels.count, WordSoundService.barCount, "the wave is full, not longer")
        device.isRecording = false
        device.recordedTime = 0
        await eventually("the recording ends by itself") { sound.activity == .idle }
        XCTAssertEqual(recorded.count, 1)
    }

    func testPulledOutHeadphonesSilenceTheWord() async {
        _ = await sound.play(Data([1]), owner: owner)
        changeRoute(.newDeviceAvailable)
        XCTAssertTrue(sound.isPlaying(owner), "other headphones may go on")
        changeRoute(.oldDeviceUnavailable)
        await eventually("silence") { !device.isPlaying }
        XCTAssertEqual(sound.activity, .idle)
    }

    func testPlayingAnotherWordFinishesTheRecordingFirst() async {
        _ = await record()
        device.recordedTime = 2
        let other = UUID()
        let plays = await sound.play(Data([1]), owner: other)
        XCTAssertTrue(plays)
        XCTAssertEqual(recorded.count, 1, "what was said is not lost")
        XCTAssertFalse(device.isRecording)
        XCTAssertTrue(sound.isPlaying(other))
    }

    func testARefusedMicrophoneOrSpeakerIsToldAndTheNextTryWorks() async {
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

    func testStoppedBeforeTheMicrophoneIsReadyRecordsNothing() async {
        device.isSlow = true
        let start = Task { await record() }
        await eventually("the audio system is asked") { device.waitingCount == 1 }
        sound.stop()
        device.answer()
        let isFine = await start.value
        XCTAssertTrue(isFine, "no error for what the learner stopped")
        XCTAssertFalse(device.isRecording, "the microphone does not stay on")
        XCTAssertEqual(sound.activity, .idle)
        XCTAssertTrue(recorded.isEmpty)
    }

    func testALateAnswerForTheOldWordDoesNotStopTheNewOne() async {
        device.isSlow = true
        let first = Task { await sound.play(Data([1]), owner: owner) }
        await eventually("the first word is asked for") { device.waitingCount == 1 }
        let other = UUID()
        let second = Task { await sound.play(Data([2]), owner: other) }
        await eventually("the second word is asked for") { device.waitingCount == 2 }
        device.answer(1)
        _ = await second.value
        device.answer()
        _ = await first.value
        XCTAssertTrue(sound.isPlaying(other))
        XCTAssertTrue(device.isPlaying)
    }

    func testTheMusicOfOtherAppsReturnsOnceAfterTheLastWord() async {
        _ = await sound.play(Data([1]), owner: owner)
        sound.stop()
        _ = await sound.play(Data([2]), owner: owner)
        sound.stop()
        await eventually("the music goes on") { device.releases > 0 }
        XCTAssertEqual(device.releases, 1, "not between two words")
    }
}
