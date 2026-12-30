import SwiftUI

extension LibraryCollection {
    var icon: String {
        switch self {
        case .first: "sparkle"
        case .spoken: "text.bubble"
        case .a1, .a1b, .a2, .a2b, .b1, .b1b, .b2, .b2b: ""
        case .cafe: "cup.and.saucer"
        case .shopping: "bag"
        case .airport: "airplane"
        case .hotel: "key"
        case .health: "cross.case"
        case .office: "briefcase"
        case .school: "graduationcap"
        case .online: "iphone"
        case .talk: "bubble.left.and.bubble.right"
        case .family: "person.2"
        case .home: "house"
        case .food: "fork.knife"
        case .body: "figure.arms.open"
        case .clothes: "tshirt"
        case .town: "building.2"
        case .nature: "leaf"
        case .animals: "pawprint"
        case .jobs: "wrench.and.screwdriver"
        case .time: "calendar"
        case .feelings: "heart"
        case .hobbies: "soccerball"
        case .verbs: "figure.run"
        case .things: "cube"
        case .adjectives: "sun.max"
        case .questions: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .first, .questions, .health, .home, .jobs: AppColor.sun
        case .spoken, .cafe, .online, .family, .time: AppColor.peach
        case .a1, .a1b, .shopping, .talk, .food, .feelings: AppColor.mint
        case .a2, .a2b, .airport, .clothes: AppColor.blue
        case .b1, .b1b, .hotel, .town, .hobbies: AppColor.lavender
        case .verbs, .school, .nature: AppColor.periwinkle
        case .things, .animals: AppColor.olive
        case .b2, .b2b, .adjectives, .office, .body: AppColor.pink
        }
    }

    var countText: String { L10n.format("%lld words", entries.count) }
}

/// Like a store in which everything is free: English words, ready to be learned.
struct LibraryView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Collections whose words are all there.
    @State private var owned: Set<LibraryCollection> = []

    private var language: TopicLanguage? { app.libraryLanguage }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Ready English words")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                languageRows
                first
                wide(.spoken)
                group("By level", LibraryCollection.levels, columns: sizeClass == .regular ? 4 : 2)
                group("By situation", LibraryCollection.situations)
                group("By topic", LibraryCollection.topics)
                group("By kind of word", LibraryCollection.kinds, columns: sizeClass == .regular ? 4 : 2)
                Text("Levels follow the CEFR-J list. The examples are ours.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.large)
        .onAppear(perform: compare)
        .onLibraryChange(perform: compare)
    }

    /// What is learned and into which language: two rows alike. The Library has only English to learn so far.
    private var languageRows: some View {
        VStack(spacing: 0) {
            Menu {
                Button {} label: { Label(AppLanguage.english.nativeName, systemImage: "checkmark") }
            } label: {
                languageRow("character.book.closed", "I'm learning", AppLanguage.english.nativeName, arrow: "chevron.up.chevron.down")
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("library.learned")
            SettingsDivider(inset: 48)
            Button { app.router.push(.libraryLanguage(nil)) } label: {
                languageRow("globe", "Translation", language?.libraryName, arrow: "chevron.right")
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("library.language")
        }
        .raisedSurface()
    }

    private func languageRow(_ icon: String, _ title: LocalizedStringKey, _ value: String?, arrow: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 22)
                .accessibilityHidden(true)
            AdaptiveRow {
                Text(title)
                    .font(AppFont.font(16.5, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                Spacer(minLength: 8)
                Text(verbatim: value ?? L10n.text("Choose a language"))
                    .font(AppFont.font(15, value == nil ? .bold : .medium))
                    .foregroundStyle(value == nil ? AppColor.accentStrong : AppColor.textSecondary)
                    .multilineTextAlignment(.trailing)
            }
            Image(systemName: arrow)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .frame(width: 14)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private var first: some View {
        Button { open(.first) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start here")
                        .font(AppFont.sectionLabel())
                        .textCase(.uppercase)
                        .foregroundStyle(AppColor.textPrimary)
                    Text(verbatim: LibraryCollection.first.name)
                        .font(AppFont.font(24, .bold, relativeTo: .title2))
                        .foregroundStyle(AppColor.textPrimary)
                    Text("The 30 words you need most")
                        .font(AppFont.font(14, .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(owned.contains(.first) ? "Saved" : "Open")
                        .font(AppFont.font(14, .bold))
                        .foregroundStyle(AppColor.onAccent)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 4)
                        .frame(minHeight: 36)
                        .background(AppColor.accentStrong, in: Capsule())
                        .padding(.top, 8)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if !dynamicTypeSize.isAccessibilitySize { cards }
            }
            .padding(18)
            .background(LibraryCollection.first.color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.first")
    }

    private var cards: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppColor.surface.opacity(0.6))
                .frame(width: 66, height: 84)
                .offset(x: 14, y: -10)
            VStack(spacing: 4) {
                Text(verbatim: "hello")
                    .font(AppFont.font(15, .bold, upTo: 18))
                    .foregroundStyle(AppColor.textPrimary)
                if let translation = language.flatMap(LibraryCatalog.translations)?["first.hello"] {
                    Text(verbatim: translation)
                        .font(AppFont.font(11.5, .medium, upTo: 14))
                        .foregroundStyle(AppColor.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(4)
            .frame(width: 66, height: 84)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: AppColor.shadow.opacity(0.14), radius: 10, y: 6)
        }
        .padding(.trailing, 18)
        .accessibilityHidden(true)
    }

    private func wide(_ collection: LibraryCollection) -> some View {
        Button { open(collection) } label: {
            HStack(spacing: 14) {
                sign(collection)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: collection.name)
                        .font(AppFont.font(16.5, .bold))
                        .foregroundStyle(AppColor.textPrimary)
                    Text(verbatim: L10n.format("%lld for every day", collection.entries.count))
                        .font(AppFont.font(13, .medium))
                        .foregroundStyle(AppColor.textPrimary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if owned.contains(collection) { done } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityHidden(true)
                }
            }
            .padding(14)
            .background(collection.color, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.\(collection.id)")
    }

    private func group(_ title: String, _ collections: [LibraryCollection], columns: Int = 3) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title)
            if dynamicTypeSize.isAccessibilitySize {
                ForEach(collections, content: tile)
            } else {
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(Array(stride(from: 0, to: collections.count, by: columns)), id: \.self) { start in
                        GridRow { ForEach(collections[start..<min(start + columns, collections.count)], content: tile) }
                    }
                }
            }
        }
        .padding(.top, 10)
    }

    private func tile(_ collection: LibraryCollection) -> some View {
        Button { open(collection) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top) {
                    sign(collection)
                    Spacer(minLength: 0)
                    if owned.contains(collection) { done }
                }
                Spacer(minLength: 12)
                Text(verbatim: collection.name)
                    .font(AppFont.font(14.5, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)
                    .minimumScaleFactor(0.7)
                Text(verbatim: collection.countText)
                    .font(AppFont.font(12.5, .medium))
                    .foregroundStyle(AppColor.textPrimary)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 118, maxHeight: .infinity, alignment: .leading)
            .background(collection.color, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.\(collection.id)")
    }

    private func sign(_ collection: LibraryCollection) -> some View {
        Group {
            if let level = collection.level {
                Text(verbatim: level).font(AppFont.font(14, .bold, upTo: 17))
            } else {
                Image(systemName: collection.icon).font(.system(size: 17, weight: .medium)).accessibilityHidden(true)
            }
        }
        .foregroundStyle(AppColor.textPrimary)
        .frame(width: 38, height: 38)
        .background(AppColor.surface.opacity(0.75), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var done: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 21))
            .foregroundStyle(AppColor.success)
            .accessibilityLabel("Saved")
    }

    private func open(_ collection: LibraryCollection) {
        app.haptics.selection()
        // The language is asked for once, and the way goes on.
        app.router.push(language == nil ? .libraryLanguage(collection) : .libraryCollection(collection))
    }

    private func compare() {
        let words = Set(app.library.savedPairs.map(\.word))
        owned = Set(LibraryCollection.allCases.filter { $0.entries.allSatisfy { words.contains(SearchNormalizer.normalize($0.word)) } })
    }
}

extension TopicLanguage {
    /// Its own name, as in the settings.
    var libraryName: String {
        if self == LibraryCatalog.english { return L10n.text("Explained in English") }
        return LibraryCatalog.languages.first { TopicLanguage(code: $0.rawValue) == self }?.nativeName ?? name()
    }
}

extension AppEnvironment {
    /// Chosen, or that of the app. Nothing is guessed for an app in English.
    var libraryLanguage: TopicLanguage? {
        if let chosen = preferences.preferences.libraryLanguage { return chosen }
        let own = TopicLanguage(code: OnboardingSample.interfaceLanguage.rawValue)
        return own == LibraryCatalog.english ? nil : own
    }
}

// MARK: - Language

struct LibraryLanguageView: View {
    /// Opened next.
    let next: LibraryCollection?

    @Environment(AppEnvironment.self) private var app
    @State private var showsAll = false

    private var chosen: TopicLanguage? { app.libraryLanguage }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("The English words are translated into this language.")
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                GroupedSurface {
                    ForEach(LibraryCatalog.languages) { language in
                        row(TopicLanguage(code: language.rawValue), language.nativeName)
                        if language != LibraryCatalog.languages.last { SettingsDivider(inset: 16) }
                    }
                }
                GroupedSurface {
                    if let chosen, chosen != LibraryCatalog.english, !isListed(chosen) {
                        row(chosen, chosen.name())
                        SettingsDivider(inset: 16)
                    }
                    SettingsRow(title: "Another language", detail: "Apple translates right on this device.") { showsAll = true }
                        .accessibilityIdentifier("library.language.other")
                }
                GroupedSurface {
                    row(LibraryCatalog.english, L10n.text("Without a translation"), detail: "Short explanations in simple English.")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("Translation language")
        .navigationBarTitleDisplayMode(.large)
        .fullScreenCover(isPresented: $showsAll) {
            TopicLanguagePicker(title: "Another language", chosen: chosen, onlyListed: true) { choose($0) }
                .environment(app)
        }
    }

    private func isListed(_ language: TopicLanguage) -> Bool {
        LibraryCatalog.languages.contains { TopicLanguage(code: $0.rawValue) == language }
    }

    private func row(_ language: TopicLanguage, _ name: String, detail: String? = nil) -> some View {
        Button { choose(language) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(AppFont.font(17, language == chosen ? .bold : .medium))
                        .foregroundStyle(AppColor.textPrimary)
                    if let detail {
                        Text(LocalizedStringKey(detail))
                            .font(AppFont.caption())
                            .foregroundStyle(AppColor.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if language == chosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppColor.accentStrong)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(language == chosen ? .isSelected : [])
        .accessibilityIdentifier("library.language.\(language.code ?? "")")
    }

    private func choose(_ language: TopicLanguage) {
        app.haptics.selection()
        app.preferences.preferences.libraryLanguage = language
        // This page is on top, also under the full list.
        _ = app.router.path.popLast()
        if let next { app.router.push(.libraryCollection(next)) }
    }
}
