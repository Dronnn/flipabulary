import SwiftData
import XCTest
@testable import flipabulary

@MainActor
final class WordSoundTests: XCTestCase {
    private let device = PreviewWordSoundDevice()
    private lazy var sound = WordSoundService(device: device)
    private let owner = UUID()

    private func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    func testARecordingIsHandedOverWhenItIsStopped() async {
        var recorded: Data?
        let hasBegun = await sound.record(owner: owner) { recorded = $0 }
        XCTAssertTrue(hasBegun)
        XCTAssertTrue(sound.isRecording(owner))
        XCTAssertFalse(sound.isRecording(UUID()), "another word is not recording")
        await wait(0.5)
        XCTAssertFalse(sound.levels.isEmpty)
        sound.stop()
        XCTAssertNotNil(recorded)
        XCTAssertEqual(sound.activity, .idle)
    }

    func testASlipOfTheFingerKeepsTheOldRecording() async {
        var recorded: Data?
        _ = await sound.record(owner: owner) { recorded = $0 }
        sound.stop()
        XCTAssertNil(recorded)
    }

    func testACancelledRecordingIsGone() async {
        var recorded: Data?
        _ = await sound.record(owner: owner) { recorded = $0 }
        await wait(0.5)
        sound.cancelRecording(owner: UUID())
        XCTAssertTrue(sound.isRecording(owner), "another word cannot cancel it")
        sound.cancelRecording(owner: owner)
        XCTAssertNil(recorded)
        XCTAssertEqual(sound.activity, .idle)
    }

    func testTheNextSoundEndsTheOneBefore() async {
        let other = UUID()
        _ = await sound.play(Data([1]), owner: owner)
        _ = await sound.play(Data([2]), owner: other)
        XCTAssertFalse(sound.isPlaying(owner))
        XCTAssertTrue(sound.isPlaying(other))
        sound.stop(owner: owner)
        XCTAssertTrue(sound.isPlaying(other))
        XCTAssertEqual(device.played, [Data([1]), Data([2])])
    }

    func testPlayingEndsByItself() async {
        device.playingTime = 0.2
        _ = await sound.play(Data([1]), owner: owner)
        await wait(0.5)
        XCTAssertEqual(sound.activity, .idle)
        XCTAssertFalse(device.isPlaying)
    }

    func testStoppingWhatPlaysLeavesARecordingAlone() async {
        _ = await sound.record(owner: owner) { _ in }
        sound.stopPlaying()
        XCTAssertTrue(sound.isRecording(owner))
    }

    func testACardThatSpeaksByItselfDoesNotCutOffARecording() async {
        _ = await sound.record(owner: owner) { _ in }
        await sound.playUnasked(Data([1]), owner: UUID())
        XCTAssertTrue(sound.isRecording(owner))
        XCTAssertEqual(device.played, [])
        sound.stop()
        await sound.playUnasked(Data([1]), owner: UUID())
        XCTAssertEqual(device.played, [Data([1])])
    }

    func testTheAnswerOfTheSystemIsKnown() async {
        let device = PreviewWordSoundDevice(microphoneAccess: .notAsked)
        let sound = WordSoundService(device: device)
        XCTAssertEqual(sound.microphoneAccess, .notAsked)
        device.answer = .denied
        await sound.requestMicrophone()
        XCTAssertEqual(sound.microphoneAccess, .denied)
    }

    // MARK: The word

    func testTheRecordingIsSavedAndDeletedWithTheDraft() throws {
        let schema = FlipabularySchema.schema
        let services = AppServices(container: try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]), defaults: try XCTUnwrap(UserDefaults(suiteName: "WordSoundTests")))
        var draft = CardDraft()
        draft.word = "sunrise"
        draft.translation = "dawn"
        draft.stackID = try XCTUnwrap(services.library.defaultStack()).id
        draft.recording = Data([1, 2, 3])
        let card = try services.library.saveCard(draft: draft, existing: nil).get()
        XCTAssertEqual(card.recording, Data([1, 2, 3]))

        var opened = CardDraft(card: card)
        XCTAssertEqual(opened.recording, Data([1, 2, 3]))
        opened.recording = nil
        XCTAssertNotEqual(opened, CardDraft(card: card), "deleting it is a change that has to be saved")
        XCTAssertNil(try services.library.saveCard(draft: opened, existing: card).get().recording)
    }

    func testTwoWindowsKeepTheRecordingOfTheOther() {
        let opened = CardDraft()
        var saved = opened
        saved.recording = Data([1])
        var typed = opened
        typed.word = "sunrise"
        XCTAssertEqual(typed.rebased(from: opened, onto: saved).recording, Data([1]))
        typed.recording = Data([2])
        XCTAssertEqual(typed.rebased(from: opened, onto: saved).recording, Data([2]))
        XCTAssertEqual(saved.filled(from: typed).recording, Data([1]), "the saved word keeps its own")
        XCTAssertEqual(opened.filled(from: typed).recording, Data([2]))
    }

    func testADraftOfTheEarlierVersionIsStillRead() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(CardDraft())) as? [String: Any])
        object["recording"] = nil
        object["word"] = "sunrise"
        let draft = try JSONDecoder().decode(CardDraft.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(draft.word, "sunrise")
        XCTAssertNil(draft.recording)
    }
}
