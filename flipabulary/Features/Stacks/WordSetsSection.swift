import SwiftUI

/// The own word sets next to the stacks.
struct WordSetsSection: View {
    @Environment(AppEnvironment.self) private var app
    let isEditing: Bool
    /// Words that still exist, by set.
    let counts: [UUID: Int]
    @Binding var editor: WordSetEditing?
    @Binding var deleting: WidgetWordSet?

    private var sets: [WidgetWordSet] { app.preferences.preferences.widgetWordSets }

    var body: some View {
        Section {
            ForEach(sets) { set in
                HStack(spacing: 0) {
                    Button { show(set) } label: { row(set) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("stacks.set")
                    Menu {
                        Button("Edit") { editor = WordSetEditing(set: set) }
                        if count(set) > 0 { Button("Cram") { app.startPractice(.wordSet(set.id)) } }
                        Divider()
                        Button("Delete", role: .destructive) { deleting = set }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColor.textMuted)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("Settings for \(set.name)"))
                    .accessibilityIdentifier("stacks.set.menu")
                }
                .disabled(isEditing)
                .listRowInsets(EdgeInsets())
                .listRowBackground(AppColor.surface)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 16 }
            }
        } header: {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("My word sets").sectionLabelStyle()
                    Spacer()
                    Button("New set", systemImage: "plus") { editor = app.newWordSet() }
                        .font(AppFont.font(12.5, .semibold))
                        .foregroundStyle(AppColor.accentStrong)
                        .frame(minHeight: 44)
                        .disabled(isEditing)
                        .accessibilityIdentifier("stacks.newSet")
                }
                Text("Your own selection of words, for Cram and for widgets.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
            }
            .textCase(nil)
        }
    }

    private func count(_ set: WidgetWordSet) -> Int { counts[set.id] ?? set.cardIDs.count }

    private func row(_ set: WidgetWordSet) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bookmark")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppColor.accentInk)
                .frame(width: 40, height: 40)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: set.name)
                    .font(AppFont.fieldValue())
                    .foregroundStyle(AppColor.textPrimary)
                    .lineLimit(1)
                Text("\(count(set)) words")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
            }
            .padding(.vertical, 8)
            Spacer()
            if app.shownWordSet?.id == set.id {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(AppColor.accentStrong)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 16)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(app.shownWordSet?.id == set.id ? .isSelected : [])
    }

    /// An empty set has nothing to show but its editor.
    private func show(_ set: WidgetWordSet) {
        app.haptics.selection()
        guard count(set) > 0 else { return editor = WordSetEditing(set: set) }
        app.showWords(of: set.id)
    }
}

struct WordSetEditing: Identifiable {
    let set: WidgetWordSet
    /// Closed without a single word, a new set is not kept.
    var isNew = false

    var id: UUID { self.set.id }
}

extension View {
    func wordSetEditor(_ editing: Binding<WordSetEditing?>, app: AppEnvironment, onClose: @escaping () -> Void = {}) -> some View {
        sheet(item: editing, onDismiss: onClose) { item in
            NavigationStack {
                WidgetWordSetEditorView(setID: item.set.id)
            }
            .environment(app)
            .onDisappear {
                if item.isNew, app.preferences.preferences.widgetWordSet(id: item.id)?.cardIDs.isEmpty == true {
                    app.deleteWordSet(item.id)
                }
                onClose()
            }
        }
    }
}
