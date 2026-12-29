import SwiftUI

// MARK: - What to fill in

struct StackFillSetupView: View {
    let name: String
    let missing: StackFillMissing
    let words: Int
    @Binding var parts: Set<StackFillPart>
    @Binding var learned: TopicLanguage?
    @Binding var translation: TopicLanguage?
    let begin: (Int) -> Void
    let subscribe: (Int) -> Void
    let forgetWords: () -> Void
    let close: () -> Void

    @Environment(AppEnvironment.self) private var app
    @State private var choosing: TopicSetRequestView.Side?
    @State private var asksToForget = false
    @State private var price: String?
    @State private var count = 0

    private var sets: TopicSets { app.services.topicSets }
    private var left: Int { sets.cardsLeft ?? (sets.isSubscribed ? TopicSets.cardsAMonth : TopicSets.freeCards) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: name + ", " + L10n.format("%lld cards", missing.total))
                    .font(AppFont.font(13, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                TitledGroup(title: "What to fill in") {
                    if words > 0 { row(.translation, "Translation", L10n.format("%lld new words have none", words)) }
                    ForEach([StackFillPart.example, .phonetic, .partOfSpeech], id: \.self) { part in
                        if let count = missing.counts[part] {
                            if part != firstPart { SettingsDivider(inset: 54) }
                            row(part, title(part), L10n.format("%lld cards have none", count))
                        }
                    }
                }
                TitledGroup(title: "Languages of the stack") {
                    SettingsRow(title: "Word", value: learned?.nameInLine() ?? L10n.text("Choose")) { choosing = .learned }
                        .accessibilityIdentifier("fill.language.word")
                    SettingsDivider()
                    SettingsRow(title: "Translation", value: translation?.nameInLine() ?? L10n.text("Choose")) { choosing = .translation }
                        .accessibilityIdentifier("fill.language.translation")
                }
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock")
                        .accessibilityHidden(true)
                    Text("Only empty fields are filled in. Your own text stays as it is.")
                }
                .font(AppFont.font(13, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .padding(.horizontal, 6)
                if count > left { shortage }
                if words > 0 {
                    TextLinkButton(title: "Remove the words without a translation") { asksToForget = true }
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("fill.forget")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            TopicSetHeader(title: "Complete the cards", close: close)
                .padding(.horizontal, 20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(AppColor.page)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) { actions }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background(AppColor.page)
        }
        .task { price = await sets.store.price() }
        .onChange(of: parts, initial: true) { recount() }
        .onChange(of: missing) { recount() }
        .onChange(of: words) { recount() }
        .alert("Remove the words without a translation?", isPresented: $asksToForget) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive, action: forgetWords)
        } message: {
            Text(verbatim: L10n.format("%lld words of the import will be gone. Your cards stay.", words))
        }
        .sheet(item: $choosing) { side in
            TopicLanguagePicker(
                title: side == .learned ? "Which language are you learning?" : "Which language for the translation?",
                chosen: side == .learned ? learned : translation, onlyListed: true
            ) { language in
                sets.chose(language)
                // Never the same language twice: the other one takes what this one had.
                switch side {
                case .learned:
                    if translation == language { translation = learned }
                    learned = language
                case .translation:
                    if learned == language { learned = translation }
                    translation = language
                }
            }
            .environment(app)
        }
    }

    private var firstPart: StackFillPart? {
        words > 0 ? .translation : StackFillPart.allCases.first { missing.counts[$0] != nil }
    }

    private func title(_ part: StackFillPart) -> String {
        switch part {
        case .translation: "Translation"
        case .example: "Example with translation"
        case .phonetic: "Transcription"
        case .partOfSpeech: "Part of speech"
        }
    }

    private func row(_ part: StackFillPart, _ title: String, _ detail: String) -> some View {
        let isOn = parts.contains(part)
        return Button {
            app.haptics.selection()
            if isOn { parts.remove(part) } else { parts.insert(part) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23))
                    .foregroundStyle(isOn ? AppColor.accentStrong : AppColor.textMuted.opacity(0.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.fieldValue())
                        .foregroundStyle(AppColor.textPrimary)
                    Text(verbatim: detail)
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
        .accessibilityIdentifier("fill.part.\(part.rawValue)")
    }

    private var shortage: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: sets.cardsLeftText)
                .font(AppFont.font(15, .bold))
                .foregroundStyle(AppColor.accentStrong)
            Text(verbatim: sets.isSubscribed
                ? L10n.format("New ones come on %@.", L10n.dayOfMonth(TopicSets.nextMonth))
                : L10n.text("The subscription has 500 cards in a month."))
                .font(AppFont.font(13, .regular))
                .foregroundStyle(AppColor.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var actions: some View {
        let now = min(count, left)
        if count == 0 || now > 0 {
            PrimaryActionButton(
                title: count > left ? L10n.format("Complete the first %lld", now) : L10n.format("Complete %lld cards", count), isEnabled: count > 0
            ) { withLanguages { begin(now) } }
            .accessibilityIdentifier("fill.begin")
        }
        if count > left, !sets.isSubscribed {
            let most = min(count, 500)
            let title = price.map { L10n.format("%1$lld with the subscription, %2$@ a month", most, $0) }
                ?? L10n.format("%lld with the subscription", most)
            Group {
                if now > 0 {
                    SecondaryActionButton(title: title) { withLanguages { subscribe(count) } }
                } else {
                    PrimaryActionButton(title: title) { withLanguages { subscribe(count) } }
                }
            }
            .accessibilityIdentifier("fill.subscribe")
        }
        if count > 0, let left = sets.cardsLeft, count <= left {
            Text(verbatim: L10n.format("After that %lld cards are left", left - count))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
        }
    }

    private func withLanguages(_ action: () -> Void) {
        guard let learned else { return choosing = .learned }
        guard let translation, translation != learned else { return choosing = .translation }
        action()
    }

    /// Cards that lack several texts count once.
    private func recount() {
        let chosen = parts.subtracting([.translation])
        count = missing.count(lacking: chosen) + (parts.contains(.translation) ? words : 0)
    }
}

// MARK: - The work

struct StackFillWorkView: View {
    let run: StackFillRun
    let name: String
    let stop: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TopicSetHeader(title: "Complete the cards", close: close)
            Text(verbatim: name)
                .font(AppFont.font(13, .regular))
                .foregroundStyle(AppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            ViewThatFits(in: .vertical) {
                wait(showsCards: true)
                wait(showsCards: false)
                ScrollView { wait(showsCards: false) }
            }
            VStack(spacing: 8) {
                PrimaryActionButton(title: "Close, let it work", action: close)
                    .accessibilityIdentifier("fill.close")
                SecondaryActionButton(title: run.doneCount > 0 ? "Stop at what is ready" : "Cancel", action: stop)
                    .accessibilityIdentifier("fill.stop")
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private func wait(showsCards: Bool) -> some View {
        VStack(spacing: 12) {
            Spacer(minLength: 16)
            if showsCards {
                TopicSetCards(words: run.waiting.prefix(StackFillRun.partSize).map(\.asked.word))
                    .padding(.bottom, 32)
            }
            Text(verbatim: L10n.format("%1$lld of %2$lld are done", run.doneCount, run.items.count))
                .font(AppFont.font(22, .bold))
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits([.isHeader, .updatesFrequently])
                .accessibilityIdentifier("fill.progress")
            ProgressView(value: Double(run.doneCount), total: Double(max(run.items.count, 1)))
                .tint(AppColor.accentStrong)
                .frame(maxWidth: 280)
                .accessibilityHidden(true)
            Text("You can close this and go on learning while the app is open. When everything is ready, I show the list.")
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
            Spacer(minLength: 16)
        }
    }
}

// MARK: - Looking through

struct StackFillListView: View {
    let stackID: UUID
    let run: StackFillRun
    let save: () -> Void
    let discard: () -> Void
    let close: () -> Void

    @Environment(AppEnvironment.self) private var app
    @State private var editing: StackFillRun.Item?
    @State private var asksToDiscard = false

    var body: some View {
        let ready = run.ready, failed = run.items.filter { !$0.isReady }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !ready.isEmpty {
                    GroupedSurface {
                        LazyVStack(spacing: 0) {
                            ForEach(ready) { item in
                                if item.id != ready.first?.id { SettingsDivider(inset: 48) }
                                row(item)
                            }
                        }
                    }
                }
                if !failed.isEmpty {
                    TitledGroup(title: "Without an answer") {
                        ForEach(failed) { item in
                            if item.id != failed.first?.id { SettingsDivider(inset: 16) }
                            failedRow(item)
                        }
                    }
                    Text("No card was used up for them. Tap a word to fill it in yourself.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        .fullScreenCover(item: $editing) { item in
            TopicLineEditor(draft: item.line.draft, isNew: !item.isReady, isWords: true) { draft in
                change(item.id) {
                    if let draft {
                        var line = TopicSetLine(draft)
                        // The transcription belongs to the old word.
                        if line.word != $0.line.word, line.phonetic == $0.line.phonetic { line.phonetic = "" }
                        $0.edited = line
                        $0.isChosen = true
                    } else {
                        $0.isChosen = false
                    }
                }
            }
            .environment(app)
        }
        .alert("Throw these texts away?", isPresented: $asksToDiscard) {
            Button("Cancel", role: .cancel) {}
            Button("Throw away", role: .destructive, action: discard)
        } message: {
            Text("The cards stay as they are. The cards used up do not come back.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            TopicSetHeader(title: run.parts == [.example] ? "Check the examples" : "Check the texts", close: close)
            AdaptiveRow {
                Text(verbatim: L10n.format("%lld cards", run.ready.count) + ", " + L10n.format("%lld chosen", run.chosen.count))
                    .font(AppFont.font(13, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .accessibilityIdentifier("fill.chosen")
                Spacer(minLength: 0)
                Button(run.chosen.isEmpty ? "Select all" : "Deselect all") {
                    let isOn = run.chosen.isEmpty
                    app.haptics.selection()
                    app.services.stackFills.change(stackID) { run in
                        for index in run.items.indices { run.items[index].isChosen = isOn }
                    }
                }
                .font(AppFont.font(13, .semibold))
                .foregroundStyle(AppColor.accentStrong)
                .buttonStyle(TapAreaStyle())
                .accessibilityIdentifier("fill.all")
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(AppColor.page)
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            Text("Written by the AI. If something is wrong, tap the card.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .multilineTextAlignment(.center)
            if run.chosen.isEmpty {
                SecondaryActionButton(title: "Throw away") { if run.ready.isEmpty { discard() } else { asksToDiscard = true } }
                    .accessibilityIdentifier("fill.discard")
            } else {
                PrimaryActionButton(title: L10n.format("Write into %lld cards", run.chosen.count), action: save)
                    .accessibilityIdentifier("fill.save")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(AppColor.page)
    }

    private func row(_ item: StackFillRun.Item) -> some View {
        let line = item.line
        let small = [line.phonetic, line.partOfSpeech].filter { !$0.isEmpty }.joined(separator: " · ")
        let showsSmall = item.isNew || run.parts.contains(.phonetic) || run.parts.contains(.partOfSpeech)
        return HStack(alignment: .top, spacing: 0) {
            Button {
                app.haptics.selection()
                change(item.id) { $0.isChosen.toggle() }
            } label: {
                Image(systemName: item.isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23))
                    .foregroundStyle(item.isChosen ? AppColor.accentStrong : AppColor.textMuted.opacity(0.5))
                    .frame(width: 48)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: line.word))
            .accessibilityAddTraits(item.isChosen ? [.isToggle, .isSelected] : .isToggle)
            .accessibilityIdentifier("fill.tick")
            VStack(alignment: .leading, spacing: 0) {
                Button { editing = item } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: line.word + " · " + line.translation)
                            .font(AppFont.font(14, item.isNew ? .bold : .regular))
                            .foregroundStyle(item.isNew ? AppColor.textPrimary : AppColor.textSecondary)
                        if !line.example.isEmpty, item.isNew || run.parts.contains(.example) {
                            Text(verbatim: line.example)
                                .font(AppFont.font(15, .semibold))
                                .foregroundStyle(AppColor.textPrimary)
                            Text(verbatim: line.exampleTranslation)
                                .font(AppFont.font(13, .regular))
                                .foregroundStyle(AppColor.textSecondary)
                        }
                        if showsSmall, !small.isEmpty {
                            Text(verbatim: small)
                                .font(AppFont.font(13, .regular))
                                .foregroundStyle(AppColor.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("fill.row")
                if item.edited == nil, item.meanings.count > 1 { meanings(item) }
            }
            .opacity(item.isChosen ? 1 : 0.5)
            .padding(.trailing, 14)
        }
    }

    /// The word alone may mean several things.
    private func meanings(_ item: StackFillRun.Item) -> some View {
        Menu {
            ForEach(Array(item.meanings.enumerated()), id: \.offset) { index, meaning in
                Button { change(item.id) { $0.chosen = index } } label: {
                    if index == item.chosen { Label(meaning.translation, systemImage: "checkmark") } else { Text(verbatim: meaning.translation) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: L10n.format("%lld meanings", item.meanings.count))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
            }
            .font(AppFont.font(13, .bold))
            .foregroundStyle(AppColor.accentStrong)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .padding(.top, -8)
        .accessibilityIdentifier("fill.meanings")
    }

    private func failedRow(_ item: StackFillRun.Item) -> some View {
        SettingsRow(
            title: item.asked.word, detail: item.suggestion.map { L10n.format("Maybe %@?", $0) } ?? L10n.text("The AI does not know this word")
        ) { editing = item }
        .accessibilityIdentifier("fill.failed")
    }

    private func change(_ id: UUID, _ change: (inout StackFillRun.Item) -> Void) {
        app.services.stackFills.change(stackID) { run in
            if let index = run.items.firstIndex(where: { $0.id == id }) { change(&run.items[index]) }
        }
    }
}

// MARK: - Done

struct StackFillDoneView: View {
    let result: StackFillResult
    let undo: () -> Void
    let cram: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                CircleIconButton(systemName: "xmark", accessibilityLabel: "Close", action: close)
            }
            .padding(.top, 6)
            .padding(.horizontal, 20)
            TopicSetNotice(icon: "checkmark", title: L10n.format("%lld cards are complete", result.count), text: text, content: {
                if !result.created.isEmpty || result.parts.contains(.example) {
                    HStack(spacing: 14) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(AppColor.accentStrong)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Cram has more to ask")
                                .font(AppFont.font(15, .bold))
                                .foregroundStyle(AppColor.textPrimary)
                            Text("“Fill in the word” and “Build the phrase” work with examples.")
                                .font(AppFont.font(12.5, .regular))
                                .foregroundStyle(AppColor.textSecondary)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .raisedSurface()
                }
            }, actions: {
                TextLinkButton(title: "Put it back as it was", action: undo)
                    .accessibilityIdentifier("fill.undo")
                SecondaryActionButton(title: "Cram these words", action: cram)
                    .accessibilityIdentifier("fill.cram")
                PrimaryActionButton(title: "Done", action: close)
                    .accessibilityIdentifier("fill.done")
            })
        }
    }

    private var text: String {
        let text = result.created.isEmpty ? L10n.text("Your reviews keep their places.") : L10n.format("%lld of them are new words.", result.created.count)
        guard result.leftOut > 0 else { return text }
        return text + " " + L10n.format("Changed meanwhile and left as they are: %lld.", result.leftOut)
    }
}
