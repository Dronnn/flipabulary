import SwiftUI
import UniformTypeIdentifiers

struct ImportExportView: View {
    @Environment(AppEnvironment.self) private var app

    @State private var selectedStackID: UUID?
    @State private var importFormat = ImportFormat.csv
    @State private var isImporterPresented = false
    @State private var pendingPlan: ImportPlan?
    /// Opens when the preview is closed.
    @State private var stackToFill: UUID?
    @State private var errorMessage: String?
    @State private var loadingTask: Task<Void, Never>?

    @State private var exportDocument: ExportFileDocument?
    @State private var exportContentType: UTType = .commaSeparatedText
    @State private var exportFileName = "Flipabulary"
    @State private var isExporterPresented = false

    private var stacks: [VocabularyStack] { app.library.stacks() }

    private var selectedStack: VocabularyStack? {
        app.library.stack(id: selectedStackID) ?? app.library.defaultStack()
    }

    private static let textTypes: [UTType] = [.commaSeparatedText, .tabSeparatedText, .plainText, .text]
    private static let ankiTypes = ["apkg", "colpkg"].compactMap { UTType(filenameExtension: $0) } + [.zip, .data]

    var body: some View {
        GeometryReader { proxy in
            let mode = AppMetrics.LayoutMode.resolve(width: proxy.size.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    intro
                    importSection
                    supportedFormats
                    exportSection
                    notes
                    if let errorMessage {
                        InlineMessage(text: errorMessage)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, mode.inset)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .pageBackground()
            .navigationTitle("Import & Export")
            .navigationBarTitleDisplayMode(.large)
            .overlay {
                if loadingTask != nil {
                    ProgressView()
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: importFormat == .csv ? Self.textTypes : Self.ankiTypes
        ) { result in
            handleImport(result, format: importFormat)
        }
        .onChange(of: app.router.fileToImport, initial: true) { _, url in
            guard let url else { return }
            app.router.fileToImport = nil
            pendingPlan = nil
            let isAnki = ["apkg", "colpkg"].contains(url.pathExtension.lowercased())
            handleImport(.success(url), format: isAnki ? .anki : .csv)
        }
        .sheet(item: $pendingPlan, onDismiss: {
            guard let stackID = stackToFill else { return }
            stackToFill = nil
            app.router.stackFill = StackFillLaunch(id: stackID)
        }) { plan in
            ImportPreviewView(plan: plan, onImported: report)
                .environment(app)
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
                title: "CSV or text file",
                subtitle: "Import words from a spreadsheet or text export.",
                systemImage: "tablecells"
            ) {
                chooseFile(.csv)
            }
            .accessibilityIdentifier("import.csv")
            SettingsDivider(inset: 16)
            actionRow(
                title: "Anki deck (.apkg)",
                subtitle: "Import decks exported from Anki.",
                systemImage: "rectangle.stack"
            ) {
                chooseFile(.anki)
            }
            .accessibilityIdentifier("import.anki")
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
            Text("Choose one stack. The export includes word, translation, examples, phonetic, part of speech, and tags where available.")
                .font(AppFont.caption())
                .foregroundStyle(AppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Voice recordings stay in the app.")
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
                actionRow(title: "Export CSV", subtitle: "Opens in any spreadsheet.", systemImage: "tablecells") {
                    export(.csv)
                }
                SettingsDivider(inset: 16)
                actionRow(title: "Anki text (.txt)", subtitle: "Import into Anki with File > Import.", systemImage: "rectangle.stack") {
                    export(.anki)
                }
                SettingsDivider(inset: 16)
                actionRow(title: "Quizlet / Memrise (.txt)", subtitle: "Plain tab-separated word and translation.", systemImage: "text.alignleft") {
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

    private func chooseFile(_ format: ImportFormat) {
        importFormat = format
        isImporterPresented = true
    }

    private func handleImport(_ result: Result<URL, Error>, format: ImportFormat) {
        errorMessage = nil
        guard case .success(let url) = result else {
            errorMessage = L10n.text("The file could not be read.")
            return
        }
        loadingTask?.cancel()
        loadingTask = Task {
            let plan: Result<ImportPlan, Error>
            do { plan = .success(try await Self.plan(from: url, format: format)) } catch { plan = .failure(error) }
            // Another file was opened meanwhile: that one counts.
            guard !Task.isCancelled else { return }
            switch plan {
            // Without the AI a list of words alone is no import.
            case .success(let plan) where plan.totalCards == 0 && !app.services.topicSets.isOffered:
                errorMessage = errorMessage(for: ImportExportError.noValidRows)
            case .success(let plan): pendingPlan = plan
            case .failure(let error): errorMessage = errorMessage(for: error)
            }
            loadingTask = nil
        }
    }

    /// Reads and parses in the background: a large deck takes seconds.
    private nonisolated static func plan(from url: URL, format: ImportFormat) async throws -> ImportPlan {
        try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer {
                if access { url.stopAccessingSecurityScopedResource() }
                // Some apps hand over a copy in our own inbox instead of their file. Only that one is ours to remove.
                let inbox = URL.documentsDirectory.appending(path: "Inbox").resolvingSymlinksInPath()
                if url.deletingLastPathComponent().resolvingSymlinksInPath().path == inbox.path {
                    try? FileManager.default.removeItem(at: url)
                }
            }
            let data = try Data(contentsOf: url)
            return switch format {
            case .csv: try ImportExportService.parseCSV(data: data, fileName: url.lastPathComponent)
            case .anki: try ImportExportService.parseAnki(data: data, fileName: url.lastPathComponent)
            }
        }.value
    }

    private func errorMessage(for error: Error) -> String {
        guard let error = error as? ImportExportError else {
            return L10n.text("Import failed.")
        }
        switch error {
        case .unreadableFile:
            return L10n.text("The file could not be read.")
        case .invalidCSV, .noValidRows:
            return L10n.text("No valid cards were found. Check the file and column layout.")
        case .modernAnki:
            return L10n.text("This Anki file uses the modern compressed format. Re-export it with Support older Anki versions enabled.")
        case .invalidAnki, .unsupportedArchive:
            return L10n.text("This file is not a supported Anki package.")
        case .emptyStack:
            return L10n.text("Choose a stack to export.")
        }
    }

    private func report(_ summary: ImportSummary) {
        summary.waiting.forEach { app.services.stackFills.keep($1, for: $0) }
        // The others wait in the settings of their stacks.
        stackToFill = summary.waiting.max { $0.value.count < $1.value.count }?.key
        guard stackToFill == nil else { return }
        var message = L10n.format("Imported %lld words.", summary.imported)
        if summary.skipped > 0 { message += " " + L10n.format("%lld rows were skipped.", summary.skipped) }
        let stackID = summary.stacks.count == 1 ? app.library.stack(named: summary.stacks[0])?.id : nil
        app.router.showToast(message, action: ToastAction(title: "Show words") { [app] in app.showWords(stackID: stackID) })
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
