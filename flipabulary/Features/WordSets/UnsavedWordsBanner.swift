import SwiftUI

extension View {
    /// Words without a translation lie in a file of their own. While that cannot be written, it is said here until it works.
    func warnsOfUnsavedWords() -> some View { modifier(UnsavedWordsBanner()) }
}

private struct UnsavedWordsBanner: ViewModifier {
    @Environment(AppEnvironment.self) private var app

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if app.services.stackFills.isUnsaved {
                HStack(spacing: 10) {
                    InlineMessage(text: "The words could not be saved on this phone. Do not close the app, make some room and try again.")
                    Button("Try again") {
                        app.services.stackFills.saveAgain()
                        if app.services.stackFills.isUnsaved { app.haptics.error() } else { app.haptics.success() }
                    }
                    .font(AppFont.font(13, .semibold))
                    .buttonStyle(TapAreaStyle(pill: (AppColor.accentSoft, 14)))
                    .accessibilityIdentifier("fill.saveAgain")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(AppColor.page)
            }
        }
    }
}
