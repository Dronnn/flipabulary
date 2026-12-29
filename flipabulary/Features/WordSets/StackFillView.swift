import SwiftUI

/// Completing the cards of a stack: what to fill in, the work, looking through, done.
struct StackFillView: View {
    let stackID: UUID

    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the windows of age, consent and purchase lead to.
    private enum Wish { case begin(Int), subscribe(Int), goOn }

    @State private var parts: Set<StackFillPart> = []
    @State private var learned: TopicLanguage?
    @State private var translation: TopicLanguage?
    @State private var missing = StackFillMissing()
    @State private var result: StackFillResult?
    @State private var wish = Wish.goOn
    @State private var checksAge = false
    @State private var hasCheckedAge = false
    @State private var showsGate = false
    @State private var showsPurchase = false
    @State private var continues = false

    private var sets: TopicSets { app.services.topicSets }
    private var fills: StackFills { app.services.stackFills }
    private var stack: VocabularyStack? { app.library.stack(id: stackID) }
    private var words: [WaitingWord] { fills.words(of: stackID) }

    var body: some View {
        ZStack {
            AppColor.page.ignoresSafeArea()
            if let result {
                StackFillDoneView(result: result, undo: undo, cram: cram, close: close)
            } else if let run = fills.run(of: stackID) {
                if fills.isWorking(stackID) {
                    StackFillWorkView(run: run, name: stack?.displayName ?? "", stop: { fills.leaveOutWaiting(stackID) }, close: close)
                } else if run.waiting.isEmpty {
                    StackFillListView(stackID: stackID, run: run, save: save, discard: { fills.finish(stackID) }, close: close)
                } else {
                    pause(run)
                }
            } else {
                StackFillSetupView(
                    name: stack?.displayName ?? "", missing: missing, words: words.count, parts: $parts, learned: $learned, translation: $translation,
                    begin: { ask(.begin($0)) },
                    subscribe: { ask(.subscribe($0)) },
                    forgetWords: {
                        fills.forgetWords(of: stackID)
                        parts.remove(.translation)
                    },
                    close: close
                )
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if fills.isUnsaved {
                HStack(spacing: 10) {
                    InlineMessage(text: "The words could not be saved on this phone. Do not close the app, make some room and try again.")
                    Button("Try again") { fills.saveAgain() }
                        .font(AppFont.font(13, .semibold))
                        .buttonStyle(TapAreaStyle(pill: (AppColor.accentSoft, 14)))
                        .accessibilityIdentifier("fill.saveAgain")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(AppColor.page)
            }
        }
        .onAppear(perform: prepare)
        .checksAge($checksAge) { isSettled in
            guard isSettled else { return app.router.showToast(L10n.text("No internet")) }
            hasCheckedAge = true
            ask(wish)
        }
        .fullScreenCover(isPresented: $showsGate, onDismiss: goOn) {
            TopicSetGateView(close: { showsGate = false }, addWord: { showsGate = false }, goBack: { showsGate = false })
                .background(AppColor.page)
                .environment(app)
                .onChange(of: sets.gate) { _, gate in
                    guard gate == .open else { return }
                    continues = true
                    showsGate = false
                }
        }
        .fullScreenCover(isPresented: $showsPurchase, onDismiss: goOn) {
            TopicSetPurchaseView { continues = true }
                .environment(app)
        }
    }

    private func prepare() {
        guard let stack else { return close() }
        missing = StackFillMissing(stack.cards)
        parts = words.isEmpty ? [StackFillPart.allCases.first { missing.counts[$0, default: 0] > 0 } ?? .example] : [.translation]
        let topic = sets.topic(of: stackID)
        learned = stack.wordLanguageCode.map(TopicLanguage.init(code:)) ?? topic?.learned
        let native = TopicLanguage(code: OnboardingSample.interfaceLanguage.rawValue)
        translation = stack.translationLanguageCode.map(TopicLanguage.init(code:)) ?? topic?.translation ?? (learned == native ? nil : native)
        Task { await sets.readLeft() }
        // Opened by "Go on".
        // A new month may have come: the service knows.
        if let run = fills.run(of: stackID), !run.waiting.isEmpty, !fills.isWorking(stackID), [nil, .monthOver].contains(fills.troubles[stackID]) { ask(.goOn) }
    }

    /// Age, consent and purchase first, each only when it is missing.
    private func ask(_ wish: Wish) {
        self.wish = wish
        guard hasCheckedAge else { return checksAge = true }
        guard sets.gate == .open else { return showsGate = true }
        // The last answer may have got lost on the way: it comes again although nothing is left. The service decides.
        if case .begin = wish, sets.areCardsUsedUp { return showsPurchase = true }
        switch wish {
        case .goOn: fills.goOn(stackID)
        case .subscribe(let count):
            self.wish = .begin(count)
            showsPurchase = true
        case .begin(let count): begin(count)
        }
    }

    private func goOn() {
        guard continues else { return }
        continues = false
        ask(wish)
    }

    private func begin(_ count: Int) {
        guard let stack, let learned, let translation, learned != translation else { return }
        let chosen = StackFillPart.allCases.filter(parts.contains)
        var items: [StackFillRun.Item] = parts.contains(.translation)
            ? words.map { .init(id: $0.id, isNew: true, tags: $0.tags, asked: $0.line) } : []
        items += stack.cards.sorted { $0.createdAt < $1.createdAt }.compactMap { card in
            let line = TopicSetLine(CardDraft(card: card))
            return chosen.contains { $0 != .translation && $0.isMissing(in: line) } ? .init(id: card.id, asked: line) : nil
        }
        fills.begin(StackFillRun(
            learned: learned, translation: translation, parts: chosen, items: Array(items.prefix(count)),
            stackLanguages: [stack.wordLanguageCode, stack.translationLanguageCode]
        ), for: stackID)
    }

    // MARK: Interrupted

    private func pause(_ run: StackFillRun) -> some View {
        let trouble = fills.troubles[stackID]
        let title: String, icon: String, text: String
        switch trouble {
        case .offline: (icon, title, text) = ("wifi.slash", "No internet", L10n.text("What is ready is kept. Go on when you are online again."))
        case .freeSetsOver: (icon, title, text) = ("sparkles", "The free cards are used up", L10n.text("What is ready is kept. The rest can be completed with the subscription."))
        case .monthOver: (icon, title, text) = ("calendar", "500 cards in a month", L10n.format("New ones come on %@.", L10n.dayOfMonth(TopicSets.nextMonth)))
        case .notOffered: (icon, title, text) = ("globe", "Not available here", L10n.text("What is ready is kept."))
        case .gone: (icon, title, text) = ("clock.arrow.circlepath", "The last answer is no longer kept", L10n.text("What is ready is kept. Going on may use up some cards once more."))
        case nil: (icon, title, text) = ("pause", "Not finished yet", L10n.text("What is ready is kept."))
        default: (icon, title, text) = ("exclamationmark.icloud", "The service does not answer", L10n.text("What is ready is kept. Try again in a few minutes."))
        }
        let canGoOn = trouble != .monthOver && trouble != .notOffered
        return VStack(spacing: 0) {
            TopicSetHeader(title: "Complete the cards", close: close)
                .padding(.horizontal, 20)
                .frame(maxWidth: 560)
            TopicSetNotice(icon: icon, title: title, text: text, content: {
                Text(verbatim: L10n.format("%1$lld of %2$lld are done", run.doneCount, run.items.count))
                    .font(AppFont.font(17, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityIdentifier("fill.count")
            }, actions: {
                if canGoOn {
                    PrimaryActionButton(title: trouble == .freeSetsOver ? "Subscribe and go on" : "Go on") {
                        if trouble == .freeSetsOver, !sets.isSubscribed {
                            wish = .goOn
                            showsPurchase = true
                        } else {
                            ask(.goOn)
                        }
                    }
                    .accessibilityIdentifier("fill.goOn")
                }
                SecondaryActionButton(title: run.doneCount > 0 ? "Check what is ready" : "Give up") { fills.leaveOutWaiting(stackID) }
                    .accessibilityIdentifier("fill.checkReady")
            })
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: The end

    private func save() {
        guard let stack, let run = fills.run(of: stackID) else { return }
        switch app.library.write(run, into: stack) {
        case .success(let written) where written.count == 0:
            app.haptics.warning()
            app.router.showToast(L10n.text("Nothing was written: these cards were changed meanwhile."))
        case .success(let written):
            app.haptics.success()
            fills.forgetWords(Set(written.created.values.map(\.id)), of: stackID)
            fills.finish(stackID)
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { result = written }
        case .failure(let error):
            app.haptics.error()
            app.router.showToast(error.localizedDescription)
        }
    }

    private func undo() {
        guard let result else { return }
        switch app.library.takeBack(result) {
        case .success(let words):
            fills.keep(words, for: stackID)
            // The words wait only in memory: the page stays, with the button to save them.
            if fills.isUnsaved {
                app.haptics.error()
                return self.result = nil
            }
            app.haptics.success()
            app.router.showToast(L10n.text("Everything is as it was."))
            close()
        case .failure(let error):
            app.haptics.error()
            app.router.showToast(error.localizedDescription)
        }
    }

    private func cram() {
        guard let result else { return }
        app.router.afterClosing = { [app] in app.startPractice(.words(result.cardIDs)) }
        close()
    }

    private func close() { app.router.stackFill = nil }
}
