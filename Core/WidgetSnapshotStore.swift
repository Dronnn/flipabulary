import Foundation

/// The words for the widgets, one file in the folder that the app shares with them.
struct WidgetSnapshotStore: Sendable {
    static let appGroupID = "group.com.mrmaier.flipabulary"

    static let shared = WidgetSnapshotStore(
        fileURL: FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent("widget-snapshot.json", isDirectory: false)
    )

    /// Nil where the app may not use the shared folder.
    let fileURL: URL?

    func save(_ snapshot: WidgetSnapshot) throws {
        // Without the folder the widgets keep the old words: the caller has to know.
        guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: fileURL, options: .atomic)
    }

    func load() -> WidgetSnapshot? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data),
              snapshot.schemaVersion <= WidgetSnapshot.currentSchemaVersion else { return nil }
        return snapshot
    }

    /// Up to 1.6 the same words were kept in the shared settings a second time.
    static func removeOldCopy() {
        UserDefaults(suiteName: appGroupID)?.removeObject(forKey: "flipabulary.widgetSnapshot.v1")
    }
}
