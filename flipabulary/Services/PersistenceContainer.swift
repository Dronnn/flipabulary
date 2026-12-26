import Foundation
import SwiftData

enum PersistenceContainer {
    /// Returns nil when the library cannot be opened. The file is left as it is, and the app must not run on a
    /// temporary library instead: words added there would be gone after closing the app.
    static func make(at url: URL? = nil) -> ModelContainer? {
        let schema = FlipabularySchema.schema
        if DebugLaunch.has("-UITestInMemory") {
            // A test that closes the app and opens it again keeps its words in a library of its own.
            let folder = URL.temporaryDirectory.appending(path: "UITestStore")
            if DebugLaunch.has("-UITestResetPreferences") { try? FileManager.default.removeItem(at: folder) }
            if DebugLaunch.has("-UITestKeepStore") {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return try? openStore(at: folder.appending(path: "library.store"))
            }
            return try? ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        }
        if DebugLaunch.has("-DebugStorageFailure") { return nil }
        if let url { return try? openStore(at: url) }
        return try? open(ModelConfiguration(schema: schema, isStoredInMemoryOnly: false))
    }

    /// Opens a library file the way the app does. Used by the shipped-store migration test.
    static func openStore(at url: URL) throws -> ModelContainer {
        try open(ModelConfiguration(schema: FlipabularySchema.schema, url: url))
    }

    private static func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: FlipabularySchema.schema,
            migrationPlan: FlipabularyMigrationPlan.self,
            configurations: [configuration]
        )
    }
}
