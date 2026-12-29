import SwiftUI

/// A stack in the list of stacks. While merging, a circle in front tells whether it is taken.
struct StackRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String
    let tileID: UUID
    /// Nil until the words are counted.
    let counts: (saved: Int, due: Int)?
    var isSelected = false
    var isDefault = false
    var isTaken: Bool?

    private var showsSelection: Bool { isSelected && isTaken == nil }

    var body: some View {
        HStack(spacing: 12) {
            if let isTaken {
                Image(systemName: isTaken ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(isTaken ? AppColor.accentStrong : AppColor.textMuted)
            }
            // In the largest type the name needs the whole width.
            if !typeSize.isAccessibilitySize { InitialTile(word: name, id: tileID, size: 40) }
            VStack(alignment: .leading, spacing: 2) {
                // The badge goes under the name in languages where the two do not fit in one line.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { title }
                    VStack(alignment: .leading, spacing: 2) { title }
                }
                Text("\(counts?.saved ?? 0) saved · \(counts?.due ?? 0) due")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .opacity(counts == nil ? 0 : 1)
            }
            .padding(.vertical, 8)
            Spacer()
            if showsSelection {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(AppColor.accentStrong)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(counts.map { Text("\(name), \($0.saved) saved, \($0.due) due") } ?? Text(name))
        .accessibilityAddTraits(showsSelection ? .isSelected : [])
    }

    @ViewBuilder
    private var title: some View {
        Text(name)
            .font(AppFont.fieldValue())
            .foregroundStyle(AppColor.textPrimary)
            // As many lines as words: a long word gets smaller and is never broken in the middle.
            .lineLimit(typeSize.isAccessibilitySize ? max(1, name.split(separator: " ").count) : 1)
            .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.6 : 1)
        if isDefault {
            Text("DEFAULT")
                .font(AppFont.font(8, .semibold))
                .tracking(0.8)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(AppColor.accentInk)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(AppColor.accentSoft, in: Capsule())
        }
    }
}
