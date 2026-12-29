import SwiftUI

/// Under the word in the editor: fills in what is empty.
struct CardFillRow: View {
    let state: CardFill.State
    let draft: CardDraft
    let start: () -> Void
    let cancel: () -> Void
    let undo: () -> Void
    let choose: (Int) -> Void
    let fix: (String) -> Void

    @Environment(AppEnvironment.self) private var app

    private var sets: TopicSets { app.services.topicSets }

    /// Nothing to offer: no word yet, or the card is complete.
    static func isNeeded(_ state: CardFill.State, draft: CardDraft) -> Bool {
        switch state {
        case .idle: !draft.isBlank(.word) && [.translation, .example, .exampleTranslation].contains(where: draft.isBlank)
        case .filled(let filling): filling.isAnyWritten(in: draft)
        default: true
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppColor.accentSoft)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle:
            Button(action: start) {
                line("sparkles", title: missing, text: sets.cardsLeftText) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppColor.accentStrong)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("card.fill")
        case .working:
            line(nil, title: "Filling in", text: L10n.text("You can go on typing")) {
                button("Cancel", "card.fill.cancel", cancel)
            }
        case .filled(let filling):
            if filling.meanings.count > 1 {
                VStack(alignment: .leading, spacing: 0) {
                    line("checkmark", title: "Which meaning do you need?", text: nil) { button("Undo", "card.fill.undo", undo) }
                    meanings(filling)
                }
            } else {
                line("checkmark", title: "Filled in", text: L10n.text("Check it: the AI makes mistakes")) {
                    button("Undo", "card.fill.undo", undo)
                }
            }
        case .misspelt(let word):
            line("questionmark.circle", title: "There is no such word", text: L10n.format("Maybe %@?", word)) {
                button("Correct", "card.fill.fix") { fix(word) }
            }
        case .unknown:
            line("questionmark.circle", title: "The AI does not know this word", text: L10n.text("No card was used up")) {
                button("Once more", "card.fill.retry", start)
            }
        case .trouble(let error):
            trouble(error)
        }
    }

    @ViewBuilder
    private func trouble(_ error: TopicSetError) -> some View {
        switch error {
        case .offline:
            line("wifi.slash", title: "No internet", text: L10n.text("Trying again is not counted twice")) { button("Once more", "card.fill.retry", start) }
        case .monthOver:
            line("calendar", title: "500 cards in a month", text: L10n.format("New ones come on %@.", L10n.dayOfMonth(TopicSets.nextMonth))) { EmptyView() }
        case .gone:
            line("clock.arrow.circlepath", title: "This answer is no longer kept", text: L10n.text("Another one may use up a card")) {
                button("Once more", "card.fill.retry", start)
            }
        case .notOffered:
            line("globe", title: "Not available here", text: nil) { EmptyView() }
        default:
            line("exclamationmark.icloud", title: "The service does not answer", text: L10n.text("Trying again is not counted twice")) {
                button("Once more", "card.fill.retry", start)
            }
        }
    }

    private var missing: String {
        if draft.isBlank(.translation) { return "Fill in the rest" }
        return draft.isBlank(.example) ? "Add an example" : "Translate the example"
    }

    private func line(_ icon: String?, title: String, text: String?, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 14) {
            Group {
                if let icon {
                    Image(systemName: icon).font(.system(size: 18, weight: .medium))
                } else {
                    ProgressView().tint(AppColor.accentStrong)
                }
            }
            .foregroundStyle(AppColor.accentStrong)
            .frame(width: 22)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(16, .bold))
                    .foregroundStyle(AppColor.accentStrong)
                if let text {
                    Text(verbatim: text)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
    }

    private func button(_ title: String, _ identifier: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(AppFont.font(14, .bold))
                .foregroundStyle(AppColor.accentStrong)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func meanings(_ filling: CardFilling) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(filling.meanings.enumerated()), id: \.offset) { index, meaning in
                let isChosen = index == filling.chosen
                Button { choose(index) } label: {
                    Text(verbatim: meaning.translation)
                        .font(AppFont.font(14, isChosen ? .bold : .medium))
                        .foregroundStyle(isChosen ? AppColor.onAccent : AppColor.textPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .frame(minHeight: 34)
                        .background(Capsule().fill(isChosen ? AppColor.accentInk : AppColor.surface))
                        .overlay(Capsule().stroke(isChosen ? .clear : AppColor.divider, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("card.fill.meaning.\(index)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// Where a text of the AI will stand.
struct CardFillPlaceholder: View {
    var isLong = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBright = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule().frame(width: isLong ? 240 : 110, height: 13)
            if isLong { Capsule().frame(width: 130, height: 13) }
        }
        .foregroundStyle(AppColor.accentSoft)
        .opacity(isBright ? 0.5 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever()) { isBright = true }
        }
    }
}

extension TopicSets {
    var cardsLeftText: String {
        guard let cardsLeft else { return L10n.text(isSubscribed ? "Up to 500 cards a month" : "The first 20 cards are free") }
        return isSubscribed ? L10n.format("%lld cards left this month", cardsLeft) : L10n.format("%lld free cards left", cardsLeft)
    }

    /// The service counts the months in UTC.
    static var nextMonth: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = calendar.dateInterval(of: .month, for: Date())?.end ?? Date()
        // Noon, so that the day is the same in the west.
        return start.addingTimeInterval(12 * 3_600)
    }
}

// MARK: - Languages

/// Asked once for a stack that does not know its languages.
struct StackLanguagesSheet: View {
    @State var learned: TopicLanguage?
    @State var translation: TopicLanguage?
    let action: String
    /// The system translates only languages with a code.
    var onlyListed = false
    let done: (TopicLanguage, TopicLanguage) -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var choosing: TopicSetRequestView.Side?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Which languages are in this stack?")
                    .font(AppFont.font(22, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("We ask only once. You can change it in the stack settings.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                GroupedSurface {
                    SettingsRow(title: "Word", value: learned?.nameInLine() ?? L10n.text("Choose")) { choosing = .learned }
                        .accessibilityIdentifier("languages.word")
                    SettingsDivider()
                    SettingsRow(title: "Translation", value: translation?.nameInLine() ?? L10n.text("Choose")) { choosing = .translation }
                        .accessibilityIdentifier("languages.translation")
                }
                PrimaryActionButton(title: action) {
                    guard let learned else { return choosing = .learned }
                    guard let translation, translation != learned else { return choosing = .translation }
                    dismiss()
                    done(learned, translation)
                }
                .accessibilityIdentifier("languages.done")
                TextLinkButton(title: "Not now") { dismiss() }
                    .accessibilityIdentifier("languages.cancel")
            }
            .multilineTextAlignment(.center)
            .padding(20)
            .padding(.top, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .pageBackground()
        .presentationDetents([.medium, .large])
        .sheet(item: $choosing) { side in
            TopicLanguagePicker(
                title: side == .learned ? "Which language are you learning?" : "Which language for the translation?",
                chosen: side == .learned ? learned : translation, onlyListed: onlyListed
            ) { language in
                app.services.topicSets.chose(language)
                if side == .learned { learned = language } else { translation = language }
            }
            .environment(app)
        }
    }
}
