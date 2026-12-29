import SwiftUI

/// The round button for a sound: the same size in the word and on the card.
struct RoundSoundIcon: View {
    let systemImage: String
    var fill = AppColor.accentSoft
    var tint = AppColor.accentInk

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17))
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background(fill, in: Circle())
            .contentShape(Circle())
    }
}

/// On a card: plays the learner's recording of the word or lets the phone read it. A ring shows how far a recording is.
struct CardSoundButton: View {
    @Environment(AppEnvironment.self) private var app
    let word: HeardWord
    @Binding var problem: SpeechProblem?

    /// The learner's own voice has one speed.
    private var isRecording: Bool { if case .recording = app.voice.source(of: word) { true } else { false } }

    var body: some View {
        PlaySoundButton(
            share: app.sound.isPlaying(word.id) ? app.sound.playedShare : nil,
            hold: isRecording ? nil : { app.toggleVoice(word, slowly: true, problem: $problem) }
        ) {
            app.toggleVoice(word, problem: $problem)
        }
        .accessibilityIdentifier("card.listen")
    }
}

struct PlaySoundButton: View {
    /// How much was heard; nil when nothing plays.
    let share: Double?
    var label = L10n.text("Listen")
    /// The same once more, slowly.
    var hold: (() -> Void)?
    let action: () -> Void

    var body: some View {
        if let hold {
            button
                .highPriorityGesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in hold() })
                .accessibilityAction(named: "Listen slowly", hold)
        } else {
            button
        }
    }

    private var button: some View {
        Button(action: action) {
            RoundSoundIcon(systemImage: share == nil ? "speaker.wave.2.fill" : "stop.fill")
                .overlay {
                    if let share {
                        Circle()
                            .trim(from: 0, to: share)
                            .stroke(AppColor.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 49.5, height: 49.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(share == nil ? Text(verbatim: label) : Text("Stop"))
    }
}

/// How loud the recording was so far, one bar for every part of the ten seconds.
struct SoundWave: View {
    let levels: [Double]

    var body: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(WordSoundService.barCount)
            for index in 0..<WordSoundService.barCount {
                let level = levels.indices.contains(index) ? levels[index] : nil
                let height = level.map { max(4, $0 * size.height) } ?? 3
                let bar = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: 3, height: height)
                context.fill(
                    Path(roundedRect: bar, cornerRadius: 1.5),
                    with: .color(level == nil ? AppColor.divider : AppColor.accent)
                )
            }
        }
        .frame(maxWidth: 216)
        .frame(height: 24)
        .accessibilityHidden(true)
    }
}

/// In the word: record, listen, record again, delete. The buttons lie at the end of the line of the word.
struct WordSoundButtons: View {
    @Environment(AppEnvironment.self) private var app
    @Binding var recording: Data?
    let owner: UUID
    @Binding var asksForMicrophone: Bool
    /// "Record again" without the permission: the way to the settings is shown.
    @Binding var needsMicrophone: Bool
    /// The word as it is written now, when the phone may read it too.
    var word: HeardWord?
    var problem: Binding<SpeechProblem?> = .constant(nil)

    /// The phone reads: without a recording, or because the learner has chosen that.
    private var isRead: Bool {
        guard let word else { return false }
        switch app.voice.source(of: word) {
        // Without a voice for the language the button says how to get one.
        case .speech, .needsLanguage, .noVoice: return true
        case .recording, .silent, .nothing: return false
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            if app.sound.isRecording(owner) {
                button("stop.fill", "Stop recording", id: "card.sound.stop", fill: AppColor.danger, tint: AppColor.surface) {
                    app.haptics.selection()
                    app.sound.stop()
                }
            } else if let recording {
                Menu {
                    Button("Record again", systemImage: "mic", action: record)
                    Button("Delete recording", systemImage: "trash", role: .destructive) {
                        app.sound.stop(owner: owner)
                        self.recording = nil
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Recording options")
                .accessibilityIdentifier("card.sound.menu")
                let isPlaying = app.sound.isPlaying(owner)
                if !isRead {
                    button(isPlaying ? "stop.fill" : "play.fill", isPlaying ? "Stop" : "Play recording", id: "card.sound.play") {
                        app.toggleSound(recording, owner: owner)
                    }
                }
            } else if app.sound.microphoneAccess == .denied {
                button("mic.slash.fill", "No microphone access", id: "card.sound.denied", fill: AppColor.divider, tint: AppColor.textMuted) {
                    app.openSystemSettings()
                }
                .accessibilityHint("Open Settings")
            } else {
                button("mic.fill", "Record the word", id: "card.sound.record", action: record)
            }
            if isRead, let word, !app.sound.isRecording(owner) {
                CardSoundButton(word: word, problem: problem)
            }
        }
    }

    private func button(
        _ image: String, _ label: String, id: String,
        fill: Color = AppColor.accentSoft, tint: Color = AppColor.accentInk,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { RoundSoundIcon(systemImage: image, fill: fill, tint: tint) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey(label)))
            .accessibilityIdentifier(id)
    }

    private func record() {
        app.sound.refreshMicrophoneAccess()
        switch app.sound.microphoneAccess {
        case .notAsked:
            asksForMicrophone = true
        case .denied:
            needsMicrophone = true
        case .granted:
            app.haptics.selection()
            Task {
                // What was recorded before stays until this one is finished.
                let hasBegun = await app.sound.record(owner: owner) { recording = $0 }
                if !hasBegun { app.router.showToast("Recording didn't start. Please try again.") }
            }
        }
    }
}

/// Under the word: what is heard for it, and the choice.
struct WordVoiceRow: View {
    @Environment(AppEnvironment.self) private var app
    let word: HeardWord
    @Binding var choice: WordVoiceChoice?

    var body: some View {
        Menu {
            option(nil, "As in Settings")
            if word.recording != nil { option(.recording, "My recording") }
            option(.apple, "Apple voice")
            option(.silent, "No sound")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isSilent ? "speaker.slash" : "speaker.wave.2").font(.system(size: 13)).accessibilityHidden(true)
                Text(verbatim: text).multilineTextAlignment(.leading)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .font(AppFont.font(13, .medium))
            .foregroundStyle(AppColor.accentInk)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Voice of the word")
        .accessibilityValue(Text(verbatim: text))
        .accessibilityIdentifier("card.voice")
        .padding(.horizontal, 16)
    }

    private func option(_ value: WordVoiceChoice?, _ title: LocalizedStringKey) -> some View {
        Button {
            app.sound.stop(owner: word.id)
            choice = value
        } label: {
            if choice == value { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    private var isSilent: Bool {
        switch app.voice.source(of: word) {
        case .silent, .nothing, .noVoice: true
        case .recording, .speech, .needsLanguage: false
        }
    }

    private var text: String {
        switch app.voice.source(of: word) {
        case .recording: L10n.text("My recording")
        case .speech(let code): L10n.text("Apple voice") + " · " + TopicLanguage(code: code).nameInLine()
        case .needsLanguage: L10n.text("Apple voice") + " · " + L10n.text("asks for the language first")
        case .noVoice(let code): L10n.format("No voice for this language: %@", TopicLanguage(code: code).nameInLine())
        case .silent, .nothing: L10n.text("No sound")
        }
    }
}

/// Under the word: the running recording, or that the microphone is not allowed.
struct WordSoundStatus: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let hasRecording: Bool
    let owner: UUID
    let needsMicrophone: Bool

    var body: some View {
        Group {
            if app.sound.isRecording(owner) {
                HStack(spacing: 11) {
                    Circle().fill(AppColor.danger).frame(width: 8, height: 8)
                    SoundWave(levels: app.sound.levels)
                    Spacer(minLength: 0)
                    Text(verbatim: time(app.sound.recordedTime) + " / " + time(WordSoundService.limit))
                        .font(AppFont.font(13, .medium))
                        .foregroundStyle(AppColor.textSecondary)
                        .monospacedDigit()
                        .fixedSize()
                        .accessibilityIdentifier("card.sound.time")
                }
            } else if app.sound.microphoneAccess == .denied, !hasRecording || needsMicrophone {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text("No microphone access")
                        .font(AppFont.font(13, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Open Settings") { app.openSystemSettings() }
                        .font(AppFont.font(13, .semibold))
                        .foregroundStyle(AppColor.accentInk)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("card.sound.settings")
                }
                .padding(.vertical, -12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 14)
    }

    private func time(_ seconds: TimeInterval) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

/// By the rules of Apple: one button, and it leads to the question of the system.
struct MicrophonePrompt: View {
    @Environment(AppEnvironment.self) private var app
    @Binding var isPresented: Bool

    var body: some View {
        PromptSheet(
            icon: "mic.fill",
            title: "Voice recording",
            text: "Flipabulary needs the microphone so that you can record words in your own voice and listen to them on the cards.",
            note: "Flipabulary never sends your voice anywhere."
        ) {
            PrimaryActionButton(title: "Continue") {
                isPresented = false
                Task { await app.sound.requestMicrophone() }
            }
            .accessibilityIdentifier("microphone.explain.continue")
        }
        .interactiveDismissDisabled()
    }
}
