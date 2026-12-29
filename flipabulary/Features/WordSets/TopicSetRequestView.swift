import SwiftUI

struct TopicSetRequestView: View {
    let close: () -> Void
    let send: () -> Void
    var isWorking = false
    let buy: () -> Void

    @Environment(AppEnvironment.self) private var app
    @FocusState private var isTyping: Bool
    @State private var choosing: Side?

    enum Side: String, Identifiable {
        case learned, translation
        var id: Self { self }
    }

    private var sets: TopicSets { app.services.topicSets }
    private var isWords: Bool { sets.request.kind == .words }

    var body: some View {
        @Bindable var sets = sets
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TopicSetHeader(close: close)
                ChoiceBar(
                    choices: TopicSetKind.allCases, selection: sets.request.kind,
                    title: { $0 == .words ? "Words" : "Phrases" }, accessibilityIdentifier: { "topic.kind.\($0.rawValue)" }
                ) { kind in
                    app.haptics.selection()
                    sets.request.kind = kind
                }
                topic($sets.request.topic)
                examples
                languages
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "Level")
                    ChoiceBar(
                        choices: TopicSetLevel.allCases, selection: sets.request.level,
                        title: \.title, accessibilityIdentifier: { "topic.level.\($0.rawValue)" }
                    ) { level in
                        app.haptics.selection()
                        sets.request.level = level
                    }
                }
                placeNote
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        .sheet(item: $choosing) { side in
            TopicLanguagePicker(
                title: side == .learned ? "Which language are you learning?" : "Which language for the translation?",
                chosen: side == .learned ? sets.request.learned : sets.request.translation
            ) { choose($0, for: side) }
                .environment(app)
        }
        .task { await sets.readLeft() }
    }

    /// Said here when the learner cannot choose the stack later.
    @ViewBuilder
    private var placeNote: some View {
        if let text = placeText {
            HStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up.fill")
                    .foregroundStyle(AppColor.accentStrong)
                    .accessibilityHidden(true)
                Text(verbatim: text)
                    .font(AppFont.font(13.5, .regular))
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("topic.place")
        }
    }

    private var placeText: String? {
        switch sets.place {
        case .open: return nil
        case .newStack: return L10n.text("Will be saved in a new stack")
        case .sameStack(let id):
            guard let stack = app.library.stack(id: id) else { return L10n.text("Will be saved in a new stack") }
            return L10n.format("Into the stack “%1$@”, without the %2$@ it already has", stack.displayName, L10n.format("%lld words", stack.cards.count))
        }
    }

    private var isMore: Bool { if case .sameStack = sets.place { true } else { false } }

    private func topic(_ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isWords ? "What should the words be about?" : "Which phrases do you need?")
                .font(AppFont.font(17, .bold))
                .foregroundStyle(AppColor.textPrimary)
            VStack(alignment: .trailing, spacing: 6) {
                TextField(
                    "", text: text,
                    prompt: Text(isWords ? "For example: hotel, restaurant, transport" : "For example: proverbs about money")
                        .foregroundStyle(AppColor.textMuted),
                    axis: .vertical
                )
                .font(AppFont.font(16, .regular))
                .foregroundStyle(AppColor.textPrimary)
                .lineLimit(3...6)
                .focused($isTyping)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .accessibilityLabel(Text(isWords ? "What should the words be about?" : "Which phrases do you need?"))
                .accessibilityIdentifier("topic.text")
                Text(verbatim: "\(text.wrappedValue.count) / \(TopicSetRequest.topicLimit)")
                    .font(AppFont.caption())
                    .monospacedDigit()
                    .foregroundStyle(AppColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .raisedSurface()
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
        }
        .onChange(of: text.wrappedValue) { _, new in
            if new.count > TopicSetRequest.topicLimit { text.wrappedValue = String(new.prefix(TopicSetRequest.topicLimit)) }
        }
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "For example")
            FlowLayout(spacing: 8) {
                ForEach(isWords ? ["At the airport", "In the kitchen", "Job interview"] : ["Proverbs", "Idioms", "Phrases for the hotel"], id: \.self) { example in
                    FilterChip(title: example, isSelected: false, action: {
                        app.haptics.selection()
                        sets.request.topic = L10n.text(example)
                    }, accessibilityIdentifier: "topic.example")
                }
            }
        }
    }

    private var languages: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupedSurface {
                SettingsRow(title: "I'm learning", value: sets.request.learned?.nameInLine() ?? L10n.text("Choose")) { choosing = .learned }
                    .accessibilityIdentifier("topic.learned")
                SettingsDivider()
                SettingsRow(title: "Translation", value: sets.request.translation?.nameInLine() ?? L10n.text("Choose")) { choosing = .translation }
                    .accessibilityIdentifier("topic.translation")
            }
        }
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            PrimaryActionButton(
                title: isWords ? (isMore ? "Get 20 more words" : "Get 20 words") : "Get up to 20 phrases", isEnabled: !sets.request.trimmedTopic.isEmpty,
                isWorking: isWorking, isQuietWhenDisabled: true
            ) {
                isTyping = false
                switch sets.request.problem {
                case .noLanguage: choosing = sets.request.learned == nil ? .learned : .translation
                case .sameLanguage: choosing = .translation
                case nil: send()
                default: break
                }
            }
            .accessibilityIdentifier("topic.get")
            if sets.request.problem == .sameLanguage {
                Text("The words and their translations need two different languages.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.danger)
                    .multilineTextAlignment(.center)
            }
            // Said before the set is spent, not after it.
            if !isWords {
                Text("A shorter list counts as one set too.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            if sets.isUsedUp {
                TextLinkButton(title: "The free sets are used up", action: buy)
                    .accessibilityIdentifier("topic.buy")
            } else {
                AILeftButton(text: leftText)
                    .accessibilityIdentifier("topic.left")
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(AppColor.page)
    }

    private var leftText: String { sets.leftText }

    /// Never the same language twice: the other row takes what this one had.
    private func choose(_ language: TopicLanguage, for side: Side) {
        sets.chose(language)
        var request = sets.request
        switch side {
        case .learned:
            if request.translation == language { request.translation = request.learned }
            request.learned = language
        case .translation:
            if request.learned == language { request.learned = request.translation }
            request.translation = language
        }
        sets.request = request
    }
}

extension TopicSets {
    var leftText: String {
        guard let left else { return L10n.text(isSubscribed ? "Up to 100 sets a month" : "The first three sets are free.") }
        return isSubscribed ? L10n.format("%lld sets left this month", left) : L10n.format("%lld of 3 free sets left", left)
    }
}

// MARK: - Languages

struct TopicLanguagePicker: View {
    let title: String
    let chosen: TopicLanguage?
    /// Kept with a stack or asked of the system: only languages with a code.
    var onlyListed = false
    let choose: (TopicLanguage) -> Void

    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var all: [(language: TopicLanguage, name: String, key: String)] = []
    @State private var isWriting = false
    @State private var typed = ""

    private static let common = ["en", "es", "fr", "de"].map(TopicLanguage.init(code:))

    private var found: [(language: TopicLanguage, name: String, key: String)] {
        let key = SearchNormalizer.normalize(search)
        return key.isEmpty ? all : all.filter { $0.key.contains(key) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                TopicSetHeader(title: title) { dismiss() }
                SearchField(placeholder: "Any language, for example Icelandic", text: $search, accessibilityIdentifier: "topic.language.search")
                if search.isEmpty {
                    let recent = app.services.topicSets.recentLanguages.filter { !onlyListed || $0.code != nil }
                    TitledGroup(title: recent.isEmpty ? "Often learned" : "Recent") {
                        rows((recent.isEmpty ? Self.common : recent).map { ($0, $0.name(), "") })
                    }
                }
                if !found.isEmpty {
                    TitledGroup(title: "All languages") { rows(found) }
                }
                if !onlyListed {
                    notInList
                    Text("In rare languages the AI makes more mistakes.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .pageBackground()
        .onAppear {
            all = TopicLanguage.all().map {
                // Found by its English name too.
                ($0, $0.name(), SearchNormalizer.normalize($0.name() + " " + $0.englishName))
            }
        }
        .alert("Language", isPresented: $isWriting) {
            TextField("Language", text: $typed)
            Button("Cancel", role: .cancel) {}
            Button("Done") { TopicLanguage(typed: typed).map(take) }
        }
    }

    private func rows(_ languages: [(language: TopicLanguage, name: String, key: String)]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(languages.enumerated()), id: \.element.language) { index, item in
                if index > 0 { SettingsDivider() }
                Button { take(item.language) } label: {
                    HStack {
                        Text(verbatim: item.name)
                            .font(AppFont.font(16, item.language == chosen ? .bold : .medium))
                            .foregroundStyle(AppColor.textPrimary)
                        Spacer(minLength: 8)
                        if item.language == chosen {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(AppColor.accentStrong)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item.language == chosen ? .isSelected : [])
                .accessibilityIdentifier("topic.language.\(item.language.code ?? "typed")")
            }
        }
    }

    private var notInList: some View {
        Button {
            typed = search
            isWriting = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "pencil")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppColor.accentStrong)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Not in the list?")
                        .font(AppFont.font(16, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("Write the language yourself")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .raisedSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("topic.language.other")
    }

    private func take(_ language: TopicLanguage) {
        app.haptics.selection()
        choose(language)
        dismiss()
    }
}
