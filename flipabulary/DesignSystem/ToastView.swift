import SwiftUI

struct ToastView: View {
    let toast: ToastMessage
    var onTap: () -> Void

    var body: some View {
        Group {
            if let action = toast.action {
                // Two buttons stand under the text, one beside it.
                let layout = toast.secondAction == nil ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    texts
                        .padding(.top, 10)
                        .padding(.bottom, toast.secondAction == nil ? 10 : 0)
                    HStack(spacing: 24) {
                        if let second = toast.secondAction { button(second, "toast.second") }
                        button(action, "toast.action")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 2)
            } else {
                texts
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(AppColor.toast)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        )
        .foregroundStyle(AppColor.onToast)
        .multilineTextAlignment(.center)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture(perform: onTap)
    }

    private func button(_ action: ToastAction, _ identifier: String) -> some View {
        Button(LocalizedStringKey(action.title)) {
            onTap()
            action.perform()
        }
        .font(AppFont.font(14, .bold))
        .underline()
        .buttonStyle(TapAreaStyle())
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityIdentifier(identifier)
    }

    private var texts: some View {
        VStack(spacing: 4) {
            Text(LocalizedStringKey(toast.text))
                .font(AppFont.font(14, toast.secondText == nil ? .medium : .semibold))
            if let secondText = toast.secondText {
                Text(LocalizedStringKey(secondText))
                    .font(AppFont.font(13, .regular))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

private struct ToastHost: ViewModifier {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let edge: VerticalEdge

    func body(content: Content) -> some View {
        content
            .overlay(alignment: edge == .top ? .top : .bottom) {
                if let toast = app.router.toast {
                    ToastView(toast: toast) { app.router.toast = nil }
                        .padding(.horizontal, 24)
                        .padding(edge == .top ? .top : .bottom, edge == .top ? 60 : 20)
                        .transition(.move(edge: edge == .top ? .top : .bottom).combined(with: .opacity))
                        .id(toast.id)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: app.router.toast?.id)
    }
}

extension View {
    /// Messages appear on the screen the learner looks at, so every full-screen cover needs its own host.
    /// Covers show them on top: at the bottom they would hide the buttons.
    func showsToasts(at edge: VerticalEdge) -> some View {
        modifier(ToastHost(edge: edge))
    }
}
