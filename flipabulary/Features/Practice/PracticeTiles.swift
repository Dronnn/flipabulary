import SwiftUI

/// The letter or word that the finger holds.
struct DraggedTile {
    let tile: Int
    let location: CGPoint
}

extension View {
    /// Where a tile lies in the tray, or could lie in the answer.
    func tileSlot(isShown: Bool = true, radius: CGFloat = 11) -> some View {
        background {
            if isShown {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
    }

    func wrongTileBadge(isShown: Bool) -> some View {
        overlay(alignment: .topTrailing) {
            if isShown {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(AppColor.surface, AppColor.danger)
                    .offset(x: 5, y: -7)
            }
        }
    }

    func tileTray(isTarget: Bool = false) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(isTarget ? AppColor.accent : AppColor.divider, style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
        )
    }
}

/// A tile follows the finger at once. Where the question scrolls it takes a short hold, so that a swipe still scrolls.
/// A touch without movement is a tap.
struct TileGesture: ViewModifier {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.practiceScrolls) private var scrolls
    /// Falls back by itself when the system takes the touch away.
    @GestureState private var isTouching = false
    /// Nil where no tile lies.
    let tile: Int?
    let space: String
    let isEnabled: Bool
    @Binding var dragged: DraggedTile?
    let tap: (Int) -> Void
    let drop: (Int, CGPoint) -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(drag, isEnabled: !scrolls)
            .gesture(TapGesture().onEnded { if let tile { tap(tile) } }, isEnabled: scrolls)
            .gesture(LongPressGesture(minimumDuration: 0.2).sequenced(before: drag), isEnabled: scrolls)
            .onChange(of: isTouching) { _, isTouching in
                if !isTouching { dragged = nil }
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                guard isEnabled, let tile = dragged?.tile ?? tile else { return }
                if dragged == nil {
                    guard hypot(value.translation.width, value.translation.height) > 8 else { return }
                    app.haptics.impact(.light)
                }
                dragged = DraggedTile(tile: tile, location: value.location)
            }
            .onEnded { value in
                let held = dragged?.tile
                dragged = nil
                guard isEnabled else { return }
                if let held { drop(held, value.location) } else if let tile { tap(tile) }
            }
    }
}
