#if DEBUG
import SwiftUI
import WidgetKit

/// Lock Screen and Home Screen with the real widgets for App Store pictures: `-StoreStage lock|live|home` with `-StoreDemo`.
struct StoreStage: View {
    @Environment(AppEnvironment.self) private var app
    let name: String
    @State private var snapshot: WidgetSnapshot?

    var body: some View {
        GeometryReader { place in
            // An iPad draws its widgets larger.
            let zoom: CGFloat = place.size.width > 900 ? 1.3 : 1
            let room = CGSize(width: place.size.width / zoom, height: place.size.height / zoom)
            if let snapshot, let main = snapshot.stacks.first(where: { $0.id == snapshot.defaultStackID }) ?? snapshot.stacks.first {
                Group {
                    if name == "home" {
                        StoreHomeScreen(snapshot: snapshot, stack: main, room: room)
                    } else {
                        StoreLockScreen(snapshot: snapshot, stack: main, isDark: name == "live", room: room)
                    }
                }
                .frame(width: room.width, height: room.height)
                .scaleEffect(zoom, anchor: .topLeading)
            }
        }
        .background { StoreWallpaper(isDark: name == "live").ignoresSafeArea() }
        .preferredColorScheme(.dark)
        // The Lock Screen shows its big clock only.
        .statusBarHidden(name != "home")
        .task { snapshot = try? await app.maintenance.buildSnapshot().get() }
    }
}

private struct StoreWallpaper: View {
    let isDark: Bool

    var body: some View {
        let colors = isDark ? ["#141B2E", "#33304A", "#5C4650"] : ["#2E3A5C", "#7A6A86", "#D9A58A"]
        LinearGradient(colors: colors.map { Color(light: $0, dark: $0) }, startPoint: .top, endPoint: .bottom)
    }
}

private struct StoreLockScreen: View {
    let snapshot: WidgetSnapshot
    let stack: WidgetStackSnapshot
    let isDark: Bool
    let room: CGSize

    private var width: CGFloat { min(room.width - 28, 430) }

    private func card(_ word: String) -> WidgetCardSnapshot { stack.cards.first { $0.word == word } ?? stack.cards[0] }

    private var state: LiveWordsState? {
        var settings = LiveWordsSettings()
        settings.source = .stack(stack.id)
        settings.words = .all
        settings.count = isDark ? 4 : 1
        settings.color = isDark ? .blue : .cream
        settings.translation = .shown
        settings.order = .inOrder
        settings.showsTranscription = true
        var shown = snapshot
        shown.stacks = snapshot.stacks.map { part in
            guard part.id == stack.id else { return part }
            var part = part
            let first = isDark ? ["resilient", "ambiguous", "thorough", "mitigate"] : ["serendipity"]
            part.cards = first.map(card) + part.cards.filter { !first.contains($0.word) }
            return part
        }
        return LiveWordsState(snapshot: shown, settings: settings, after: nil, place: .init(), startsAt: .now, now: .now)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: LockWordTexts(card(isDark ? "itinerary" : "ephemeral"), .init()).line)
                .font(AppFont.font(18, .semibold, upTo: 18))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(verbatim: "09:41")
                .font(.system(size: min(110, width * 0.29), weight: .semibold, design: .rounded))
                .opacity(0.94)
                .padding(.top, -8)
            HStack(spacing: 16) {
                LockWordRectangle(content: .words([card("resilient")]), settings: LockWordSettings(), isExample: true).frame(width: 172, height: 76)
                LockDueCircle(content: .due(6), isExample: true).frame(width: 76, height: 76)
            }
            .padding(.top, 2)
            Spacer(minLength: 16)
            if let state {
                let palette = LiveWordsPalette(state.color, isDark: isDark)
                LiveWordsCard(state: state, palette: palette, actions: .init(reveal: {}, next: {}))
                    .frame(height: state.count == 1 ? 134 : 142)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.background, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .environment(\.colorScheme, isDark ? .dark : .light)
                    .padding(.bottom, room.height > 800 ? 34 : 14)
            }
            HStack {
                tool("flashlight.off.fill")
                Spacer()
                tool("camera.fill")
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 12)
        }
        .foregroundStyle(.white)
        .frame(width: width)
        .padding(.top, room.height > 800 ? 26 : 14)
    }

    private func tool(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 20, weight: .medium)).frame(width: 50, height: 50)
            .background(.white.opacity(0.18), in: Circle())
    }
}

private struct StoreHomeScreen: View {
    let snapshot: WidgetSnapshot
    let stack: WidgetStackSnapshot
    let room: CGSize

    private var isWide: Bool { room.width > 560 }
    /// The open iPhone Duo lies on its side.
    private var isLow: Bool { room.width > room.height }
    private let gap: CGFloat = 22, label: CGFloat = 24
    /// Width of a medium widget.
    private var medium: CGFloat { isWide ? min((room.width - 60 - gap) / 2, isLow ? 372 : 380) : min(room.width - 44, 370) }
    private var small: CGFloat { (medium - gap) / 2 }
    private var locale: Locale { snapshot.languageCode.map(Locale.init(identifier:)) ?? .current }

    var body: some View {
        VStack(spacing: 12) {
            if isWide {
                HStack(alignment: .top, spacing: gap) {
                    VStack(spacing: 12) {
                        word(.systemMedium)
                        smalls
                    }
                    list(.systemLarge)
                }
                if !isLow { HStack(alignment: .top, spacing: gap) {
                    summary(.systemLarge)
                    VStack(spacing: 12) {
                        list(.systemMedium)
                        HStack(spacing: gap) {
                            word(.systemSmall, "thorough", turns: 0)
                            summary(.systemSmall)
                        }
                    }
                } }
            } else {
                word(.systemMedium)
                smalls
                if room.height > 760 { list(.systemLarge) } else { list(.systemMedium) }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, isLow ? (room.height - small * 2 - 90) / 2 : isWide ? 40 : room.height > 760 ? 18 : 12)
        .frame(maxWidth: .infinity)
        .environment(\.locale, locale)
    }

    private var smalls: some View {
        HStack(spacing: gap) {
            widget(.systemSmall, inset: 16) {
                CountdownWidgetView(entry: .init(
                    date: .now, content: .running(from: .now.addingTimeInterval(-5_400), to: .now.addingTimeInterval(9_000)),
                    source: .all, languageCode: snapshot.languageCode
                ), familyOverride: .systemSmall)
            }
            widget(.systemSmall, inset: 16, background: AppColor.accentStrong) {
                CountdownWidgetView(
                    entry: .init(date: .now, content: .due(6), source: .all, languageCode: snapshot.languageCode), familyOverride: .systemSmall
                )
            }
        }
    }

    private func word(_ family: WidgetFamily, _ word: String = "serendipity", turns: Int = 1) -> some View {
        widget(family) {
            CardWidgetView(entry: .init(
                date: .now, content: .card(stack.cards.first { $0.word == word } ?? stack.cards[0], turns: turns),
                source: .all, look: .cards, languageCode: snapshot.languageCode
            ), familyOverride: family)
        }
    }

    private func list(_ family: WidgetFamily) -> some View {
        widget(family) { ListWidgetView(entry: entry, familyOverride: family) }
    }

    private func summary(_ family: WidgetFamily) -> some View {
        widget(family, inset: 16) { SummaryWidgetView(entry: entry, familyOverride: family) }
    }

    private var entry: FlipWidgetEntry {
        FlipWidgetEntry(
            date: snapshot.generatedAt, snapshot: snapshot, stackID: stack.id, wordSetID: nil, sort: .dueFirst, showTranslations: true,
            missingConfiguredStack: false, missingConfiguredWordSet: false
        )
    }

    private func widget(
        _ family: WidgetFamily, inset: CGFloat = 0, background: Color = AppColor.page, @ViewBuilder content: () -> some View
    ) -> some View {
        let size = CGSize(width: family == .systemSmall ? small : medium, height: family == .systemLarge ? small * 2 + 12 + label : small)
        return VStack(spacing: 6) {
            content()
                .padding(inset)
                .frame(width: size.width, height: size.height)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .environment(\.colorScheme, .light)
                .allowsHitTesting(false)
            Text(verbatim: "Flipabulary").font(.system(size: 12, weight: .medium)).foregroundStyle(.white).frame(height: label - 6)
        }
    }
}
#endif
