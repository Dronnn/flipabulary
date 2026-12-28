import Foundation

extension UUID {
    /// Which of the five colors a word has, everywhere the same.
    var colorIndex: Int { uuidString.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 5 } }
}
