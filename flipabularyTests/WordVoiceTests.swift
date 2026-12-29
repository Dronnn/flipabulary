import AVFoundation
import XCTest
@testable import flipabulary

/// What is heard for a word, and that nothing begins to talk by itself.
@MainActor
final class WordVoiceTests: XCTestCase {
    private var defaults: UserDefaults!
    private var preferences: PreferencesStore!
    private var device: PreviewWordSoundDevice!
    private var sound: WordSoundService!
    private let recording = Data([1, 2, 3])

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "WordVoiceTests")
        defaults.removePersistentDomain(forName: "WordVoiceTests")
        preferences = PreferencesStore(defaults: defaults)
        device = PreviewWordSoundDevice()
        sound = WordSoundService(device: device)
    }

    nonisolated private static let voices = [
        SpeechVoice(id: "samantha", name: "Samantha", languageCode: "en-US"),
        SpeechVoice(id: "daniel", name: "Daniel", languageCode: "en-GB"),
        SpeechVoice(id: "serena", name: "Serena", languageCode: "en-GB", quality: .premium),
        SpeechVoice(id: "anna", name: "Anna", languageCode: "de-DE"),
        SpeechVoice(id: "luciana", name: "Luciana", languageCode: "pt-BR"),
        SpeechVoice(id: "nora", name: "Nora", languageCode: "nb-NO"),
        SpeechVoice(id: "tingting", name: "Tingting", languageCode: "zh-CN"),
        SpeechVoice(id: "meijia", name: "Meijia", languageCode: "zh-TW"),
        SpeechVoice(id: "sinji", name: "Sinji", languageCode: "zh-HK"),
    ]

    private func voice() async -> WordVoice {
        let voice = WordVoice(preferences: preferences, sound: sound) { Self.voices }
        while voice.voices == nil { await Task.yield() }
        return voice
    }

    private func word(_ text: String = "luggage", _ language: String? = "en", recording: Data? = nil, choice: WordVoiceChoice? = nil) -> HeardWord {
        HeardWord(id: UUID(), word: text, stackID: nil, languageCode: language, recording: recording, choice: choice)
    }

    func testTheOwnRecordingComesFirstUnlessSomethingElseIsChosen() async {
        let voice = await voice()
        XCTAssertEqual(voice.source(of: word(recording: recording)), .recording(recording))
        XCTAssertEqual(voice.source(of: word()), .speech("en"))
        XCTAssertEqual(voice.source(of: word(recording: recording, choice: .apple)), .speech("en"))
        XCTAssertEqual(voice.source(of: word(recording: recording, choice: .silent)), .silent)
        XCTAssertEqual(voice.source(of: word(choice: .recording)), .speech("en"), "the recording is gone: as usual")
        XCTAssertEqual(voice.source(of: word("luggage", nil)), .needsLanguage)
        XCTAssertEqual(voice.source(of: word("farangur", "is")), .noVoice("is"))
        XCTAssertEqual(voice.source(of: word("🐈")), .nothing)
        preferences.preferences.speech.engine = .off
        XCTAssertEqual(voice.source(of: word()), .nothing)
        XCTAssertEqual(voice.source(of: word(recording: recording)), .recording(recording))
        XCTAssertEqual(voice.source(of: word(choice: .apple)), .speech("en"), "chosen for this word alone")
    }

    func testATapSpeaksAndASecondTapStops() async {
        let voice = await voice(), word = word("the suitcase (travel)")
        let problem = await voice.toggle(word)
        XCTAssertNil(problem)
        XCTAssertEqual(device.spoken, [Speech(text: "the suitcase", languageCode: "en", voiceID: "serena")])
        XCTAssertTrue(voice.isHeard(word.id))
        _ = await voice.toggle(word)
        XCTAssertFalse(voice.isHeard(word.id))
        XCTAssertEqual(device.spoken.count, 1)
        _ = await voice.toggle(word, slowly: true)
        XCTAssertEqual(device.spoken.last?.pace, .slow)
        _ = await voice.toggle(word, slowly: true)
        XCTAssertEqual(device.spoken.count, 3, "held once more: once more from the beginning")
    }

    func testOnlyTheNewestWordIsHeard() async {
        let voice = await voice(), first = word("ladder"), second = word("luggage")
        async let slow = voice.toggle(first, after: .milliseconds(60))
        try? await Task.sleep(for: .milliseconds(10))
        _ = await voice.toggle(second)
        _ = await slow
        XCTAssertEqual(device.spoken.map(\.text), ["luggage"])
        XCTAssertTrue(voice.isHeard(second.id))
        // The learner speaks: nothing comes between.
        _ = await sound.record(owner: first.id) { _ in }
        _ = await voice.toggle(second)
        XCTAssertTrue(sound.isRecording(first.id))
        XCTAssertEqual(device.spoken.count, 1)
    }

    func testWhatIsMissingIsHandedBack() async {
        let voice = await voice(), unknown = word("Gift", nil)
        var problem = await voice.toggle(unknown)
        XCTAssertEqual(problem, .language(unknown))
        problem = await voice.toggle(word("farangur", "is"))
        XCTAssertEqual(problem, .noVoice(TopicLanguage(code: "is")))
        XCTAssertTrue(device.spoken.isEmpty)
    }

    func testNothingTalksByItselfUntilItIsSwitchedOn() async {
        let voice = await voice()
        await voice.playUnasked(word(), recordings: true)
        XCTAssertTrue(device.spoken.isEmpty)
        await voice.playUnasked(word(recording: recording), recordings: false)
        XCTAssertTrue(device.played.isEmpty)
        await voice.playUnasked(word(recording: recording), recordings: true)
        XCTAssertEqual(device.played, [recording])
        preferences.preferences.speech.playsUnasked = true
        await voice.playUnasked(word(), recordings: false)
        XCTAssertEqual(device.spoken.count, 1)
        XCTAssertEqual(device.unasked, 1)
        await voice.playUnasked(word("Gift", nil), recordings: true)
        await voice.playUnasked(word(choice: .silent), recordings: true)
        XCTAssertEqual(device.spoken.count, 1)
    }

    func testARecordingInAnotherWindowIsNotCutOff() async {
        let voice = await voice(), other = UUID()
        preferences.preferences.speech.playsUnasked = true
        _ = await sound.record(owner: other) { _ in }
        await voice.playUnasked(word(), recordings: true)
        XCTAssertTrue(sound.isRecording(other))
        XCTAssertTrue(device.spoken.isEmpty)
    }

    func testVoicesOfALanguage() async {
        let voice = await voice()
        XCTAssertEqual(voice.voices(for: "en").count, 3)
        XCTAssertEqual(voice.voice(for: "en-US")?.id, "serena", "the better voice wins")
        XCTAssertEqual(voice.voices(for: "pt-PT").map(\.id), ["luciana"])
        XCTAssertEqual(voice.voices(for: "no").map(\.id), ["nora"])
        XCTAssertEqual(voice.voices(for: "zh-Hans").map(\.id), ["tingting"])
        XCTAssertEqual(voice.voices(for: "zh-Hant").map(\.id), ["meijia"], "Cantonese is another language")
        let plain = Self.voices.filter { $0.quality == .plain }
        XCTAssertEqual(SpeechVoice.best(of: plain, for: "en", regions: ["GB"])?.id, "daniel")
        XCTAssertEqual(SpeechVoice.best(of: plain, for: "en", regions: ["RU"])?.id, "samantha")
        voice.choose(Self.voices[1], for: "en-GB")
        XCTAssertEqual(voice.voice(for: "en")?.id, "daniel")
        preferences.preferences.speech.voices["en"] = "deleted"
        XCTAssertEqual(voice.voice(for: "en")?.id, "serena")
        XCTAssertEqual(voice.chosenVoice(for: "en"), "deleted", "it can come back")
    }

    func testWhatIsSaid() {
        XCTAssertEqual(Speech.text(of: "to look up (sth)"), "to look up")
        XCTAssertEqual(Speech.text(of: "(sich) freuen"), "freuen")
        XCTAssertEqual(Speech.text(of: "(word)"), "(word)")
        XCTAssertEqual(Speech.text(of: "big/large"), "big, large")
        XCTAssertNil(Speech.text(of: " - "))
        XCTAssertNil(Speech.text(of: ""))
    }

    func testChoicesOutliveTheStartAndTheirWordsOnlyWhenTheLibraryIsRead() throws {
        let word = UUID(), gone = UUID(), copy = UUID()
        preferences.preferences.speech.words = [word: .apple, gone: .silent]
        preferences.preferences.speech.copyVoice(from: word, to: copy)
        let again = PreferencesStore(defaults: defaults)
        XCTAssertEqual(again.preferences.speech.words, [word: .apple, gone: .silent, copy: .apple])
        again.forgetVoices(except: nil)
        XCTAssertEqual(again.preferences.speech.words.count, 3, "the library could not be read")
        again.forgetVoices(except: [word, copy])
        XCTAssertEqual(again.preferences.speech.words, [word: .apple, copy: .apple])
        again.forgetVoices(except: [])
        XCTAssertEqual(again.preferences.speech.words, [:], "the last word was deleted")
    }

    func testAnUnknownEngineOrChoiceLeavesTheRest() throws {
        let known = UUID(), unknown = UUID()
        let json = #"{"engine":"robot","pace":"fast","words":["\#(known.uuidString)","silent","\#(unknown.uuidString)","robot"],"voices":{"en":"daniel"}}"#
        let speech = try JSONDecoder().decode(SpeechSettings.self, from: Data(json.utf8))
        XCTAssertEqual(speech.engine, .apple)
        XCTAssertEqual(speech.pace, .fast)
        XCTAssertEqual(speech.words, [known: .silent])
        XCTAssertEqual(speech.voices, ["en": "daniel"])
        // Preferences of the version before know nothing of a voice.
        let old = try JSONDecoder().decode(AppPreferences.self, from: Data(#"{"playsRecordings":true}"#.utf8))
        XCTAssertEqual(old.speech, SpeechSettings())
        XCTAssertTrue(old.playsRecordings)
    }

    func testTheLanguageOfWords() {
        XCTAssertEqual(WordVoice.likelyLanguage(of: ["der Bahnhof", "die Straße", "das Frühstück", "der Schlüssel"])?.code, "de")
        XCTAssertNil(WordVoice.likelyLanguage(of: []))
    }

    func testASampleOfAVoiceDoesNotCutOffARecordingInAnotherWindow() async {
        let voice = await voice(), other = UUID()
        _ = await sound.record(owner: other) { _ in }
        await voice.sample(Self.voices[0], id: UUID())
        XCTAssertTrue(sound.isRecording(other))
        XCTAssertTrue(device.spoken.isEmpty)
    }

    /// Asked for while a window closes: a call or pulled out headphones in between, and the word is not heard after it.
    func testAnInterruptionCallsOffTheWordThatIsStillToCome() async {
        let voice = await voice(), word = word()
        async let asked = voice.toggle(word, after: .milliseconds(80))
        try? await Task.sleep(for: .milliseconds(20))
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
        ])
        _ = await asked
        XCTAssertTrue(device.spoken.isEmpty)
        _ = await voice.toggle(word)
        XCTAssertEqual(device.spoken.count, 1)
    }
}
