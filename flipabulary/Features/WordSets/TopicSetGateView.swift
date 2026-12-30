import SwiftUI

/// Once, before the first request: the age, then the consent of the learner or of a parent.
struct TopicSetGateView: View {
    let close: () -> Void
    let addWord: () -> Void
    /// Nil where a card is open: there it would be lost.
    var importList: (() -> Void)?
    let goBack: () -> Void

    @Environment(AppEnvironment.self) private var app
    @State private var isAsking = false
    @State private var cannotAsk = false

    private var sets: TopicSets { app.services.topicSets }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                CircleIconButton(systemName: "xmark", accessibilityLabel: "Close", action: close)
                    .accessibilityIdentifier("topic.close")
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .frame(maxWidth: 560)
            switch sets.gate {
            case .age: age
            case .tooYoung: tooYoung
            case .parent where cannotAsk: impossible
            case .parent where sets.asksParent: waiting
            case .parent: parent
            case .consent: consent
            case .open: Spacer()
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Age

    private var age: some View {
        TopicSetNotice(
            icon: "person", title: "How old are you?",
            text: "The words are chosen by AI, a service outside the app. It has special rules for children."
        ) {
            VStack(spacing: 12) {
                ageButton("Under 13", .child)
                ageButton("13 to 17", .teen)
                ageButton("18 or older", .adult)
                Text("The answer stays on this device.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .padding(.top, 6)
            }
        } actions: { EmptyView() }
    }

    private func ageButton(_ title: String, _ age: TopicSets.Age) -> some View {
        Button {
            app.haptics.selection()
            withAnimation(.easeInOut(duration: 0.2)) { sets.answer(age) }
        } label: {
            HStack {
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(16, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 60)
            .raisedSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("topic.age.\(age.rawValue)")
    }

    private var tooYoung: some View {
        TopicSetNotice(
            icon: "list.bullet", title: "The AI is for ages 13 and up",
            text: "Everything else in the app works as usual: cards, Cram, widgets."
        ) { otherWays }
    }

    @ViewBuilder
    private var otherWays: some View {
        PrimaryActionButton(title: "Add word", action: addWord)
            .accessibilityIdentifier("topic.addWord")
        if let importList {
            SecondaryActionButton(title: "Import a list", action: importList)
                .accessibilityIdentifier("topic.import")
        }
    }

    // MARK: Parent

    private var parent: some View {
        TopicSetNotice(
            icon: "person.2", title: "A parent has to allow it",
            text: "We send a request in Messages. The parent answers on their own phone."
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text("What the parent will see")
                    .font(AppFont.font(16, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                line("cloud", "Requests go to OpenAI in the USA")
                line("list.bullet", "Words, translations and examples come back")
                line("lock", "Your name and voice recordings are not sent")
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .raisedSurface()
        } actions: {
            PrimaryActionButton(title: "Ask a parent", isWorking: isAsking) { ask(inPerson: false) }
                .accessibilityIdentifier("topic.parent.ask")
            if sets.parent.canAskInPerson {
                TextLinkButton(title: "The parent is here") { ask(inPerson: true) }
                    .disabled(isAsking)
                    .accessibilityIdentifier("topic.parent.here")
                Text("Their Screen Time passcode is needed.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
    }

    private func line(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppColor.accentStrong)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(text))
                .font(AppFont.body())
                .foregroundStyle(AppColor.textPrimary)
        }
    }

    private var waiting: some View {
        TopicSetNotice(
            icon: "person.2", title: "Waiting for the parent",
            text: "The AI opens as soon as the parent allows it. What you typed is kept."
        ) {
            PrimaryActionButton(title: "Back to my words", action: close)
                .accessibilityIdentifier("topic.parent.leave")
            TextLinkButton(title: "Ask again") { ask(inPerson: false) }
                .disabled(isAsking)
                .accessibilityIdentifier("topic.parent.again")
        }
    }

    private var impossible: some View {
        TopicSetNotice(
            icon: "person.2.slash", title: "The request could not be sent",
            text: "Under 18, a parent opens the AI through Family Sharing by Apple. It is not set up on this device."
        ) { otherWays }
    }

    private func ask(inPerson: Bool) {
        guard !isAsking else { return }
        isAsking = true
        Task {
            let answer = await sets.askParent(inPerson: inPerson)
            isAsking = false
            cannotAsk = answer == .impossible
        }
    }

    // MARK: Consent

    private var consent: some View {
        TopicSetNotice(
            icon: "cloud", title: "Your request goes to OpenAI",
            text: "This is an AI service from the USA. It chooses words or fills in your cards.", isReadFirst: true
        ) {
            VStack(spacing: 14) {
                SentToOpenAI()
                Link("Privacy Policy", destination: PracticePurchaseView.privacy)
                    .font(AppFont.font(13.5, .semibold))
                    .foregroundStyle(AppColor.accentStrong)
                    .frame(minHeight: 44)
            }
        } actions: {
            PrimaryActionButton(title: "I agree") {
                app.haptics.selection()
                sets.agree()
            }
            .accessibilityIdentifier("topic.agree")
            TextLinkButton(title: "Not now", action: goBack)
                .accessibilityIdentifier("topic.decline")
        }
    }

}

/// Also shown later, in the window about the AI.
struct SentToOpenAI: View {
    var body: some View {
        VStack(spacing: 14) {
            TitledGroup(title: "Sent") {
                sent("Text of your request, languages, level", isSent: true)
                SettingsDivider(inset: 48)
                sent("Texts of the card you fill in", isSent: true)
                SettingsDivider(inset: 48)
                sent("Words of the stack, so that they do not come again", isSent: true)
            }
            TitledGroup(title: "Not sent") {
                sent("Your other words and voice recordings", isSent: false)
                SettingsDivider(inset: 48)
                sent("Name and statistics", isSent: false)
            }
            Text("Our server keeps replies for 24 hours so you can retry. A code based on your App Store purchase ID links your set and card counts across devices. Cloudflare may keep recovery copies for up to 30 more days.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
        }
    }

    private func sent(_ text: String, isSent: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: isSent ? "checkmark" : "xmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(isSent ? AppColor.success : AppColor.danger)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(text))
                .font(AppFont.body())
                .foregroundStyle(AppColor.textPrimary)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 48)
    }
}
