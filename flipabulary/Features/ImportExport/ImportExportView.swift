import SwiftUI
import UniformTypeIdentifiers

struct ImportExportView: View {
    @Environment(AppEnvironment.self) private var app

    @State private var selectedStackID: UUID?
    @State private var flow = ImportFlow()
    @State private var errorMessage: String?

    @State private var exportDocument: ExportFileDocument?
    @State private var exportContentType: UTType = .commaSeparatedText
    @State private var exportFileName = "Flipabulary"
    @State private var isExporterPresented = false

    init(stackID: UUID? = nil) { _selectedStackID = State(initialValue: stackID) }

    private var stacks: [VocabularyStack] { app.library.stacks() }

    private var selectedStack: VocabularyStack? {
        // A chosen stack that is gone is not replaced: the file would hold other words.
        selectedStackID == nil ? app.library.defaultStack() : app.library.stack(id: selectedStackID)
    }

    var body: some View {
        GeometryReader { proxy in
            let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    intro
                    importSection
                    if let problem = flow.errorMessage { InlineMessage(text: problem).accessibilityIdentifier("import.problem") }
                    withoutList
                    supportedFormats
                    exportSection
                    if let errorMessage { InlineMessage(text: errorMessage) }
                    notes
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, mode.inset)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .pageBackground()
            .navigationTitle("Import & Export")
            .navigationBarTitleDisplayMode(.large)
        }
        .importsLists(flow)
        .onChange(of: app.router.fileToImport, initial: true) { _, url in
            guard let url else { return }
            app.router.fileToImport = nil
            let isAnki = ["apkg", "colpkg"].contains(url.pathExtension.lowercased())
            flow.open(url, format: isAnki ? .anki : .csv)
        }
        .fileExporter(
            isPresented: $isExporterPresented,
            document: exportDocument,
            contentType: exportContentType,
            defaultFilename: exportFileName
        ) { result in
            switch result {
            case .success:
                app.haptics.success()
                app.router.showToast(L10n.text("Exported."))
            case .failure:
                app.haptics.error()
                errorMessage = L10n.text("Export failed.")
            }
        }
    }

    private var intro: some View {
        Text("Bring your words from another app. Files are processed on this device.")
            .font(AppFont.body())
            .foregroundStyle(AppColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var importSection: some View {
        TitledGroup(title: "Import") {
            actionRow(
                title: "Paste text",
                subtitle: "A list from Quizlet, a table or a chat: copy it and paste it here.",
                systemImage: "doc.on.clipboard"
            ) {
                flow.paste()
            }
            .accessibilityIdentifier("import.paste")
            SettingsDivider(inset: 16)
            actionRow(
                title: "CSV or text file",
                subtitle: "Import words from a spreadsheet or text export.",
                systemImage: "tablecells"
            ) {
                flow.pickFile(.csv)
            }
            .accessibilityIdentifier("import.csv")
            SettingsDivider(inset: 16)
            actionRow(
                title: "Anki deck (.apkg)",
                subtitle: "Import decks exported from Anki.",
                systemImage: "rectangle.stack"
            ) {
                flow.pickFile(.anki)
            }
            .accessibilityIdentifier("import.anki")
        }
    }

    /// Nothing about AI where none is allowed.
    @ViewBuilder
    private var withoutList: some View {
        let sets = app.services.topicSets
        if sets.showsOwnAI {
            TitledGroup(title: "No list yet?") {
                actionRow(title: "A stack from your own AI", subtitle: "A ready request for any chat with an AI.", systemImage: "bubble.left") {
                    app.router.push(.ownAI)
                }
                .accessibilityIdentifier("import.ownAI")
                if sets.isOffered {
                    SettingsDivider(inset: 16)
                    actionRow(title: "Words by topic", subtitle: "20 words right in the app.", systemImage: "sparkles") {
                        app.openTopicSets(inNewStack: true)
                    }
                    .accessibilityIdentifier("import.topic")
                }
            }
        }
    }

    private var supportedFormats: some View {
        TitledGroup(title: "Supported import formats") {
            formatInfo(
                title: "CSV, TSV, and TXT",
                description: "One row per card. Headers can be Word, Translation, Example, Translated example, Phonetic, Part of speech, and Tags. Without headers, the first two columns are used as word and translation."
            )
            SettingsDivider(inset: 16)
            formatInfo(
                title: "Anki .apkg",
                description: "Legacy .apkg files with collection.anki2 or collection.anki21. Each Anki deck becomes a stack. In Anki, export with Support older Anki versions enabled."
            )
            SettingsDivider(inset: 16)
            formatInfo(
                title: "Modern Anki files",
                description: "If the file contains collection.anki21b, re-export it from Anki with Support older Anki versions enabled."
            )
        }
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: "Export")
            Text("Choose one stack. Each format says what it takes along.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Voice recordings and your progress stay in the app.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
            GroupedSurface {
                MenuRow(title: "Stack", value: selectedStack?.displayName ?? L10n.text("Choose stack")) {
                    ForEach(stacks) { stack in
                        Button(stack.displayName) { selectedStackID = stack.id }
                    }
                }
                .accessibilityIdentifier("export.stack")

                SettingsDivider(inset: 16)
                actionRow(title: "Export CSV", subtitle: "Words, examples, transcription and tags. Opens in any spreadsheet and can be imported again.", systemImage: "tablecells") {
                    export(.csv)
                }
                SettingsDivider(inset: 16)
                actionRow(title: "Anki text (.txt)", subtitle: "Word, translation and tags. Import into Anki with File > Import.", systemImage: "rectangle.stack") {
                    export(.anki)
                }
                SettingsDivider(inset: 16)
                actionRow(title: "Quizlet / Memrise (.txt)", subtitle: "Word and translation only, separated by a tab.", systemImage: "text.alignleft") {
                    export(.plain)
                }
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            InlineMessage(
                text: L10n.text("All imported cards start as New. Media and review history are not imported."),
                kind: .info
            )
            InlineMessage(
                text: L10n.text("Files are processed on this device and are not uploaded."),
                kind: .info
            )
        }
    }

    private func actionRow(
        title: String,
        subtitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppColor.accentStrong)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(AppFont.fieldValue())
                        .foregroundStyle(AppColor.textPrimary)
                    Text(LocalizedStringKey(subtitle))
                        .font(AppFont.caption())
                        .foregroundStyle(AppColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppColor.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func formatInfo(title: String, description: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title))
                .font(AppFont.fieldValue())
                .foregroundStyle(AppColor.textPrimary)
            Text(LocalizedStringKey(description))
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private enum ExportFormat {
        case csv
        case anki
        case plain
    }

    private func export(_ format: ExportFormat) {
        guard let stack = selectedStack else {
            errorMessage = L10n.text("Choose a stack to export.")
            return
        }
        errorMessage = nil
        let data = switch format {
        case .csv: ImportExportService.exportCSV(stack: stack)
        case .anki: ImportExportService.exportAnkiText(stack: stack)
        case .plain: ImportExportService.exportPlainText(stack: stack)
        }
        exportDocument = ExportFileDocument(data: data)
        exportContentType = format == .csv ? .commaSeparatedText : .plainText
        exportFileName = safeFileName(stack.displayName)
        isExporterPresented = true
    }

    private func safeFileName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Flipabulary" : String(cleaned.prefix(60))
    }
}

struct ExportFileDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [.commaSeparatedText, .tabSeparatedText, .plainText, .text]
    }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
