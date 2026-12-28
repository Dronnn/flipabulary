import Foundation
import Synchronization

/// The words and the choices on the watch, shared by the app and its widgets.
enum WatchStore {
    static let defaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard

    private static let fileURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshotStore.appGroupID)?
        .appendingPathComponent("words", isDirectory: false)

    /// The stored words were read or written since the launch: they need not be read again to know that they can be.
    private static let isReadable = Atomic(false)

    static func loadWords() -> WatchCopy? {
        let words = fileURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? WatchCopy(encoded: $0) }
        if words != nil { isReadable.store(true, ordering: .relaxed) }
        return words
    }

    static func save(_ words: Data, fingerprint: String?) throws {
        guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
        // Also readable while the watch is locked: the watch face shows words then.
        // Cut off in between, the watch does not know which words it has, and asks for them.
        defaults.removeObject(forKey: Key.fingerprint.rawValue)
        try words.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        defaults.set(fingerprint, forKey: Key.fingerprint.rawValue)
        isReadable.store(true, ordering: .relaxed)
    }

    /// Which words are stored here. Empty when the phone has to send them.
    static var fingerprint: String {
        guard isReadable.load(ordering: .relaxed) || loadWords() != nil else { return "" }
        return defaults.string(forKey: Key.fingerprint.rawValue) ?? ""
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
        case fingerprint = "watch.fingerprint"
    }
}
