import SwiftUI

/// How often was played, how well, and which words are hard in the games.
struct GameResultsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown: GameKind?
    @State private var asksToClear = false

    private var store: GameStore { app.services.games }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Results")
                    .font(AppFont.screenTitle())
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                week
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    fact(store.results.count.formatted(.number.locale(L10n.locale)), "games")
                    fact(store.words.count.formatted(.number.locale(L10n.locale)), "words in games")
                    if let share { fact(L10n.percent(share), "known at once") }
                }
                if !played.isEmpty {
                    SectionHeader(title: "Games").padding(.top, 6)
                    GroupedSurface {
                        ForEach(Array(played.enumerated()), id: \.element) { index, kind in
                            if index > 0 { SettingsDivider(inset: 74) }
                            Button { shown = kind } label: { row(kind) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("results." + kind.rawValue)
                        }
                    }
                }
                hard
                Text("Games are counted apart from reviews and Cram.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                if !store.results.isEmpty {
                    Button("Clear the results of the games") { asksToClear = true }
                        .font(AppFont.font(14, .semibold))
                        .foregroundStyle(AppColor.danger)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .pageBackground()
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shown) { kind in GameHistoryView(kind: kind, store: store) }
        .confirmationDialog("Clear all results, stars and records of the games?", isPresented: $asksToClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { store.clear() }
        } message: { Text("Your cards and their progress stay as they are.") }
    }

    private var played: [GameKind] { GameKind.allCases.filter { !store.results(of: $0).isEmpty } }

    private var share: Double? {
        let asked = store.words.values.reduce(0) { $0 + $1.asked }
        return asked == 0 ? nil : Double(store.words.values.reduce(0) { $0 + $1.known }) / Double(asked)
    }

    private func fact(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 4) {
            Text(verbatim: value).font(AppFont.font(24, .bold, relativeTo: .title2)).foregroundStyle(AppColor.textPrimary).monospacedDigit()
            Text(title).font(AppFont.font(12, .medium)).foregroundStyle(AppColor.textSecondary).multilineTextAlignment(.center)
        }
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 84)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Seven days, the last one is today. An empty day is only empty.
    private var week: some View {
        let calendar = app.library.maintenance.calendar, today = calendar.startOfDay(for: .now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let counts = days.map { day in store.results.count { calendar.isDate($0.date, inSameDayAs: day) } }, most = max(1, counts.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: L10n.format("%lld games in the last seven days", counts.reduce(0, +)))
                .font(AppFont.font(15, .bold)).foregroundStyle(AppColor.textPrimary)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(zip(days, counts)), id: \.0) { day, count in
                    VStack(spacing: 5) {
                        Text(verbatim: count > 0 ? count.formatted() : " ").font(AppFont.font(11.5, .bold, upTo: 15)).foregroundStyle(AppColor.accentInk)
                        RoundedRectangle(cornerRadius: 7).fill(count > 0 ? AppColor.accentStrong : AppColor.accentSoft)
                            .frame(height: count > 0 ? 14 + 42 * CGFloat(count) / CGFloat(most) : 8)
                        Text(verbatim: day.formatted(.dateTime.weekday(.abbreviated).locale(L10n.locale)))
                            .font(AppFont.font(11.5, .medium, upTo: 15)).foregroundStyle(AppColor.textSecondary).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: day.formatted(.dateTime.weekday(.wide).locale(L10n.locale)) + ", " + L10n.format("%lld games", count)))
                }
            }
        }
        .padding(16)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func row(_ kind: GameKind) -> some View {
        let results = store.results(of: kind), record = results.last.flatMap { store.record(of: kind, size: $0.size) }
        return HStack(spacing: 12) {
            GamePicture(kind: kind, height: 26).frame(width: 50, height: 46)
                .background(kind.palette.tile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            AdaptiveRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(kind.title)).font(AppFont.font(15.5, .bold)).foregroundStyle(AppColor.textPrimary)
                    Text(verbatim: L10n.format("%lld games", results.count)).font(AppFont.font(12.5, .regular)).foregroundStyle(AppColor.textSecondary)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 5) {
                    GameStars(count: store.bestStars(of: kind), palette: kind.palette, size: 12)
                    if let record { Text(verbatim: kind.text(of: record.value, size: record.size)).font(AppFont.font(12.5, .bold)).foregroundStyle(kind.palette.ink) }
                }
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(AppColor.textMuted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var hardWords: [(card: VocabularyCard, tally: GameWordTally)] {
        store.words.filter(\.value.isHard)
            .sorted { Double($0.value.known) / Double($0.value.asked) < Double($1.value.known) / Double($1.value.asked) }
            .prefix(30).compactMap { id, tally in app.library.card(id: id).map { ($0, tally) } }
    }

    @ViewBuilder
    private var hard: some View {
        let words = hardWords
        if !words.isEmpty {
            SectionHeader(title: "Hard in games").padding(.top, 6)
            GroupedSurface {
                ForEach(words.prefix(8), id: \.card.id) { word in
                    AdaptiveRow {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: word.card.word).font(AppFont.font(15.5, .bold)).foregroundStyle(AppColor.textPrimary)
                            Text(verbatim: word.card.translation).font(AppFont.font(13, .regular)).foregroundStyle(AppColor.textSecondary)
                        }
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 6) }
                        Text(verbatim: L10n.format("known %lld of %lld", word.tally.known, word.tally.asked)).font(AppFont.font(12.5, .medium)).foregroundStyle(AppColor.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                    .onTapGesture { app.router.presentEditor(.edit(word.card.id)) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    SettingsDivider(inset: 16)
                }
                Button {
                    app.router.gameWords = words.map(\.card.id)
                    app.router.path = [.games]
                } label: {
                    Text("Play with these words").font(AppFont.font(14.5, .bold)).foregroundStyle(AppColor.accentInk)
                        .frame(maxWidth: .infinity, minHeight: 46).background(AppColor.accentSoft, in: Capsule())
                }
                .buttonStyle(GamePressStyle())
                .padding(12)
                .accessibilityIdentifier("results.play")
            }
        }
    }
}

/// One game: the record, the last results, the stars.
private struct GameHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    let kind: GameKind
    let store: GameStore
    @State private var size: Int?

    private var palette: GamePalette { kind.palette }
    private var all: [GameResult] { store.results(of: kind) }
    private var sizes: [Int] { Set(all.map(\.size)).sorted() }
    private var chosen: Int { size ?? all.last?.size ?? 0 }
    private var results: [GameResult] { all.filter { $0.size == chosen } }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                GamePicture(kind: kind, height: 76, moves: true).padding(.top, 24)
                Text(LocalizedStringKey(kind.title)).font(AppFont.font(24, .bold, relativeTo: .title2)).foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if sizes.count > 1 {
                    Picker("Size", selection: Binding(get: { chosen }, set: { size = $0 })) {
                        ForEach(sizes, id: \.self) { Text(verbatim: kind.sizeText($0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .tint(palette.ink)
                }
                facts
                chart
                stars
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(palette.ground.ignoresSafeArea())
        .overlay(alignment: .topTrailing) { GameIconButton(icon: "xmark", label: "Close", palette: palette) { dismiss() }.padding(16) }
    }

    private var facts: some View {
        let record = store.record(of: kind, size: chosen), average = results.map(\.value).reduce(0, +) / Double(max(1, results.count))
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            fact(record.map { kind.number($0.value) } ?? "-", "record", isMain: true)
            fact(results.last.map { kind.number($0.value) } ?? "-", "last time")
            fact(kind.number(average.rounded(kind == .pairs ? .toNearestOrEven : .toNearestOrAwayFromZero)), "on average")
            fact(results.count.formatted(.number.locale(L10n.locale)), "games")
        }
    }

    private func fact(_ value: String, _ title: LocalizedStringKey, isMain: Bool = false) -> some View {
        VStack(spacing: 3) {
            Text(verbatim: value).font(AppFont.font(23, .bold, relativeTo: .title2)).foregroundStyle(isMain ? palette.ink : AppColor.textPrimary).monospacedDigit()
            Text(title).font(AppFont.font(12.5, .medium)).foregroundStyle(AppColor.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, minHeight: 80)
        .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var chart: some View {
        let last = Array(results.suffix(10)), most = max(1, last.map(\.value).max() ?? 1), best = store.record(of: kind, size: chosen)?.id
        return VStack(alignment: .leading, spacing: 10) {
            Text("The last games").font(AppFont.font(15, .bold)).foregroundStyle(AppColor.textPrimary)
            Text(kind.fewerIsBetter ? "Lower is better" : "Higher is better").font(AppFont.font(12.5, .regular)).foregroundStyle(AppColor.textSecondary)
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(last) { result in
                    VStack(spacing: 4) {
                        Text(verbatim: kind == .pairs ? String(Int(result.value.rounded())) : kind.number(result.value))
                            .font(AppFont.font(11, .bold, upTo: 13)).foregroundStyle(palette.text).lineLimit(1).minimumScaleFactor(0.5)
                        RoundedRectangle(cornerRadius: 7).fill(result.id == best ? palette.ink : palette.tile)
                            .frame(maxWidth: 34)
                            .frame(height: 10 + 100 * CGFloat(result.value / most))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: result.date.formatted(.dateTime.day().month().locale(L10n.locale)) + ", " + kind.text(of: result.value, size: result.size)))
                }
            }
            .frame(minHeight: 130, alignment: .bottom)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var stars: some View {
        let counts = [3, 2, 1].map { number in results.count { $0.stars == number } }, most = max(1, counts.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Stars").font(AppFont.font(15, .bold)).foregroundStyle(AppColor.textPrimary)
            ForEach(Array(counts.enumerated()), id: \.offset) { index, count in
                HStack(spacing: 14) {
                    GameStars(count: 3 - index, palette: palette, size: 14)
                    GeometryReader { box in
                        Capsule().fill(palette.tile).frame(width: count == 0 ? 0 : max(12, box.size.width * CGFloat(count) / CGFloat(most)))
                    }
                    .frame(height: 12)
                    Text(verbatim: count.formatted()).font(AppFont.font(13.5, .bold, upTo: 20)).foregroundStyle(palette.text).frame(minWidth: 24, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .background(GamePalette.piece, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// In the statistics of one word.
struct GameWordStatistics: View {
    let tally: GameWordTally

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "In games")
            GroupedSurface {
                if tally.asked > 0 {
                    row("checkmark", AppColor.success, "Known at once", tally.known.formatted())
                    SettingsDivider(inset: 48)
                    row("arrow.counterclockwise", AppColor.danger, "Needed another try", tally.retried.formatted())
                    SettingsDivider(inset: 48)
                }
                if tally.helped > 0 {
                    row("questionmark", AppColor.accentInk, "With help", tally.helped.formatted())
                    SettingsDivider(inset: 48)
                }
                if tally.met > 0 {
                    row("eye", AppColor.accentInk, "Met in Memory and Word search", tally.met.formatted())
                    SettingsDivider(inset: 48)
                }
                row("gamecontroller", AppColor.accentInk, "Last time", tally.last.formatted(.dateTime.day().month().locale(L10n.locale)) + ", " + L10n.text(tally.kind.title))
            }
            Text("Games do not change the schedule of your cards.").font(AppFont.caption()).foregroundStyle(AppColor.textSecondary)
        }
        .accessibilityIdentifier("statistics.games")
    }

    private func row(_ icon: String, _ color: Color, _ title: LocalizedStringKey, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(color).frame(width: 20).accessibilityHidden(true)
            AdaptiveRow {
                Text(title).font(AppFont.font(15, .medium)).foregroundStyle(AppColor.textPrimary)
                Spacer(minLength: 6)
                Text(verbatim: value).font(AppFont.font(14.5, .bold)).foregroundStyle(AppColor.textPrimary).multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
