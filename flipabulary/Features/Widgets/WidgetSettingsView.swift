import SwiftUI
import WidgetKit

struct WidgetSettingsView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var editor: WordSetEditing?
    /// Nil until it is ready for the first time.
    @State private var snapshot: WidgetSnapshot?
    @State private var dataVersion = 0

    private struct Trigger: Equatable {
        let sets: [WidgetWordSet]
        let dataVersion: Int
    }

    private var defaults: WidgetDefaults { app.preferences.preferences.widgetDefaults }

    private var wordSets: [WidgetWordSet] {
        app.preferences.preferences.widgetWordSets
    }

    private var sourceName: String {
        if let set = app.preferences.preferences.widgetWordSet(id: defaults.wordSetID) { return set.name }
        guard let stackID = defaults.stackID else { return L10n.text("All stacks") }
        return app.library.stack(id: stackID)?.displayName ?? L10n.text("All stacks")
    }

    var body: some View {
        GeometryReader { proxy in
            let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Home Screen")
                        .sectionLabelStyle()
                    Text("Choose where new widgets take their words from. In Edit Widget each one can have its own words and look.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)

                    if mode == .duo && !dynamicTypeSize.isAccessibilitySize {
                        HStack(alignment: .top, spacing: 20) {
                            preview
                                .frame(width: 280)
                            settingsColumn
                                .frame(width: 286)
                        }
                    } else if mode == .pad && !dynamicTypeSize.isAccessibilitySize {
                        HStack(alignment: .top, spacing: mode.gap) {
                            preview
                                .frame(width: 360)
                            settingsColumn
                        }
                    } else {
                        preview
                        settingsColumn
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, mode.inset)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .pageBackground()
            .onLibraryChange { dataVersion += 1 }
            .task(id: Trigger(sets: wordSets, dataVersion: dataVersion)) {
                guard let built = try? await app.maintenance.buildSnapshot().get(), !Task.isCancelled else { return }
                snapshot = built
            }
            .navigationTitle("Widgets")
            .navigationBarTitleDisplayMode(.large)
            .wordSetEditor($editor, app: app)
        }
    }

    private var settingsColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupedSurface {
                MenuRow(title: "Source", value: sourceName) {
                    Button("All stacks") { choose(stackID: nil) }
                    ForEach(app.library.stacks()) { stack in
                        Button(stack.displayName) { choose(stackID: stack.id) }
                    }
                    if !wordSets.isEmpty {
                        Section("Word sets") {
                            ForEach(wordSets) { set in
                                Button(set.name) {
                                    update { $0 = WidgetDefaults(wordSetID: set.id, sort: .manual, showTranslations: $0.showTranslations) }
                                }
                            }
                        }
                    }
                }
                .accessibilityIdentifier("widget.source")
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Word sets")
                GroupedSurface {
                    ForEach(wordSets) { set in
                        Button {
                            editor = WordSetEditing(set: set)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "square.stack.3d.up.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppColor.accentStrong)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(set.name)
                                        .font(AppFont.fieldValue())
                                        .foregroundStyle(AppColor.textPrimary)
                                        .lineLimit(1)
                                    Text("\(set.cardIDs.count) words")
                                        .font(AppFont.font(12, .regular))
                                        .foregroundStyle(AppColor.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(AppColor.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        SettingsDivider(inset: 16)
                    }
                    ActionRow(title: "New word set", systemImage: "plus") { editor = app.newWordSet() }
                        .accessibilityIdentifier("widget.newSet")
                }
                Text("Each widget can choose its own set in Edit Widget. Sets can mix words from any stack.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 4) {
                (Text("Small") + Text(verbatim: " 3  ·  ")
                    + Text("Medium") + Text(verbatim: " 6  ·  ")
                    + Text("Large") + Text(verbatim: " 14  ·  ")
                    + Text("Extra Large") + Text(verbatim: " 18"))
                    .font(AppFont.caption().weight(.medium))
                    .foregroundStyle(AppColor.textSecondary)
                Text("Entry counts are fixed by the Home Screen size. Larger text may show fewer rows so labels stay legible.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            multipleWidgetsSection
        }
    }

    private var multipleWidgetsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            TitledGroup(title: "Multiple widgets") {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Word list, Word card, Next review and Vocabulary summary: add as many widgets as you like. Each one lives by its own words.")
                        .font(AppFont.body())
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 12) {
                        exampleWidget(number: 1, first: 0)
                        exampleWidget(number: 2, first: 3)
                    }
                    .accessibilityHidden(true)

                    Text("Each widget keeps its own settings.")
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textMuted)
                }
                .padding(16)
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "How to add a widget")
                GroupedSurface {
                    instructionStep(1, "Touch and hold an empty area of the Home Screen.")
                    SettingsDivider(inset: 16)
                    instructionStep(2, "Tap Edit or Add Widget, search for Flipabulary, and choose Word list.")
                    SettingsDivider(inset: 16)
                    instructionStep(3, "Touch and hold the new widget, choose Edit Widget, then pick its Source, Sort, and Show translations.")
                    SettingsDivider(inset: 16)
                    instructionStep(4, "Repeat on any Home Screen page. Every widget can use a different word set.")
                }
                Text("Word sets are shared: editing a set updates every widget that uses it.")
                    .font(AppFont.caption())
                    .foregroundStyle(AppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func exampleWidget(number: Int, first: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            (Text("Word set") + Text(verbatim: " \(number)"))
                .font(AppFont.font(12, .semibold))
                .foregroundStyle(AppColor.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            ForEach(0..<3, id: \.self) { index in
                VStack(alignment: .leading, spacing: 4) {
                    Capsule().fill(AppColor.textPrimary.opacity(0.6)).frame(width: 58 - CGFloat(index * 7), height: 4)
                    Capsule().fill(AppColor.textPrimary.opacity(0.3)).frame(width: 40, height: 3)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(
                    AppColor.initialPalette[(first + index) % AppColor.initialPalette.count],
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AppColor.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppColor.divider, lineWidth: 1)
        )
    }

    private func instructionStep(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(AppFont.font(12, .bold))
                .foregroundStyle(AppColor.onAccent)
                .frame(width: 22, height: 22)
                .background(Circle().fill(AppColor.accentStrong))
            Text(LocalizedStringKey(text))
                .font(AppFont.body())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Preview")
            Group {
                if let snapshot {
                    ListWidgetView(entry: entry(snapshot), familyOverride: .systemMedium)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 164)
            .raisedSurface(radius: 22)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("widget.preview")
        }
    }

    /// The widget with the choice made here.
    private func entry(_ snapshot: WidgetSnapshot) -> FlipWidgetEntry {
        let wordSetID = defaults.wordSetID.flatMap { snapshot.wordSet(id: $0)?.id }
        return FlipWidgetEntry(
            date: snapshot.generatedAt, snapshot: snapshot, stackID: wordSetID == nil ? snapshot.stack(id: defaults.stackID)?.id : nil,
            wordSetID: wordSetID, sort: defaults.sort, showTranslations: true, missingConfiguredStack: false, missingConfiguredWordSet: false
        )
    }

    /// The order of a set is lost with the set.
    private func choose(stackID: UUID?) {
        update {
            $0.stackID = stackID
            $0.wordSetID = nil
            if $0.sort == .manual { $0.sort = .dueFirst }
        }
    }

    private func update(_ change: (inout WidgetDefaults) -> Void) {
        change(&app.preferences.preferences.widgetDefaults)
        app.maintenance.publishSnapshot()
    }
}
