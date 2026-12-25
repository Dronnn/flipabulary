import Foundation

extension KeyedDecodingContainer {
    /// Leaves the value as it is when the key is missing or cannot be read.
    func read<T: Decodable>(_ key: Key, into value: inout T) {
        if let saved = try? decode(T.self, forKey: key) { value = saved }
    }

    /// Drops only the elements that cannot be read. Nil without a readable list.
    func readList<T: Decodable>(_ key: Key) -> [T]? {
        try? decode([LossyElement<T>].self, forKey: key).compactMap(\.value)
    }
}

private struct LossyElement<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}
