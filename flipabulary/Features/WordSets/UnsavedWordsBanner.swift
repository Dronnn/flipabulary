import SwiftUI

extension View {
    /// Words without a translation lie in a file of their own. While that cannot be written, it is said here until it works.
    /// - Parameter undo: takes the import back that brought these words.
    func warnsOfUnsavedWords(undo: (@MainActor () -> Void)? = nil) -> some View { modifier(UnsavedWordsBanner(undo: undo)) }
}

private struct UnsavedWordsBanner: ViewModifier {
    @Environment(AppEnvironment.self) private var app
    let undo: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if app.services.stackFills.isUnsaved {
                HStack(spacing: 10) {
                    InlineMessage(text: "The words could not be saved on this phone. Do not close the app, make some room and try again.")
                    VStack(spacing: 0) {
                        Button("Try again") {
                            app.services.stackFills.saveAgain()
                            if app.services.stackFills.isUnsaved { app.haptics.error() } else { app.haptics.success() }
                        }
                        .buttonStyle(TapAreaStyle(pill: (AppColor.accentSoft, 14)))
                        .accessibilityIdentifier("fill.saveAgain")
                        if let undo {
                            Button("Undo", action: undo)
                                .buttonStyle(TapAreaStyle())
                                .accessibilityIdentifier("fill.undoImport")
                        }
                    }
                    .font(AppFont.font(13, .semibold))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(AppColor.page)
            }
        }
    }
}
