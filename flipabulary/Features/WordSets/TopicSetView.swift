import SwiftUI

/// Words by topic: the request, the wait, the list to choose from, and the way to the first review.
struct TopicSetView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Screen: Equatable {
        case request, gate, making, trouble(TopicSetError), list, saved(SavedTopicSet, [String], TopicSetKind)
    }

    @State private var screen = Screen.request
    @State private var work: Task<Void, Never>?
    @State private var showsPurchase = false
    /// The learner asked for a set, and it goes on after the purchase. Not when only the subscription was opened.
    @State private var sendsAfterPurchase = false
    @State private var asksToClose = false
    @State private var checksAge = false
    /// Only the subscription was opened, over the age and the consent: nothing is asked afterwards.
    @State private var onlyBuys = false
    @State private var hasCheckedAge = false

    private var sets: TopicSets { app.services.topicSets }

    var body: some View {
        ZStack {
            AppColor.page.ignoresSafeArea()
            switch screen {
            case .request:
                TopicSetRequestView(close: close, send: send, isWorking: checksAge || sets.isMaking) {
                    onlyBuys = true
                    checksAge = true
                }
            case .gate:
                TopicSetGateView(close: close, addWord: addWord, importList: importList, goBack: {
                    onlyBuys = false
                    screen = .request
                })
            case .making:
                making
            case .trouble(let error):
                TopicSetTroubleView(error: error, kind: sets.request.kind, close: close, retry: send, change: { screen = .request }, addWord: addWord)
            case .list:
                TopicSetListView(close: { asksToClose = true }, save: save)
            case .saved(let saved, let words, let kind):
                TopicSetSavedView(saved: saved, words: words, kind: kind, review: { review(saved) }, cram: { cram(saved) }, close: close)
            }
        }
        .onAppear { if sets.unsaved != nil, screen == .request { screen = sets.gate == .open ? .list : .gate } }
        .checksAge($checksAge) { isSettled in
            guard isSettled else {
                onlyBuys = false
                return screen = .trouble(.offline)
            }
            hasCheckedAge = true
            goOn()
        }
        .onDisappear { work?.cancel() }
        .onChange(of: sets.gate) { _, gate in
            // A parent may have answered meanwhile.
            if gate == .open, screen == .gate { goOn() }
            // The system told another age, or the consent was taken back in another window.
            if gate != .open, screen == .list || screen == .making {
                work?.cancel()
                screen = .gate
            }
        }
        .onChange(of: sets.unsaved == nil) { _, isGone in
            // Saved or thrown away in another window.
            if isGone, screen == .list { screen = .request }
        }
        .fullScreenCover(isPresented: $showsPurchase) {
            TopicSetPurchaseView { if sendsAfterPurchase { send() } }
                .environment(app)
        }
        .confirmationDialog("This set is not saved yet", isPresented: $asksToClose, titleVisibility: .visible) {
            Button("Keep it for later") { close() }
                .accessibilityIdentifier("topic.keep")
            Button("Discard the set", role: .destructive) {
                closeAnd { [sets] in sets.unsaved = nil }
            }
            .accessibilityIdentifier("topic.discard")
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: The wait

    private var making: some View {
        VStack(spacing: 0) {
            TopicSetHeader(close: close)
            Text(verbatim: sets.request.trimmedTopic)
                .font(AppFont.body())
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .raisedSurface()
                .padding(.top, 14)
            // In the largest type the cards make room for the words and the button.
            ViewThatFits(in: .vertical) {
                wait(showsCards: true)
                wait(showsCards: false)
                ScrollView { wait(showsCards: false) }
            }
            SecondaryActionButton(title: "Cancel") {
                work?.cancel()
                screen = .request
            }
            .accessibilityIdentifier("topic.cancel")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private func wait(showsCards: Bool) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)
            if showsCards {
                TopicSetCards(topic: sets.request.trimmedTopic)
                    .padding(.bottom, 44)
            }
            Text(sets.request.kind == .words ? "Choosing words" : "Choosing phrases")
                .font(AppFont.font(22, .bold))
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("topic.making")
            Text(sets.request.kind == .words ? "This usually takes up to 20 seconds." : "This can take up to a minute.")
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
                .padding(.top, 4)
            Spacer(minLength: 16)
            Spacer(minLength: 0)
        }
    }

    // MARK: Actions

    /// Age and consent are settled, or the consent is asked now.
    private func goOn() {
        guard onlyBuys else { return send() }
        guard sets.gate == .open else { return screen = .gate }
        onlyBuys = false
        screen = .request
        offerPurchase(sends: false)
    }

    private func send() {
        guard sets.request.problem == nil else { return screen = .request }
        guard hasCheckedAge else { return checksAge = true }
        guard sets.gate == .open else { return screen = .gate }
        guard sets.unsaved == nil else { return screen = .list }
        guard !sets.isMaking else { return screen = .request }
        guard !sets.isUsedUp else {
            screen = .request
            return offerPurchase(sends: true)
        }
        screen = .making
        work?.cancel()
        work = Task {
            do {
                var known: [String] = []
                if case .sameStack(let id) = sets.place { known = app.library.wordsNotToRepeat(in: id) }
                try await sets.make(known: known) { app.library.savedPairs }
                guard !Task.isCancelled else { return }
                app.haptics.success()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { screen = .list }
            } catch let error as TopicSetError {
                guard !Task.isCancelled else { return }
                app.haptics.error()
                if error == .freeSetsOver {
                    screen = .request
                    offerPurchase(sends: true)
                } else {
                    screen = .trouble(error)
                }
            } catch {
                if !Task.isCancelled { screen = .request }
            }
        }
    }

    private func offerPurchase(sends: Bool) {
        sendsAfterPurchase = sends
        showsPurchase = true
    }

    private func save() {
        guard let set = sets.unsaved else { return }
        switch app.library.save(set) {
        case .success(let saved):
            app.haptics.success()
            sets.unsaved = nil
            sets.request.topic = ""
            if saved.isNewStack || set.isPlaceFixed { sets.remember(set.request, for: saved.stackID) }
            app.showWords(stackID: saved.stackID)
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                screen = .saved(saved, set.chosen.prefix(3).map(\.line.word), set.request.kind)
            }
        case .failure(let error):
            app.haptics.error()
            if case .missingStack = error { sets.unsaved?.stackID = nil }
            app.router.showToast(error.localizedDescription)
        }
    }

    private func close() { app.router.topicSetVisible = false }

    private func closeAnd(_ next: @escaping @MainActor () -> Void) {
        app.router.afterClosing = next
        close()
    }

    private func review(_ saved: SavedTopicSet) {
        closeAnd { [app] in app.startReview(scopeID: saved.stackID) }
    }

    private func cram(_ saved: SavedTopicSet) {
        closeAnd { [app] in app.startPractice(.words(saved.cardIDs)) }
    }

    private func addWord() {
        closeAnd { [app] in app.router.presentEditor(.new(stackID: app.selectedStackID ?? app.library.defaultStack()?.id)) }
    }

    private func importList() {
        closeAnd { [app] in app.router.path = [.importExport] }
    }
}

// MARK: - Saved

private struct TopicSetSavedView: View {
    let saved: SavedTopicSet
    let words: [String]
    let kind: TopicSetKind
    let review: () -> Void
    let cram: () -> Void
    let close: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        TopicSetNotice(
            icon: "checkmark", title: saved.title(kind), text: saved.text(kind)
        ) {
            let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
            layout {
                ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                    Text(verbatim: word)
                        .font(AppFont.font(16, .semibold))
                        .foregroundStyle(AppColor.textPrimary)
                        .lineLimit(3)
                        .minimumScaleFactor(0.6)
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 76)
                        .background(
                            [AppColor.lavender, AppColor.sand, AppColor.mint][index % 3],
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )
                        .shadow(color: AppColor.shadow.opacity(0.08), radius: 12, y: 8)
                }
            }
            .padding(.top, 24)
            .accessibilityHidden(true)
        } actions: {
            if saved.now > 0 {
                PrimaryActionButton(title: L10n.format(kind == .words ? "Review %lld words" : "Review %lld phrases", saved.now), action: review)
                    .accessibilityIdentifier("topic.review")
                TextLinkButton(title: "Done", action: close)
                    .accessibilityIdentifier("topic.done")
            } else {
                SecondaryActionButton(title: kind == .words ? "Cram the new words" : "Cram the new phrases", action: cram)
                    .accessibilityIdentifier("topic.cram")
                PrimaryActionButton(title: "Done", action: close)
                    .accessibilityIdentifier("topic.done")
            }
        }
    }
}

extension SavedTopicSet {
    private var isOverForToday: Bool { today == 0 && dailyLimit > 0 }

    func title(_ kind: TopicSetKind) -> String {
        guard isOverForToday, !isNewStack else { return kind == .words ? "Words saved" : "Phrases saved" }
        return L10n.format("%1$@ in the stack “%2$@”", L10n.format(kind == .words ? "%lld words" : "%lld phrases", count), stackName)
    }

    /// Where they are, and how many come today.
    func text(_ kind: TopicSetKind) -> String {
        if isOverForToday {
            return L10n.format("You have started %lld new words today, this is the daily limit of the stack.", dailyLimit)
                + "\n" + L10n.format("The next %lld come tomorrow.", min(dailyLimit, count))
        }
        let count = L10n.format(kind == .words ? "%lld words" : "%lld phrases", self.count)
        let first = L10n.format(isNewStack ? "%1$@ in the new stack “%2$@”." : "%1$@ in the stack “%2$@”.", count, stackName)
        if dailyLimit == 0 { return first + "\n" + L10n.text("This stack takes no new words at the moment. You can change it in its settings.") }
        // In a stack with words of its own the review begins with those.
        guard isNewStack, today > 0, today < self.count else { return first }
        let isTomorrow = self.count - today <= today
        return first + "\n" + L10n.format(
            isTomorrow ? "Start with %lld, the rest comes tomorrow." : "Start with %lld, the rest comes in the next days.", today
        )
    }
}
