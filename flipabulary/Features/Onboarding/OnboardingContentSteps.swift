import SwiftUI

/// Words that are there already need no typing.
struct OnboardingImportStep: View {
    let importNow: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            OnboardingFact(icon: "square.stack.3d.up", title: "Anki", text: "An .apkg deck: your own or a shared one from the web")
            OnboardingFact(icon: "square.on.square", title: "Quizlet", text: "Export a set, copy it, paste it")
            OnboardingFact(icon: "tablecells", title: "Table", text: "A CSV file: word, translation, example")
            OnboardingFact(
                icon: "list.bullet", title: "Notes or a textbook",
                text: "Just a list of words. The app suggests the translations."
            )
            example
            TextLinkButton(title: "Import now", action: importNow)
                .accessibilityIdentifier("onboarding.importNow")
        }
    }

    private var example: some View {
        let cards = OnboardingSample.cards.prefix(2)
        return AdaptiveRow(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(cards, id: \.english) { Text(verbatim: "\($0.word), \($0.translation)") }
            }
            .font(AppFont.font(13.5, .medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(AppColor.accentInk)
            if let card = cards.first {
                VStack(spacing: 3) {
                    Text(verbatim: card.word).font(AppFont.font(16, .bold))
                    Text(verbatim: card.translation).font(AppFont.caption()).foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
                .frame(maxWidth: 122)
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .foregroundStyle(AppColor.textPrimary)
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
                .fill(AppColor.accentSoft)
                .stroke(AppColor.accent, lineWidth: 1)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The AI of the app, or a chat of the learner's own: where ours is not offered, only the second.
struct OnboardingAIStep: View {
    @Binding var usesOwnAI: Bool
    let makeStack: () -> Void

    @Environment(AppEnvironment.self) private var app
    @State private var price: String?
    @State private var isCopied = false
    @State private var flow = ImportFlow()

    private var sets: TopicSets { app.services.topicSets }

    var body: some View {
        VStack(spacing: 10) {
            if sets.isOffered, sets.showsOwnAI {
                ChoiceBar(
                    choices: [false, true], selection: usesOwnAI,
                    title: { $0 ? "Your own AI" : "In the app" }, accessibilityIdentifier: { $0 ? "onboarding.ai.own" : "onboarding.ai.app" }
                ) { choice in
                    app.haptics.selection()
                    usesOwnAI = choice
                }
                .padding(.bottom, 4)
            }
            if usesOwnAI { ownAI } else { inTheApp }
        }
        .importsLists(flow)
        .onAppear {
            flow.staysOnPage = true
            let request = app.preparedOwnAI
            flow.languages = (request.learned, request.translation)
        }
        .task { price = await sets.store.price() }
    }

    @ViewBuilder
    private var inTheApp: some View {
        OnboardingFact(icon: "sparkles", title: "Words by topic", text: "“Fishing at the lake”: 20 words with examples")
        OnboardingFact(icon: "square.and.pencil", title: "One card", text: "You write the word, it adds translation and example")
        OnboardingFact(icon: "square.stack.3d.up", title: "A whole stack", text: "It adds examples to your words")
        VStack(spacing: 3) {
            Text("3 sets and 20 cards are free")
                .font(AppFont.font(16, .bold))
                .foregroundStyle(AppColor.accentInk)
            Text(verbatim: price.map { L10n.format("Later, if you like, %@ a month", $0) } ?? L10n.text("Later, if you like, with the subscription"))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        TextLinkButton(title: "Make the first stack", action: makeStack)
            .accessibilityIdentifier("onboarding.makeStack")
    }

    @ViewBuilder
    private var ownAI: some View {
        let text = app.preparedOwnAI.text
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: text.components(separatedBy: "\n\n")[0])
                .foregroundStyle(AppColor.textPrimary)
            Text("Then the exact format for the import, so that the answer fits.")
                .foregroundStyle(AppColor.textSecondary)
        }
        .font(AppFont.font(13, .regular))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .raisedSurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("onboarding.ai.request")
        SecondaryActionButton(title: isCopied ? "Copied" : "Copy request", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
            UIPasteboard.general.string = text
            app.haptics.success()
            isCopied = true
            AccessibilityNotification.Announcement(L10n.text("Copied")).post()
        }
        .accessibilityIdentifier("onboarding.ai.copy")
        VStack(alignment: .leading, spacing: 12) {
            step(1, "Paste it into any chat with an AI and fill in what is in brackets")
            step(2, "Copy its answer")
            step(3, "Come back and paste it here, now or later")
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        SecondaryActionButton(title: "Paste the text", systemImage: "doc.on.clipboard") { flow.paste() }
            .accessibilityIdentifier("onboarding.ai.paste")
        if let error = flow.errorMessage { InlineMessage(text: error) }
        if let result = flow.result { InlineMessage(text: result, kind: .success).accessibilityIdentifier("onboarding.ai.result") }
        if let undo = flow.undo {
            SecondaryActionButton(title: "Undo the import", systemImage: "arrow.uturn.backward", action: undo).accessibilityIdentifier("import.undo")
        }
        Text("Our limits are not used")
            .font(AppFont.caption())
            .foregroundStyle(AppColor.textSecondary)
            .padding(.top, 4)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(AppFont.font(13, .bold, upTo: 18))
                .foregroundStyle(AppColor.onAccent)
                .frame(width: 26, height: 26)
                .background(Circle().fill(AppColor.accentStrong))
            Text(text)
                .font(AppFont.font(14.5, .regular))
                .foregroundStyle(AppColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Only tells; a tap does nothing, so there is no arrow.
private struct OnboardingFact: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        HStack(spacing: 14) {
            OnboardingIcon(systemName: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(16.5, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Text(LocalizedStringKey(text))
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .raisedSurface()
        .accessibilityElement(children: .combine)
    }
}
