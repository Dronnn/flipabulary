import SwiftUI

extension View {
    /// Asks for the language of the words, or says how a voice gets onto the phone.
    func speechProblem(_ problem: Binding<SpeechProblem?>) -> some View { modifier(SpeechProblemSheets(problem: problem)) }
}

private struct SpeechProblemSheets: ViewModifier {
    @Environment(AppEnvironment.self) private var app
    @Binding var problem: SpeechProblem?

    func body(content: Content) -> some View {
        content.sheet(item: $problem) { problem in
            switch problem {
            case .language(let word): SpeechLanguageView(word: word).environment(app)
            case .noVoice(let language): VoiceDownloadHelp(language: language)
            }
        }
    }
}

/// Which language a stack teaches. Kept with the stack, so it is asked once.
struct SpeechLanguageView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let word: HeardWord

    @State private var likely: TopicLanguage?
    @State private var chosen: TopicLanguage?
    @State private var others: [TopicLanguage] = []
    @State private var choosesOther = false
    @State private var isReady = false
    @State private var error: String?

    private var stack: VocabularyStack? { app.library.stack(id: word.stackID) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TopicSetHeader(title: "Which language are these words?") { dismiss() }
                Text(verbatim: L10n.format("Your phone then reads the words of the stack “%@” correctly.", stack?.displayName ?? ""))
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if isReady {
                    GroupedSurface {
                        ForEach(Array(languages.enumerated()), id: \.element) { index, language in
                            if index > 0 { SettingsDivider(inset: 16) }
                            row(language)
                        }
                        if !languages.isEmpty { SettingsDivider(inset: 16) }
                        SettingsRow(title: "Another language") { choosesOther = true }
                            .accessibilityIdentifier("speech.language.other")
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                }
                if let error { InlineMessage(text: error) }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            PrimaryActionButton(title: "Save for the stack", isEnabled: chosen != nil, action: save)
                .accessibilityIdentifier("speech.language.save")
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(AppColor.page)
        }
        .pageBackground()
        .task { await propose() }
        .sheet(isPresented: $choosesOther) {
            TopicLanguagePicker(title: "Which language are you learning?", chosen: chosen, onlyListed: true) { language in
                if !languages.contains(language) { others.append(language) }
                chosen = language
            }
            .environment(app)
        }
    }

    private var languages: [TopicLanguage] {
        var seen = Set<TopicLanguage>()
        return ((likely.map { [$0] } ?? []) + others).filter { seen.insert($0).inserted }
    }

    private func row(_ language: TopicLanguage) -> some View {
        Button {
            app.haptics.selection()
            chosen = language
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: language.name()).font(AppFont.font(16, language == chosen ? .bold : .medium)).foregroundStyle(AppColor.textPrimary)
                    if language == likely { Text("Recognized from the words").font(AppFont.caption()).foregroundStyle(AppColor.textSecondary) }
                }
                Spacer(minLength: 0)
                if language == chosen { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(AppColor.accentStrong) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(language == chosen ? .isSelected : [])
        .accessibilityIdentifier("speech.language.row")
    }

    private func propose() async {
        guard !isReady else { return }
        var words = [word.word] + (stack?.cards.prefix(200).map(\.word) ?? [])
        words = Array(Set(words))
        likely = await Task.detached(priority: .userInitiated) { WordVoice.likelyLanguage(of: words) }.value
        others = app.learnedLanguages + (app.learnedLanguages.isEmpty ? [TopicLanguage(code: "en")] : [])
        chosen = likely ?? (others.count == 1 ? others[0] : nil)
        isReady = true
    }

    private func save() {
        guard let chosen, let stack else { return }
        switch app.library.setLanguages(of: stack, word: chosen, translation: stack.translationLanguageCode.map(TopicLanguage.init(code:))) {
        case .failure(let failure): error = failure.localizedDescription
        case .success:
            app.haptics.success()
            dismiss()
            var word = word
            word.languageCode = chosen.code
            Task {
                // Heard only when the sheet is out of the way.
                try? await Task.sleep(for: .milliseconds(350))
                if case .noVoice(let language)? = await app.voice.toggle(word) {
                    app.router.showToast(L10n.format("Your phone has no voice for this language: %@", language.nameInLine()))
                }
            }
        }
    }
}

/// Voices are downloaded in the settings of the phone; an app cannot open that page.
struct VoiceDownloadHelp: View {
    @Environment(\.dismiss) private var dismiss
    /// Without a voice so far; nil when better ones are looked for.
    var language: TopicLanguage?

    var body: some View {
        PromptSheet(
            icon: language == nil ? "arrow.down.circle" : "speaker.slash",
            title: language.map { L10n.format("No voice for this language: %@", $0.nameInLine()) } ?? "Better voices",
            text: language == nil ? "Apple has voices that sound more natural. They are free and are downloaded in the settings of the phone." : "Perhaps Apple has one to download. You can always record the word yourself.",
            note: "Then they are here by themselves."
        ) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 { SettingsDivider(inset: 44) }
                    HStack(spacing: 12) {
                        Text(verbatim: "\(index + 1)").font(AppFont.font(14, .bold)).foregroundStyle(AppColor.accentInk)
                            .frame(width: 28, height: 28).background(AppColor.accentSoft, in: Circle())
                        Text(LocalizedStringKey(step)).font(AppFont.font(16, .medium)).foregroundStyle(AppColor.textPrimary)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 48)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.bottom, 12)
            PrimaryActionButton(title: "Got it") { dismiss() }
                .accessibilityIdentifier("speech.help.done")
        }
    }

    private var steps: [String] {
        if #available(iOS 26, *) { return ["Settings", "Accessibility", "Read & Speak", "Voices"] }
        return ["Settings", "Accessibility", "Spoken Content", "Voices"]
    }
}
