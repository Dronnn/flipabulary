import SwiftUI

struct PageBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(AppColor.page.ignoresSafeArea())
    }
}

extension View {
    func pageBackground() -> some View { modifier(PageBackground()) }
}

/// Side by side; with the largest text sizes under each other, so that words are not cut or broken.
struct AdaptiveRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var alignment = VerticalAlignment.center
    var spacing: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
        layout { content }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// One word gets smaller before it is broken in the middle. Several words, and very long ones, take more lines.
    func keepingWhole(_ text: String) -> some View {
        // Chinese and Japanese (three bytes a sign) may break anywhere.
        let isOneWord = text.count <= 20 && text.utf8.count <= 40 && !text.contains(where: \.isWhitespace)
        return lineLimit(isOneWord ? 1 : nil).minimumScaleFactor(isOneWord ? 0.35 : 0.6)
    }
}

struct SectionHeader: View {
    let title: String
    /// At the end of the line, shown as it is.
    var note: String?

    var body: some View {
        HStack {
            Text(LocalizedStringKey(title))
                .sectionLabelStyle()
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(verbatim: note)
                    .font(AppFont.font(12, .semibold))
                    .foregroundStyle(AppColor.textSecondary)
            }
        }
    }
}
