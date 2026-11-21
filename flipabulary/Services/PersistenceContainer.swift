import Foundation
import SwiftData

struct PersistenceBootstrap {
    let container: ModelContainer
    /// The system's description of why the library could not be opened; the app words the message.
    let storageErrorDetail: String?
    let isUsingFallback: Bool
}

enum PersistenceContainer {
    static func make() -> PersistenceBootstrap? {
        let schema = FlipabularySchema.schema

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestInMemory") {
            return makeInMemory(schema: schema)
        }
        #endif

        do {
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            let container = try open(configuration)
            return PersistenceBootstrap(container: container, storageErrorDetail: nil, isUsingFallback: false)
        } catch {
            // Do not delete or recreate the store. Fall back to memory and show a recoverable message.
            guard let fallback = makeInMemory(schema: schema) else { return nil }
            return PersistenceBootstrap(
                container: fallback.container,
                storageErrorDetail: error.localizedDescription,
                isUsingFallback: true
            )
        }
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

    private static func makeInMemory(schema: Schema) -> PersistenceBootstrap? {
        do {
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return PersistenceBootstrap(container: container, storageErrorDetail: nil, isUsingFallback: false)
        } catch {
            return nil
        }
    }
}
