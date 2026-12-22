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

/// On a card: plays the learner's recording of the word. A ring shows how far it is.
struct CardSoundButton: View {
    @Environment(AppEnvironment.self) private var app
    let recording: Data
    let owner: UUID

    var body: some View {
        PlaySoundButton(share: app.sound.isPlaying(owner) ? app.sound.playedShare : nil) {
            app.toggleSound(recording, owner: owner)
        }
    }
}

struct PlaySoundButton: View {
    /// How much was heard; nil when nothing plays.
    let share: Double?
    let action: () -> Void

    var body: some View {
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
        .accessibilityLabel(share == nil ? "Play recording" : "Stop")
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
                button(isPlaying ? "stop.fill" : "play.fill", isPlaying ? "Stop" : "Play recording", id: "card.sound.play") {
                    app.toggleSound(recording, owner: owner)
                }
            } else if app.sound.microphoneAccess == .denied {
                button("mic.slash.fill", "No microphone access", id: "card.sound.denied", fill: AppColor.divider, tint: AppColor.textMuted) {
                    app.openSystemSettings()
                }
                .accessibilityHint("Open Settings")
            } else {
                button("mic.fill", "Record the word", id: "card.sound.record", action: record)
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
