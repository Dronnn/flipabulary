import SwiftUI

/// All games, and with which words they are played.
struct GamesView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var hall: GameHall?
    @State private var choosesWords = false
    @State private var showsPurchase = false

    private var access: PracticeAccess { app.services.practiceAccess }
    private var isLocked: Bool { access.isLocked }

    var body: some View {
        GeometryReader { box in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Games")
                        .font(AppFont.screenTitle())
                        .foregroundStyle(AppColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if let hall {
                        rows(hall)
                        if !isLocked, let days = access.freeDaysText {
                            Text(verbatim: L10n.format("Memory is always free. The other games: %@", L10n.inLine(days)))
                                .font(AppFont.caption())
                                .foregroundStyle(AppColor.textSecondary)
                        }
                        if hall.sizes != nil, !GameKind.allCases.contains(where: { hall.canPlay($0) && ($0 == .memory || !isLocked) }) { tooFew }
                        tiles(hall, width: min(box.size.width, 760) - 40)
                        if isLocked { offer }
                        Text("Games do not change the schedule of your cards.")
                            .font(AppFont.caption())
                            .foregroundStyle(AppColor.textSecondary)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                if hall == nil {
                    hall = GameHall(app: app, picked: app.router.gameWords)
                } else if let words = app.router.gameWords {
                    hall?.play(with: words)
                } else {
                    hall?.reload()
                }
                app.router.gameWords = nil
                // The cover of a game has the whole window.
                hall?.room = GameRoom.of(CGSize(width: box.size.width, height: box.size.height + box.safeAreaInsets.top * 0.4), isLarge: typeSize.isAccessibilitySize)
            }
        }
        .pageBackground()
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $choosesWords) { if let hall { NavigationStack { GameWordsView(hall: hall) } } }
        .fullScreenCover(isPresented: $showsPurchase) { PracticePurchaseView {} }
        .onLibraryChange { hall?.reload() }
        .task { await access.refresh() }
    }

    private func rows(_ hall: GameHall) -> some View {
        GroupedSurface {
            Button { choosesWords = true } label: { row("square.3.layers.3d", "Which words", hall.choiceText) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("games.words")
            let count = app.services.games.results.count
            if count > 0 {
                SettingsDivider(inset: 50)
                Button { app.router.push(.gameResults) } label: { row("star.fill", "Results", L10n.format("%lld games", count)) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("games.results")
            }
        }
    }

    private func row(_ icon: String, _ title: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(AppColor.accentInk).frame(width: 22).accessibilityHidden(true)
            AdaptiveRow {
                Text(title).font(AppFont.font(16, .medium)).foregroundStyle(AppColor.textPrimary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 6) }
                Text(verbatim: value).font(AppFont.font(13, .medium)).foregroundStyle(AppColor.textSecondary).multilineTextAlignment(.trailing)
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppColor.textMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var offer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your free days are over").font(AppFont.font(17, .bold)).foregroundStyle(AppColor.textPrimary)
            Text("Memory stays free. The other seven games come together with Cram: one purchase opens both.")
                .font(AppFont.font(14, .regular)).foregroundStyle(AppColor.textSecondary)
            Button { showsPurchase = true } label: {
                Text("What is in it and what it costs").font(AppFont.font(14, .bold)).foregroundStyle(AppColor.onAccent)
                    .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 44).background(AppColor.accentStrong, in: Capsule())
            }
            .buttonStyle(GamePressStyle())
            .padding(.top, 4)
            .accessibilityIdentifier("games.offer")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var tooFew: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("There are not enough words yet").font(AppFont.font(16, .bold)).foregroundStyle(AppColor.textPrimary)
            Text(isLocked ? "Memory needs four words with translations." : "Three words with translations are enough for the first game.").font(AppFont.font(14, .regular)).foregroundStyle(AppColor.textSecondary)
            HStack(spacing: 18) {
                Button("Choose words") { choosesWords = true }
                Button("Add a word") { app.router.presentEditor(.new(stackID: nil)) }
            }
            .font(AppFont.font(14.5, .bold))
            .foregroundStyle(AppColor.accentStrong)
            .buttonStyle(TapAreaStyle())
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func tiles(_ hall: GameHall, width: CGFloat) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : width > 620 ? 4 : 2
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
            ForEach(GameKind.allCases) { kind in
                GameTile(
                    kind: kind, canPlay: hall.sizes == nil || hall.canPlay(kind), isLocked: isLocked && kind != .memory, isFree: isLocked && kind == .memory,
                    store: app.services.games
                ) {
                    if isLocked, kind != .memory { showsPurchase = true } else { app.router.game = GameLaunch(kind: kind, hall: hall) }
                }
            }
        }
    }
}

private struct GameTile: View {
    let kind: GameKind
    let canPlay: Bool
    let isLocked: Bool
    let isFree: Bool
    let store: GameStore
    let action: () -> Void

    var body: some View {
        let palette = kind.palette
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                GamePicture(kind: kind)
                    .opacity(canPlay ? 1 : 0.4)
                    .frame(maxWidth: .infinity, minHeight: 104)
                Text(LocalizedStringKey(kind.title))
                    .font(AppFont.font(16.5, .bold))
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                line(palette)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, minHeight: 178, alignment: .topLeading)
            .background(palette.tile.opacity(canPlay ? 1 : 0.55), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isLocked {
                    Image(systemName: "lock.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(palette.ink)
                        .frame(width: 28, height: 28).background(GamePalette.piece, in: Circle()).padding(10)
                        .accessibilityLabel("Not purchased")
                } else if isFree {
                    Text("Free").font(AppFont.font(12, .bold, upTo: 16)).foregroundStyle(palette.text)
                        .padding(.horizontal, 12).padding(.vertical, 5).background(GamePalette.piece, in: Capsule()).padding(10)
                }
            }
            .pieceShadow(canPlay)
        }
        .buttonStyle(GamePressStyle())
        .disabled(!canPlay && !isLocked)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("games." + kind.rawValue)
    }

    @ViewBuilder
    private func line(_ palette: GamePalette) -> some View {
        let results = store.results(of: kind)
        if !canPlay {
            note(L10n.format("Needs %lld words", kind.leastWords), palette)
        } else if let last = results.last {
            HStack(spacing: 6) {
                GameStars(count: store.bestStars(of: kind), palette: palette, size: 12)
                Spacer(minLength: 0)
                if let record = store.record(of: kind, size: last.size) {
                    note(kind.text(of: record.value, size: record.size), palette).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        } else {
            note(L10n.text(kind.teaser), palette)
        }
    }

    private func note(_ text: String, _ palette: GamePalette) -> Text {
        Text(verbatim: text).font(AppFont.font(12.5, .medium)).foregroundStyle(canPlay ? palette.text : AppColor.textPrimary)
    }
}

/// Several stacks, sets and lists together.
struct GameWordsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let hall: GameHall
    @State private var choice = GameChoice()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let library = hall.library {
                    group(nil, [.all], library)
                    group("My stacks", app.library.stacks().map { .stack($0.id) }.filter { !library.cards(in: $0).isEmpty }, library)
                    group("My word sets", library.sets.map { .wordSet($0.id) }, library)
                    group("Special", [.difficult, .mistakes], library)
                    Text("Every stack gives about the same number of words.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .padding(.top, 4)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationTitle("Which words")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .safeAreaInset(edge: .bottom) {
            let count = hall.cards(in: choice.scopes).count
            PrimaryActionButton(title: L10n.format("Take %lld words", count), isEnabled: count > 0) {
                hall.choose(choice)
                dismiss()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .background(AppColor.page)
            .accessibilityIdentifier("games.take")
        }
        .onAppear { choice = hall.choice }
    }

    @ViewBuilder
    private func group(_ title: String?, _ scopes: [PracticeScope], _ library: PracticeLibrary) -> some View {
        if !scopes.isEmpty {
            if let title { SectionHeader(title: title).padding(.top, 10) }
            GroupedSurface {
                ForEach(Array(scopes.enumerated()), id: \.element) { index, scope in
                    let isChosen = choice.scopes.contains(scope), isEmpty = library.cards(in: scope).isEmpty
                    if index > 0 { SettingsDivider(inset: 64) }
                    Button {
                        app.haptics.selection()
                        choice.toggle(scope)
                    } label: {
                        PracticeScopeRow(scope: scope, library: library, accessory: .none)
                            .overlay(alignment: .trailing) {
                                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(isChosen ? AppColor.accentStrong : AppColor.divider)
                                    .padding(.trailing, 14)
                            }
                            .opacity(isEmpty ? 0.5 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(isEmpty && !isChosen)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                    .accessibilityIdentifier("games.scope")
                }
            }
        }
    }
}
