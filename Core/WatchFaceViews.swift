import SwiftUI
import WidgetKit

/// What the widgets of the watch are made of. The phone draws the same to show what there is.
enum WatchSymbol {
    static let cards = "rectangle.portrait.on.rectangle.portrait.angled.fill"
    static let listen = "speaker.wave.2.fill"
}

/// On the watch face: there are no buttons, a tap opens the card.
struct WatchFaceWord: View {
    let card: WidgetCardSnapshot
    var showsTranslation = true
    /// Small, below the word.
    let note: String

    var body: some View {
        HStack(spacing: 7) {
            Capsule().fill(WatchColor.tile(card.id)).frame(width: 4).widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: card.word).font(WatchFont.font(18, .bold)).lineLimit(showsTranslation ? 1 : 2).minimumScaleFactor(0.6)
                    .foregroundStyle(WatchColor.text).widgetAccentable()
                if showsTranslation {
                    Text(verbatim: card.translation).font(WatchFont.font(16, .medium)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(WatchColor.text)
                }
                Text(verbatim: note).font(WatchFont.font(12, .semibold)).lineLimit(1).foregroundStyle(WatchColor.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Both sides of the card in the Smart Stack.
struct WatchTurningWord: View {
    let card: WidgetCardSnapshot
    let turns: Int

    private var showsBack: Bool { turns % 2 == 1 }

    var body: some View {
        GeometryReader { room in
            ZStack {
                front.mask { window(isOpen: !showsBack, room: room.size) }
                back.mask { window(isOpen: showsBack, room: room.size) }
                    .rotation3DEffect(.degrees(180), axis: (0, 1, 0))
            }
        }
        .contentShape(.rect)
        .rotation3DEffect(.degrees(Double(turns) * 180), axis: (0, 1, 0), perspective: 0.4)
        .animation(.easeInOut(duration: 0.6), value: turns)
    }

    private var front: some View {
        Text(verbatim: card.word).font(WatchFont.font(18, .bold)).lineLimit(2).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var back: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: card.word).font(WatchFont.font(14, .semibold)).lineLimit(1).minimumScaleFactor(0.7).opacity(0.8)
            Text(verbatim: card.translation).font(WatchFont.font(21, .bold)).lineLimit(2).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// The end of a very wide mask passes the words just while the card stands on its edge, as in the widget of the phone.
    private func window(isOpen: Bool, room: CGSize) -> some View {
        Color.black.frame(width: room.width * 20, height: room.height).offset(x: isOpen ? 0 : room.width * 20)
    }
}

struct WatchNextSymbol: View {
    let ink: Color

    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).frame(width: 34, height: 34).background(ink.opacity(0.14), in: .circle)
    }
}

/// "der Zug": the small word above, the one that matters large.
struct WatchShortWord: View {
    let word: String

    var body: some View {
        let parts = word.split(separator: " ", maxSplits: 1)
        VStack(spacing: -2) {
            if parts.count == 2, parts[0].count <= 4 {
                Text(verbatim: String(parts[0])).font(WatchFont.font(10, .semibold)).foregroundStyle(WatchColor.secondary)
                main(String(parts[1]))
            } else {
                main(word)
            }
        }
        .padding(.horizontal, 4)
    }

    private func main(_ text: String) -> some View {
        Text(verbatim: text).font(WatchFont.font(16, .bold)).lineLimit(1).minimumScaleFactor(0.45).foregroundStyle(WatchColor.text).widgetAccentable()
    }
}

struct WatchTwoWords: View {
    let cards: [WidgetCardSnapshot]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(cards) { card in
                HStack(spacing: 6) {
                    Capsule().fill(WatchColor.tile(card.id)).frame(width: 4).widgetAccentable()
                    Text(verbatim: card.word).font(WatchFont.font(15, .bold)).foregroundStyle(WatchColor.text).widgetAccentable().layoutPriority(1)
                    Text(verbatim: card.translation).font(WatchFont.font(13, .medium)).foregroundStyle(WatchColor.secondary)
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxHeight: 26)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// How many words are waiting, and the answers of the last seven days.
struct WatchWeek: View {
    @Environment(\.locale) private var locale
    let waiting: Int
    /// "waiting", in the language of the one who draws it.
    let caption: Text
    let week: [(day: Date, answers: Int)]

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "\(waiting)").font(WatchFont.font(28, .bold)).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(WatchColor.accent).widgetAccentable()
                caption.font(WatchFont.font(12, .semibold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(WatchColor.secondary)
            }
            .frame(width: 48, alignment: .leading)
            chart
        }
    }

    private var chart: some View {
        let most = max(1, week.map(\.answers).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(week.enumerated()), id: \.offset) { index, day in
                VStack(spacing: 2) {
                    GeometryReader { room in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(index == week.count - 1 ? WatchColor.accent : WatchColor.success)
                            .frame(height: max(3, room.size.height * CGFloat(day.answers) / CGFloat(most)))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Text(day.day, format: .dateTime.weekday(.narrow).locale(locale)).font(WatchFont.font(9, .semibold)).foregroundStyle(WatchColor.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct WatchRing: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let value: Double
    let color: Color

    var body: some View {
        ZStack {
            Circle().stroke(WatchColor.track.opacity(renderingMode == .fullColor ? 1 : 0.35), lineWidth: 4.5)
            Circle().trim(from: 0, to: value).stroke(color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round)).rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .padding(3)
    }
}
