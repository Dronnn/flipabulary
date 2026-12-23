import SwiftUI

/// Asks for the name of a new word set over the dimmed setup.
struct PracticeSetNaming: View {
    @Binding var name: String
    @Binding var isPresented: Bool
    let save: () -> Void
    @FocusState private var isFocused: Bool
    @State private var height: CGFloat = 0

    private var isEmpty: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { isPresented = false }
                .accessibilityHidden(true)
            // As high as its content, and scrolling when the keyboard leaves less.
            ScrollView {
                fields.onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: 330, maxHeight: height)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
            .compositingGroup()
            .shadow(color: .black.opacity(0.24), radius: 25, y: 20)
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { isPresented = false }
        .onAppear { isFocused = true }
        .transition(.opacity)
    }

    private var fields: some View {
        VStack(spacing: 16) {
            Text("Save as a word set")
                .font(AppFont.font(17, .bold))
                .foregroundStyle(AppColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) {
                Text("Name of the set").sectionLabelStyle()
                TextField("", text: $name)
                    .font(AppFont.font(15, .semibold))
                    .foregroundStyle(AppColor.textPrimary)
                    .multilineTextAlignment(.leading)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .onSubmit(finish)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(AppColor.page, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(AppColor.divider, lineWidth: 1))
                    .accessibilityLabel("Name of the set")
                    .accessibilityIdentifier("practice.setName")
            }
            VStack(spacing: 4) {
                PrimaryActionButton(title: "Save", isEnabled: !isEmpty, isQuietWhenDisabled: true, action: finish)
                    .accessibilityIdentifier("practice.saveSet")
                Button { isPresented = false } label: {
                    Text("Cancel")
                        .font(AppFont.font(15, .semibold))
                        .foregroundStyle(AppColor.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .multilineTextAlignment(.center)
        .padding(20)
    }

    private func finish() {
        guard !isEmpty else { return isFocused = true }
        isPresented = false
        save()
    }
}
