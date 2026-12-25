import SwiftUI
import UIKit
import WidgetKit

/// Colors that stay readable when iOS tints the Home Screen: there every full color becomes the same one.
private struct WidgetFill: ViewModifier {
    @Environment(\.widgetRenderingMode) private var mode
    let color: Color?
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.background(
            color.map { mode == .fullColor ? $0 : Color.primary.opacity(0.14) } ?? .clear,
            in: RoundedRectangle(cornerRadius: radius, style: .continuous)
        )
    }
}

extension View {
    func widgetFill(_ color: Color?, radius: CGFloat) -> some View { modifier(WidgetFill(color: color, radius: radius)) }

    /// Shrinks before it is cut.
    func widgetLines(_ lines: Int) -> some View { lineLimit(lines).minimumScaleFactor(0.55) }
}

/// The sizes of a word and its translation: as large as the room allows, both whole, the translation never larger than the word.
struct WidgetWordSizes {
    private(set) var word, translation: CGFloat
    let wordLines, translationLines: Int

    /// Side by side each text has the whole height, otherwise they share it.
    init(_ card: WidgetCardSnapshot, largest: CGFloat, room: CGSize, sideBySide: Bool = false) {
        let lines = max(1, min(3, Int(room.height / (sideBySide ? 19 : 26))))
        (word, wordLines) = Self.fit(card.word, largest: largest, weight: .bold, width: room.width, lines: lines)
        (translation, translationLines) = Self.fit(
            card.translation, largest: min(largest * 0.73, max(9, word * 0.9)), weight: .medium, width: room.width, lines: lines
        )
        func height() -> CGFloat {
            let heights = [
                Self.height(card.word, Self.font(word, .bold), room.width), Self.height(card.translation, Self.font(translation, .medium), room.width)
            ]
            return sideBySide ? heights.max()! : heights.reduce(0, +)
        }
        while max(word, translation) > Self.smallest, height() > room.height {
            word = max(Self.smallest, word * 0.94)
            translation = max(Self.smallest, translation * 0.94)
        }
    }

    private static let smallest: CGFloat = 8

    private static func font(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
    }

    private static func height(_ text: String, _ font: UIFont, _ width: CGFloat) -> CGFloat {
        let room = CGSize(width: width - 2, height: .greatestFiniteMagnitude)
        return (text as NSString).boundingRect(with: room, options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height
    }

    /// One word is not broken as long as the smallest letters let it fit.
    private static func fit(_ text: String, largest: CGFloat, weight: UIFont.Weight, width: CGFloat, lines: Int) -> (CGFloat, Int) {
        let parts = text.split(separator: " ").map(String.init), longest = parts.max { $0.count < $1.count } ?? text
        let lines = parts.count > 1 ? lines : 1
        var size = largest
        while size >= smallest {
            let font = font(size, weight)
            if (longest as NSString).size(withAttributes: [.font: font]).width <= width - 2,
               height(text, font, width) < font.lineHeight * (CGFloat(lines) + 0.5) { return (size, lines) }
            size -= 1
        }
        return (smallest, max(2, lines))
    }
}

/// Words with their translations. The letters take the size that the room allows.
struct WidgetWordGrid: View {
    let cards: [WidgetCardSnapshot]
    let showTranslations: Bool
    let look: WidgetLook
    let columns: Int
    /// A tap on a word opens it. Not in an example inside the app, where a tap chooses the example.
    var opensWords = true

    var body: some View {
        let rows = max(1, Int((Double(cards.count) / Double(columns)).rounded(.up)))
        let gap: CGFloat = look == .cards ? 4 : 8, columnGap: CGFloat = look == .cards ? 4 : 16
        GeometryReader { room in
            let height = (room.size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            let width = (room.size.width - columnGap * CGFloat(columns - 1)) / CGFloat(columns)
            HStack(alignment: .top, spacing: columnGap) {
                ForEach(0..<columns, id: \.self) { column in
                    VStack(spacing: gap) {
                        ForEach(Array(cards.enumerated().dropFirst(column * rows).prefix(rows)), id: \.element.id) { index, card in
                            // Another step in the next column where equal colors would meet.
                            let row = row(card, color: index + (rows % 5 == 0 ? column * 2 : 0), size: CGSize(width: width, height: height))
                            if opensWords { Link(destination: AppLinks.card(id: card.id)) { row } } else { row }
                        }
                    }
                    .frame(width: width)
                }
            }
        }
    }

    private func row(_ card: WidgetCardSnapshot, color: Int, size: CGSize) -> some View {
        let beside = showTranslations && size.width > 250 && size.height < 70
        let largest = min(size.width > 250 ? 32 : 25, max(12, size.height * (showTranslations ? 0.38 : 0.46)))
        let room = size.width - (look == .cards ? 24 : 12)
        let sizes = WidgetWordSizes(
            card, largest: largest, room: CGSize(width: beside ? (room - 8) / 2 : room, height: size.height - (look == .cards ? 8 : 2)), sideBySide: beside
        )
        let word = Text(verbatim: card.word)
            .font(AppFont.font(sizes.word, .bold, upTo: sizes.word))
            .foregroundStyle(AppColor.textPrimary)
            .widgetLines(sizes.wordLines)
        let translation = Text(verbatim: card.translation)
            .font(AppFont.font(sizes.translation, .medium, upTo: sizes.translation))
            .foregroundStyle(look == .cards ? AppColor.textPrimary.opacity(0.82) : AppColor.textSecondary)
            .widgetLines(sizes.translationLines)
        return HStack(spacing: 8) {
            if look == .calm {
                Capsule()
                    .fill(AppColor.widgetBar(color))
                    .frame(width: 4, height: min(size.height * 0.8, largest * 2.4))
            }
            if beside {
                word.frame(maxWidth: .infinity, alignment: .leading)
                translation.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    word
                    if showTranslations { translation }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, look == .cards ? 12 : 0)
        .padding(.vertical, look == .cards ? 4 : 0)
        .frame(width: size.width, height: size.height)
        .widgetFill(look == .cards ? AppColor.initialPalette[color % AppColor.initialPalette.count] : nil, radius: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: showTranslations ? "\(card.word), \(card.translation)" : card.word))
    }
}

/// The room at the edge: what iOS gives, or a narrow edge around cards.
struct WidgetEdge: ViewModifier {
    @Environment(\.widgetContentMargins) private var system
    let look: WidgetLook
    /// In the app nothing gives a margin.
    let isExample: Bool

    func body(content: Content) -> some View {
        content.padding(look == .cards ? EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
            : isExample ? EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16) : system)
    }
}

/// A ring with a number that never touches it.
struct WidgetRing<Content: View>: View {
    let progress: Double
    let size: CGFloat
    let lineWidth: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Circle().inset(by: lineWidth / 2).stroke(Color.primary.opacity(0.12), lineWidth: lineWidth)
            Circle().inset(by: lineWidth / 2)
                .trim(from: 0, to: max(0, min(1, progress)))
                .stroke(AppColor.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            content
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: (size - lineWidth * 2) * 0.8)
        }
        .frame(width: size, height: size)
    }
}
