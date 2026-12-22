import SwiftUI

/// A window over the lower part of the screen: an icon, a title, a sentence and what to do. As high as its text.
struct PromptSheet<Actions: View>: View {
    let icon: String
    let title: String
    let text: String
    var note: String?
    @ViewBuilder let actions: Actions

    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 30))
                    .foregroundStyle(AppColor.accentStrong)
                    .frame(width: 72, height: 72)
                    .background(AppColor.accentSoft, in: Circle())
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(title))
                    .font(AppFont.font(22, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(LocalizedStringKey(text))
                    .font(AppFont.body())
                    .foregroundStyle(AppColor.textSecondary)
                if let note {
                    Text(LocalizedStringKey(note))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textMuted)
                }
                VStack(spacing: 6) { actions }
                    .padding(.top, 16)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(AppColor.surface.ignoresSafeArea())
        .presentationDetents(height > 0 ? [.height(height)] : [.medium])
    }
}
