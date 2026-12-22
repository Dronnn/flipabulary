import Foundation

/// Three free days of use, not of the calendar. The list only grows: a changed clock takes no day away.
struct PracticeFreeDays: Equatable {
    static let limit = 3

    enum Status: Equatable {
        /// Practised today already.
        case today(left: Int)
        case ready(left: Int)
        case over
    }

    /// Keys of the days in the order of use, "2026-12-22".
    private(set) var used: [String]

    init(used: [String] = []) {
        var known: Set<String> = []
        self.used = Array(used.filter { known.insert($0).inserted }.prefix(Self.limit))
    }

    func status(on day: String) -> Status {
        let left = Self.limit - used.count
        if used.contains(day) { return .today(left: left) }
        return left > 0 ? .ready(left: left) : .over
    }

    mutating func use(_ day: String) {
        guard case .ready = status(on: day) else { return }
        used.append(day)
    }
}
