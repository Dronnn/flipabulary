import SwiftUI

/// The background behind the examples. Its colours stay in both appearances, like a photo.
struct LockScreenWallpaper: View {
    var body: some View {
        LinearGradient(
            colors: ["#2E3A5C", "#7A6A86", "#D9A58A"].map { Color(light: $0, dark: $0) },
            startPoint: .top, endPoint: .bottom
        )
    }
}

/// The upper part of a Lock Screen with the three widgets.
struct LockScreenExample: View {
    let line: String
    let words: LockWordContent
    var settings = LockWordSettings()
    let due: LockDueEntry.Content

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: line)
                .font(AppFont.font(15, .semibold, upTo: 17))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(verbatim: "9:41")
                .font(.system(size: 58, weight: .bold, design: .rounded))
                .opacity(0.92)
                .accessibilityHidden(true)
            HStack(spacing: 14) {
                LockWordRectangle(content: words, settings: settings, isExample: true).frame(width: 160, height: 72)
                LockDueCircle(content: due, isExample: true).frame(width: 72, height: 72)
            }
            .padding(.top, 6)
        }
        .foregroundStyle(.white)
        .allowsHitTesting(false)
    }
}

/// The card of Live words that can be tried in the app.
struct LiveWordsExample: View {
    let snapshot: WidgetSnapshot
    let settings: LiveWordsSettings
    var used: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    @State private var state: LiveWordsState?
    /// Like the real card: the appearance of iOS, also when the app has another one.
    @State private var isDark = LiveWords.isSystemDark

    private var palette: LiveWordsPalette { LiveWordsPalette(settings.color, isDark: isDark) }

    var body: some View {
        // Not a Group: an empty one never appears, and the first words would not be read.
        ZStack {
            if let state {
                LiveWordsCard(state: state, palette: palette, actions: .init(
                    reveal: {
                        used()
                        self.state?.isRevealed.toggle()
                    },
                    next: {
                        used()
                        self.state = next(after: state)
                    }
                ))
            }
        }
        .frame(height: settings.count == 1 ? 128 : settings.count == 2 ? 104 : 138)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(palette.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onChange(of: settings, initial: true) {
            state = state?.refreshed(snapshot: snapshot, settings: settings, startsAt: Date(), now: Date()) ?? next(after: nil)
        }
        .onChange(of: scheme) { isDark = LiveWords.isSystemDark }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in isDark = LiveWords.isSystemDark }
    }

    private func next(after shown: LiveWordsState?) -> LiveWordsState? {
        LiveWordsState(
            snapshot: snapshot, settings: settings, after: shown?.words.last?.id, place: shown?.place ?? .init(),
            startsAt: Date(), now: Date()
        )
    }
}
