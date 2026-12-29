import SwiftUI

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    var isCentered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var widest: CGFloat = 0

        for subview in subviews {
            let size = Self.size(of: subview, maxWidth: maxWidth)
            let proposedWidth = rowWidth == 0 ? size.width : rowWidth + spacing + size.width
            if proposedWidth > maxWidth, rowWidth > 0 {
                totalHeight += rowHeight + lineSpacing
                widest = max(widest, rowWidth)
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = proposedWidth
                rowHeight = max(rowHeight, size.height)
            }
        }
        totalHeight += rowHeight
        widest = max(widest, rowWidth)
        return CGSize(width: min(maxWidth, widest), height: totalHeight)
    }

    /// One that is wider than the line has to fit into it.
    private static func size(of subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let size = subview.sizeThatFits(.unspecified)
        return size.width <= maxWidth ? size : subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var line: [(subview: LayoutSubview, size: CGSize)] = []
        var x: CGFloat = 0
        var y = bounds.minY

        func placeLine() {
            var place = bounds.minX + (isCentered ? max(0, (bounds.width - x) / 2) : 0)
            for (subview, size) in line {
                subview.place(at: CGPoint(x: place, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
                place += size.width + spacing
            }
            y += (line.map(\.size.height).max() ?? 0) + lineSpacing
        }

        for subview in subviews {
            let size = Self.size(of: subview, maxWidth: bounds.width)
            if !line.isEmpty, x + spacing + size.width > bounds.width {
                placeLine()
                line = []
                x = 0
            }
            x += (line.isEmpty ? 0 : spacing) + size.width
            line.append((subview, size))
        }
        placeLine()
    }
}
