import SwiftUI

struct ReviewScopePickerView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    let picker: ScopePickerState

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Choose one stack for this session. Each stack keeps its own limits and learning rules.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)
                    GroupedSurface {
                        ForEach(Array(picker.stacks.enumerated()), id: \.element.id) { index, stack in
                            Button {
                                dismiss()
                                app.startReview(scopeID: stack.id)
                            } label: {
                                HStack(spacing: 12) {
                                    InitialTile(word: stack.name, id: stack.id, size: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(stack.name)
                                            .font(AppFont.fieldValue())
                                            .foregroundStyle(AppColor.textPrimary)
                                        Text("\(stack.savedCount) saved · \(stack.dueCount) due")
                                            .font(AppFont.caption())
                                            .foregroundStyle(AppColor.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(AppColor.textMuted)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .frame(minHeight: 64)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if index < picker.stacks.count - 1 { SettingsDivider(inset: 68) }
                        }
                    }
                }
                .padding(20)
            }
            .pageBackground()
            .navigationTitle("Review due cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
