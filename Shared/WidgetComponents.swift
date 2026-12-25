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

    /// Shrinks before it is cut, and only a text of several words may take more lines: one word is never broken.
    func widgetLine(_ text: String, lines: Int = 1) -> some View {
        lineLimit(text.contains(" ") ? lines : 1).minimumScaleFactor(0.55)
    }
}

/// The sizes of a word and its translation: the word is shown whole, and the translation is never larger than the word.
struct WidgetWordSizes {
    let word, translation: CGFloat

    init(_ word: String, largest: CGFloat, width: CGFloat, lines: Int) {
        // Over several lines only the longest part has to fit.
        let part = lines > 1 ? word.split(separator: " ").map(String.init).max { $0.count < $1.count } ?? word : word
        let base = UIFont.systemFont(ofSize: largest, weight: .bold)
        let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: largest) } ?? base
        let needed = (part as NSString).size(withAttributes: [.font: font]).width
        self.word = max(8, min(largest, largest * (width - 2) / max(needed, 1)))
        translation = min(largest * 0.73, max(9, self.word * 0.9))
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
        let lines = size.height > 75 ? 2 : 1
        let room = size.width - (look == .cards ? 24 : 12)
        let sizes = WidgetWordSizes(card.word, largest: largest, width: beside ? (room - 8) / 2 : room, lines: lines)
        let word = Text(verbatim: card.word)
            .font(AppFont.font(sizes.word, .bold, upTo: sizes.word))
            .foregroundStyle(AppColor.textPrimary)
            .widgetLine(card.word, lines: lines)
        let translation = Text(verbatim: card.translation)
            .font(AppFont.font(sizes.translation, .medium, upTo: sizes.translation))
            .foregroundStyle(look == .cards ? AppColor.textPrimary.opacity(0.82) : AppColor.textSecondary)
            .widgetLine(card.translation, lines: beside && size.height > 34 ? 2 : lines)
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
        .padding(.vertical, look == .cards ? 3 : 0)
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
