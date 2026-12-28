import Foundation

/// The words and the choices on the watch, shared by the app and its widgets.
enum WatchStore {
    static let defaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard

    private static let fileURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshotStore.appGroupID)?
        .appendingPathComponent("words", isDirectory: false)

    static func loadWords() -> WatchCopy? {
        fileURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? WatchCopy(encoded: $0) }
    }

    static func save(_ words: Data) throws {
        guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
        // Also readable while the watch is locked: the watch face shows words then.
        try words.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func read<T: Decodable>(_ key: Key) -> T? {
        defaults.data(forKey: key.rawValue).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    static func write(_ value: some Encodable, _ key: Key) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key.rawValue)
    }

    enum Key: String {
        case choice = "watch.choice"
        case place = "watch.place"
        case word = "watch.word"
        case showsList = "watch.showsList"
        case opensAll = "watch.opensAll"
        case checked = "watch.checked"
    }
}
