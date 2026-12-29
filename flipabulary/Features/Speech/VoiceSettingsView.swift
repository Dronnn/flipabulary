import SwiftUI

struct VoiceSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var showsHelp = false
    @State private var choosesLanguage = false

    private var speech: Binding<SpeechSettings> {
        Binding { app.preferences.preferences.speech } set: {
            app.preferences.preferences.speech = $0
            app.haptics.selection()
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    TitledGroup(title: "Voice") {
                        ChoiceRow(
                            title: "Reads the words", choices: SpeechEngine.allCases, selection: speech.wrappedValue.engine,
                            name: { L10n.text($0.title) }, identifier: "voice.engine"
                        ) {
                            speech.wrappedValue.engine = $0
                            app.services.watch.wordsChanged()
                        }
                        if speech.wrappedValue.engine != .off {
                            SettingsDivider(inset: 16)
                            ChoiceRow(
                                title: "Speed", choices: SpeechPace.allCases, selection: speech.wrappedValue.pace,
                                name: { L10n.text($0.title) }, identifier: "voice.pace"
                            ) { speech.wrappedValue.pace = $0 }
                        }
                    }
                    note("Your own recording is always heard first. For a single word you can choose something else in its card.")
                }
                if speech.wrappedValue.engine != .off {
                    TitledGroup(title: "Voices") {
                        ForEach(app.learnedLanguages, id: \.self) { language in
                            SettingsRow(title: language.name(), value: voiceName(language)) { language.code.map { app.router.push(.voices($0)) } }
                                .accessibilityIdentifier("voice.language")
                            SettingsDivider(inset: 16)
                        }
                        SettingsRow(title: "Another language") { choosesLanguage = true }
                            .accessibilityIdentifier("voice.other")
                        SettingsDivider(inset: 16)
                        SettingsRow(title: "How to get better voices") { showsHelp = true }
                            .accessibilityIdentifier("voice.help")
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    TitledGroup(title: "Plays by itself") {
                        SettingsToggleRow(
                            title: "My recordings", detail: "Every time the word appears on a card.",
                            isOn: Binding { app.preferences.preferences.playsRecordings } set: {
                                app.preferences.preferences.playsRecordings = $0
                                app.haptics.selection()
                            },
                            accessibilityIdentifier: "settings.playsRecordings"
                        )
                        if speech.wrappedValue.engine != .off {
                            SettingsDivider(inset: 16)
                            SettingsToggleRow(
                                title: "Apple voice", detail: "On cards, and in games with sound. Quiet when the phone is in silent mode.",
                                isOn: speech.playsUnasked, accessibilityIdentifier: "voice.playsUnasked"
                            )
                        }
                    }
                    note("Hold the speaker on a card to hear the word slowly.")
                }
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsHelp) { VoiceDownloadHelp() }
        .sheet(isPresented: $choosesLanguage) {
            TopicLanguagePicker(title: "Voice for which language?", chosen: nil, onlyListed: true) { language in
                language.code.map { app.router.push(.voices($0)) }
            }
            .environment(app)
        }
    }

    private func voiceName(_ language: TopicLanguage) -> String {
        guard let code = language.code, app.voice.canSpeak(code) else { return L10n.text("No voice") }
        guard app.voice.chosenVoice(for: code) != nil, let voice = app.voice.voice(for: code) else { return L10n.text("Automatic") }
        return voice.name
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(AppFont.caption()).foregroundStyle(AppColor.textSecondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
    }
}

extension SpeechEngine {
    var title: String {
        switch self {
        case .apple: "Apple voice"
        case .off: "Nobody"
        }
    }
}

extension SpeechPace {
    var title: String {
        switch self {
        case .slow: "Slow"
        case .normal: "Normal"
        case .fast: "Fast"
        }
    }
}

/// The voices of one language. A tap on the name chooses, the speaker only lets hear.
struct LanguageVoicesView: View {
    @Environment(AppEnvironment.self) private var app
    let code: String
    /// One place for each voice, so that the right button shows that it speaks.
    @State private var owners: [String: UUID] = [:]

    private var language: TopicLanguage { TopicLanguage(code: code) }

    var body: some View {
        let voices = app.voice.voices(for: code)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if voices.isEmpty, app.voice.voices != nil {
                    Text("Your phone has no voice for this language yet.").font(AppFont.body()).foregroundStyle(AppColor.textSecondary)
                } else {
                    Text("Tap a name to choose the voice, the speaker to hear it.").font(AppFont.body()).foregroundStyle(AppColor.textSecondary)
                    GroupedSurface {
                        row(nil, name: L10n.text("Automatic"), detail: L10n.text("The best voice on this phone"))
                    }
                    ForEach(regions(of: voices), id: \.name) { region in
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: region.name)
                            GroupedSurface {
                                ForEach(Array(region.voices.enumerated()), id: \.element.id) { index, voice in
                                    if index > 0 { SettingsDivider(inset: 52) }
                                    row(voice, name: voice.name, detail: L10n.text(voice.quality.title))
                                }
                            }
                        }
                    }
                }
                help
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle(Text(verbatim: language.name()))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { app.sound.stopPlaying() }
    }

    @State private var showsHelp = false

    private var help: some View {
        GroupedSurface { SettingsRow(title: "How to get better voices") { showsHelp = true } }
            .sheet(isPresented: $showsHelp) { VoiceDownloadHelp(language: app.voice.canSpeak(code) ? nil : language) }
    }

    private func regions(of voices: [SpeechVoice]) -> [(name: String, voices: [SpeechVoice])] {
        let locale = L10n.locale
        return Dictionary(grouping: voices) { $0.region.flatMap { locale.localizedString(forRegionCode: $0) } ?? language.name() }
            .map { (name: $0.key, voices: $0.value.sorted { ($1.quality, $0.name) < ($0.quality, $1.name) }) }
            .sorted { $0.name.compare($1.name, locale: locale) == .orderedAscending }
    }

    private func row(_ voice: SpeechVoice?, name: String, detail: String) -> some View {
        let isChosen = app.voice.chosenVoice(for: code) == voice?.id
        return HStack(spacing: 8) {
            Button {
                app.haptics.selection()
                app.voice.choose(voice, for: code)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(AppColor.accentStrong).opacity(isChosen ? 1 : 0).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name).font(AppFont.font(16, isChosen ? .bold : .medium)).foregroundStyle(AppColor.textPrimary)
                        Text(verbatim: detail).font(AppFont.caption()).foregroundStyle(AppColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 60)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            .accessibilityIdentifier("voice.row")
            if let heard = voice ?? app.voice.voice(for: code) {
                let owner = owners[voice?.id ?? ""]
                PlaySoundButton(share: owner.map(app.sound.isPlaying) == true ? 0 : nil, label: L10n.format("Listen to %@", name)) {
                    let id = owner ?? UUID()
                    owners[voice?.id ?? ""] = id
                    Task { await app.voice.sample(heard, id: id) }
                }
                .accessibilityIdentifier("voice.listen")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
    }
}

extension SpeechVoice.Quality {
    var title: String {
        switch self {
        case .plain: "Standard"
        case .enhanced: "Enhanced"
        case .premium: "Premium"
        }
    }
}
