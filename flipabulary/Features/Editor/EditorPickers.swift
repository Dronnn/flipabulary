import SwiftUI

struct StackPickerView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: UUID?

    @State private var newStackName = ""
    @State private var error: String?

    var body: some View {
        let stacks = app.library.stacks()
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GroupedSurface {
                        ForEach(Array(stacks.enumerated()), id: \.element.id) { index, stack in
                            Button {
                                selection = stack.id
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    InitialTile(word: stack.displayName, id: stack.id, size: 38)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(stack.displayName)
                                            .font(AppFont.fieldValue())
                                            .foregroundStyle(AppColor.textPrimary)
                                        Text("\(stack.cards.count) words")
                                            .font(AppFont.caption())
                                            .foregroundStyle(AppColor.textSecondary)
                                    }
                                    Spacer()
                                    if selection == stack.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(AppColor.accentStrong)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .frame(minHeight: 60)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if index < stacks.count - 1 {
                                SettingsDivider(inset: 66)
                            }
                        }
                    }
                    SectionHeader(title: "New stack")
                    GroupedSurface {
                        HStack(spacing: 10) {
                            TextField("Stack name", text: $newStackName)
                                .font(AppFont.font(15, .regular))
                                .textInputAutocapitalization(.words)
                            Button("Create") { createStack() }
                                .font(AppFont.font(14, .semibold))
                                .foregroundStyle(AppColor.accentStrong)
                                .disabled(newStackName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .padding(16)
                    }
                    if let error {
                        InlineMessage(text: error)
                    }
                }
                .padding(20)
            }
            .pageBackground()
            .navigationTitle("Choose stack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func createStack() {
        switch app.library.createStack(named: newStackName) {
        case .success(let stack):
            selection = stack.id
            newStackName = ""
            error = nil
            dismiss()
        case .failure(let error):
            self.error = error.localizedDescription
        }
    }
}

struct TagPickerView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedNames: [String]

    @State private var query = ""
    @State private var newTagName = ""
    @State private var error: String?

    private var allNames: [String] {
        let existing = app.library.tags().map(\.name)
        var names = Array(Set(existing + selectedNames)).sorted()
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            names = names.filter {
                SearchNormalizer.normalize($0).contains(SearchNormalizer.normalize(query))
            }
        }
        return names
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SearchField(placeholder: "Search tags", text: $query, accessibilityIdentifier: "tags.search")
                    GroupedSurface {
                        if allNames.isEmpty {
                            EmptyStateView(title: "No tags yet", message: "Create a tag to group related words.")
                        } else {
                            ForEach(Array(allNames.enumerated()), id: \.element) { index, name in
                                Button {
                                    toggle(name)
                                } label: {
                                    HStack {
                                        Text(name)
                                            .font(AppFont.fieldValue())
                                            .foregroundStyle(AppColor.textPrimary)
                                        Spacer()
                                        Image(systemName: isSelected(name) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isSelected(name) ? AppColor.accentStrong : AppColor.textMuted)
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(height: 50)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if index < allNames.count - 1 { SettingsDivider(inset: 16) }
                            }
                        }
                    }
                    SectionHeader(title: "Create tag")
                    GroupedSurface {
                        HStack(spacing: 10) {
                            TextField("Tag name", text: $newTagName)
                                .font(AppFont.font(15, .regular))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Add") { createTag() }
                                .font(AppFont.font(14, .semibold))
                                .foregroundStyle(AppColor.accentStrong)
                                .disabled(newTagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .padding(16)
                    }
                    if let error { InlineMessage(text: error) }
                }
                .padding(20)
            }
            .pageBackground()
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func isSelected(_ name: String) -> Bool {
        selectedNames.contains { SearchNormalizer.normalize($0) == SearchNormalizer.normalize(name) }
    }

    private func toggle(_ name: String) {
        if let index = selectedNames.firstIndex(where: { SearchNormalizer.normalize($0) == SearchNormalizer.normalize(name) }) {
            selectedNames.remove(at: index)
        } else {
            selectedNames.append(name)
        }
    }

    private func createTag() {
        let name = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard name.count <= 60 else {
            error = "Tag names are limited to 60 characters."
            return
        }
        if !isSelected(name) {
            selectedNames.append(name)
        }
        newTagName = ""
        error = nil
    }
}
