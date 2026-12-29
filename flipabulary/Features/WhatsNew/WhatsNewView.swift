import SwiftUI

/// Decides who sees the "What's New" screen: learners who used an earlier version, once.
enum WhatsNew {
    /// Raise it together with a new release below when a version brings something to show.
    static let version = "2.0"
    static let seenKey = "flipabulary.whatsNew.seen"

    /// What can be tried at once.
    enum Destination { case lockScreen, practice, library, topicSet, ownAI, importExport, games, voice, newWord, newStack, stackSettings }

    /// Not everything is offered in every country.
    enum Need { case ai, ownAI }

    struct Item: Identifiable {
        let icon: String
        let title: LocalizedStringKey
        let text: LocalizedStringKey
        var opens: Destination?
        /// Over the first of several that belong together.
        var heading: LocalizedStringKey?
        var onlyPad = false
        var needs: Need?

        var id: String { icon }
    }

    struct Release: Identifiable {
        let version: String
        let items: [Item]

        var id: String { version }
    }

    /// The newest first. The first version had nothing new to tell.
    static let releases = [
        Release(version: "2.0", items: [
            Item(
                icon: "speaker.wave.2", title: "Words read aloud",
                text: "Tap the speaker on a card and hear the word, on your watch too. Your own recordings stay first. Free.", opens: .voice,
                heading: "Hear a word"
            ),
            Item(
                icon: "books.vertical", title: "Library",
                text: "Ready English words with translations and examples: by level, by situation, by topic. All free.", opens: .library,
                heading: "More words"
            ),
            Item(
                icon: "sparkles", title: "Words by topic",
                text: "Name a topic, and the AI finds 20 words with examples. The first three sets are free.", opens: .topicSet, needs: .ai
            ),
            Item(
                icon: "bubble.left", title: "A stack from your own AI",
                text: "Copy our request into any chat with an AI and bring its answer back as a stack. Our limits are not used.", opens: .ownAI, needs: .ownAI
            ),
            Item(
                icon: "doc.on.clipboard", title: "Paste a list",
                text: "Words from a note, a chat or Quizlet. You can correct every line before, and undo the import after.", opens: .importExport
            ),
            Item(
                icon: "character.bubble", title: "Translation by Apple",
                text: "Write a word in one of your two languages and get it in the other, on your device. Lists you import too. Free, but not always exact.",
                opens: .newWord, heading: "Complete a word"
            ),
            Item(
                icon: "square.and.pencil", title: "The AI completes cards",
                text: "You write the word, it adds the translation and an example. It can complete a whole stack too. 20 cards are free.", opens: .newWord, needs: .ai
            ),
            Item(icon: "book", title: "Dictionary", text: "Open the dictionary entry of a word: in its card, in a review or after an answer in Cram."),
            Item(
                icon: "square.3.layers.3d", title: "New stack from your words",
                text: "Choose words from any stacks and copy or move them into a new one.", opens: .newStack, heading: "Order"
            ),
            Item(
                icon: "gearshape", title: "Every stack has its own settings",
                text: "Languages, name, rules and export are in the settings of the stack, everything else in the settings of the app.", opens: .stackSettings
            )
        ]),
        Release(version: "1.9", items: [
            Item(icon: "envelope", title: "Write to the developer", text: "Questions and ideas are welcome. You find this in the settings.")
        ]),
        Release(version: "1.8", items: [
            Item(
                icon: "lock.iphone", title: "Your words on the Lock Screen",
                text: "Under the clock, above it, or as a number of words to review. Free.", opens: .lockScreen
            ),
            Item(icon: "rectangle.on.rectangle", title: "Live words", text: "A large card on the Lock Screen. The button “Next” shows the next word."),
            Item(
                icon: "square.grid.2x2", title: "New widgets",
                text: "A card that turns over and a countdown to your next review. Each widget has its own words."
            )
        ]),
        Release(version: "1.7", items: [
            Item(
                icon: "bolt.fill", title: "Cram",
                text: "Quizzes, pairs, letters, typing and more. The first three days are free, and the cards stay free.", opens: .practice
            ),
            Item(
                icon: "bookmark", title: "Word sets",
                text: "Collect words from any stacks into a set of your own: for Cram and for widgets. Find them in Stacks."
            ),
            Item(icon: "mic", title: "Your own voice", text: "Record how a word sounds and listen to it on the cards."),
            Item(icon: "stairs", title: "Ladder of repeats", text: "The statistics of a word show how far it has come. Tap a bar to move it."),
            Item(icon: "chart.bar", title: "Learned words", text: "A chart in Statistics shows how many words you learn each day."),
            Item(
                icon: "exclamationmark.circle", title: "Missed words",
                text: "After a review you see the words you missed and can practice them right away."
            ),
            Item(icon: "hand.tap", title: "Press and hold", text: "Hold a word in the list to review just this one.")
        ]),
        Release(version: "1.6", items: [
            Item(
                icon: "lightbulb", title: "Helpful hints",
                text: "The editor tells you when a word is already saved with another translation or the other way round."
            ),
            Item(icon: "textformat.abc.dottedunderline", title: "Spelling check", text: "Typos are underlined while you add a word."),
            Item(
                icon: "arrow.counterclockwise", title: "Repeats on time",
                text: "A word you forgot comes back as soon as its time is up, not at the end of the session."
            ),
            Item(
                icon: "rectangle.split.2x1", title: "Two windows on iPad", text: "Open Flipabulary twice: each window works on its own.", onlyPad: true
            ),
            Item(icon: "globe", title: "Your language everywhere", text: "Every screen and reminder now uses the language you choose in the app."),
            Item(
                icon: "bolt", title: "Faster and more reliable",
                text: "Large libraries open, import and merge without freezing, and many bugs are fixed."
            )
        ])
    ]

    /// True once after an update. New learners have the onboarding instead.
    static func shouldShow(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.string(forKey: seenKey) != version else { return false }
        guard defaults.bool(forKey: OnboardingStore.completedKey) else {
            markSeen(defaults: defaults)
            return false
        }
        return true
    }

    static func markSeen(defaults: UserDefaults = .standard) {
        defaults.set(version, forKey: seenKey)
    }
}

/// The newest version first; a swipe to the side or a tap on a number shows what an earlier one brought.
struct WhatsNewView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let open: (WhatsNew.Destination) -> Void
    @State private var version = WhatsNew.version

    var body: some View {
        VStack(spacing: 0) {
            header
            TabView(selection: $version) {
                ForEach(WhatsNew.releases) { release in page(release).tag(release.version) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            PrimaryActionButton(title: "Continue") { dismiss() }
                .accessibilityIdentifier("whatsNew.continue")
                .frame(maxWidth: 480)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
        }
        .background(AppColor.page.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What’s New")
                .font(AppFont.screenTitle())
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            // Five numbers in large type are wider than the screen.
            ViewThatFits(in: .horizontal) {
                numbers
                ScrollView(.horizontal) { numbers }.scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: 480, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .padding(.bottom, 12)
    }

    private var numbers: some View {
        HStack(spacing: 8) {
            ForEach(WhatsNew.releases) { release in number(release.version) }
        }
    }

    private func isOffered(_ item: WhatsNew.Item) -> Bool {
        switch item.needs {
        case .ai: app.services.topicSets.isOffered
        case .ownAI: app.services.topicSets.showsOwnAI
        case nil: !item.onlyPad || UIDevice.current.userInterfaceIdiom == .pad
        }
    }

    private func number(_ version: String) -> some View {
        let isChosen = version == self.version
        return Button { withAnimation { self.version = version } } label: {
            Text(verbatim: version)
                .font(AppFont.font(15, .semibold, upTo: 24))
                .foregroundStyle(isChosen ? AppColor.onAccent : AppColor.accentInk)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(isChosen ? AppColor.accentStrong : AppColor.accentSoft, in: .capsule)
                .padding(.vertical, 4)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("whatsNew.version.\(version)")
    }

    private func page(_ release: WhatsNew.Release) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                switch release.version {
                case "1.9":
                    WatchGuide()
                    WatchGuideHeading(title: "On the iPhone")
                case "2.0":
                    games
                case "1.8":
                    LockScreenDemo().frame(maxWidth: .infinity)
                default: EmptyView()
                }
                ForEach(offered(release)) { item in
                    if let heading = item.heading { WatchGuideHeading(title: heading) }
                    row(item)
                }
            }
            .frame(maxWidth: 480, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// A heading goes over to the next row when its own is not offered here.
    private func offered(_ release: WhatsNew.Release) -> [WhatsNew.Item] {
        var heading: LocalizedStringKey?
        return release.items.compactMap { item in
            var item = item
            heading = item.heading ?? heading
            guard isOffered(item) else { return nil }
            (item.heading, heading) = (heading, nil)
            return item
        }
    }

    private var games: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Eight games with your words")
                    .font(AppFont.font(20, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Try Memory right here. There are also word search, bingo, falling words and others.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GameTaste()
            TextLinkButton(title: "All games") {
                open(.games)
                dismiss()
            }
            .accessibilityIdentifier("whatsNew.games")
        }
    }

    private func row(_ item: WhatsNew.Item) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: item.icon)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(AppColor.accentStrong)
                .frame(width: 44, height: 44)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                Text(item.text)
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let destination = item.opens {
                    TextLinkButton(title: destination == .lockScreen ? "Set up" : "Try it now") {
                        open(destination)
                        dismiss()
                    }
                    .accessibilityIdentifier("whatsNew.open")
                }
            }
        }
        .accessibilityElement(children: item.opens == nil ? .combine : .contain)
    }
}
