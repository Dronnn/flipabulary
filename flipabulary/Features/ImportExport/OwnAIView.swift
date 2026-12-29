import SwiftUI

/// A stack from the learner's own chat with an AI: our request out, the answer in. It costs nothing of ours.
struct OwnAIView: View {
    /// Over the purchase window, not in the settings.
    var isOverWindows = false
    @Environment(AppEnvironment.self) private var app
    @State private var flow = ImportFlow()
    @State private var choosing: TopicSetRequestView.Side?
    @State private var isCopied = false
    @FocusState private var isTyping: Bool

    private var sets: TopicSets { app.services.topicSets }

    var body: some View {
        @Bindable var sets = sets
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Ask any chat with an AI to make the words and bring its answer here. Our limits are not used.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                step(1, "What you need")
                form($sets.ownAI)
                step(2, "Copy the request")
                Text(verbatim: sets.ownAI.text)
                    .font(AppFont.font(12.5, .regular))
                    .foregroundStyle(AppColor.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityIdentifier("ownAI.request")
                PrimaryActionButton(title: isCopied ? "Copied" : "Copy request", systemImage: isCopied ? "checkmark" : nil, action: copy)
                    .accessibilityIdentifier("ownAI.copy")
                step(3, "Paste it into your chat with an AI", "Wait for the table and copy the whole answer, or save the file.")
                step(4, "Come back with the answer", "You see the words before they are saved.")
                AdaptiveRow(spacing: 10) {
                    SecondaryActionButton(title: "Paste the text", systemImage: "doc.on.clipboard") { flow.paste(name: name) }
                        .accessibilityIdentifier("ownAI.paste")
                    SecondaryActionButton(title: "Choose the file", systemImage: "doc") { flow.pickFile(.csv) }
                        .accessibilityIdentifier("ownAI.file")
                }
                if let error = flow.errorMessage { InlineMessage(text: error) }
                if let result = flow.result { InlineMessage(text: result, kind: .success).accessibilityIdentifier("ownAI.result") }
                if let undo = flow.undo {
                    SecondaryActionButton(title: "Undo the import", systemImage: "arrow.uturn.backward", action: undo).accessibilityIdentifier("import.undo")
                }
                Text("An AI makes mistakes: look at the words before the import. Write nothing personal into the request.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .pageBackground()
        .navigationTitle("A stack from your own AI")
        .navigationBarTitleDisplayMode(.large)
        .importsLists(flow)
        .onAppear {
            flow.staysOnPage = isOverWindows
            let request = app.preparedOwnAI
            if request != sets.ownAI { sets.ownAI = request }
        }
        .onChange(of: sets.ownAI, initial: true) { _, request in
            isCopied = false
            flow.languages = (request.learned, request.translation)
        }
        .sheet(item: $choosing) { side in
            TopicLanguagePicker(
                title: side == .learned ? "Which language are you learning?" : "Which language for the translation?",
                chosen: side == .learned ? sets.ownAI.learned : sets.ownAI.translation
            ) { language in
                sets.chose(language)
                if side == .learned { sets.ownAI.learned = language } else { sets.ownAI.translation = language }
            }
            .environment(app)
        }
    }

    private var name: String { sets.ownAI.trimmedTopic.isEmpty ? L10n.text("Imported words") : sets.ownAI.trimmedTopic }

    private func form(_ request: Binding<OwnAIRequest>) -> some View {
        GroupedSurface {
            AdaptiveRow(spacing: 12) {
                Text("Topic")
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                TextField("", text: request.topic, prompt: Text("for example, fishing").foregroundStyle(AppColor.textMuted), axis: .vertical)
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1...3)
                    .focused($isTyping)
                    .accessibilityLabel("Topic")
                    .accessibilityIdentifier("ownAI.topic")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
            SettingsDivider()
            SettingsRow(title: "I learn", value: request.wrappedValue.learned?.nameInLine() ?? L10n.text("Choose")) { choosing = .learned }
                .accessibilityIdentifier("ownAI.learned")
            SettingsDivider()
            SettingsRow(title: "Translation", value: request.wrappedValue.translation?.nameInLine() ?? L10n.text("Choose")) { choosing = .translation }
                .accessibilityIdentifier("ownAI.translation")
            SettingsDivider()
            MenuRow(title: "Level", value: L10n.text(request.wrappedValue.level.title)) {
                Picker("Level", selection: request.level) {
                    ForEach(TopicSetLevel.allCases, id: \.self) { Text(LocalizedStringKey($0.title)) }
                }
            }
            SettingsDivider()
            MenuRow(title: "Number of cards", value: "\(request.wrappedValue.count)") {
                Picker("Number of cards", selection: request.count) {
                    ForEach(OwnAIRequest.counts, id: \.self) { Text(verbatim: "\($0)") }
                }
            }
        }
    }

    private func step(_ number: Int, _ title: LocalizedStringKey, _ text: LocalizedStringKey? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(AppFont.font(13, .bold, upTo: 18))
                .foregroundStyle(AppColor.onAccent)
                .frame(width: 26, height: 26)
                .background(Circle().fill(AppColor.accentStrong))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(AppFont.font(17, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                if let text {
                    Text(text)
                        .font(AppFont.font(13.5, .regular))
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            .padding(.top, 2)
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    private func copy() {
        isTyping = false
        guard sets.ownAI.learned != nil else { return choosing = .learned }
        guard let translation = sets.ownAI.translation, translation != sets.ownAI.learned else { return choosing = .translation }
        UIPasteboard.general.string = sets.ownAI.text
        app.haptics.success()
        isCopied = true
        AccessibilityNotification.Announcement(L10n.text("Copied")).post()
    }
}
