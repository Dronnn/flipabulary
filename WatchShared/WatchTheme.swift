import NaturalLanguage
import SwiftUI
import UIKit

/// The watch is always dark, the tiles have the strong colors.
enum WatchColor {
    static let tiles = [rgb(0xEFA686), rgb(0xB99AE0), rgb(0x8CC7A0), rgb(0x74B7E0), rgb(0xD9BC6C)]
    static let ink = rgb(0x1E1B17)
    static let text = rgb(0xF3EDE2)
    static let secondary = rgb(0xBDB6A7)
    static let row = rgb(0x2A2620)
    static let track = rgb(0x4A4843)
    static let accent = rgb(0xD3A96D)
    static let success = tiles[2]

    static func tile(_ id: UUID) -> Color { tiles[id.colorIndex] }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum WatchFont {
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .rounded) }

    /// The size at which the longest part of a text stays in one line. Below `smallest` it is broken instead.
    static func size(for text: String, largest: CGFloat, smallest: CGFloat, width: CGFloat) -> CGFloat {
        let plain = UIFont.systemFont(ofSize: largest, weight: .bold)
        let font = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: largest) } ?? plain
        let longest = text.split(whereSeparator: \.isWhitespace)
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        // A little room to spare: one letter in the next line looks worse than a smaller word.
        return longest * 1.06 > width ? max(smallest, largest * width / (longest * 1.06)) : largest
    }
}

extension String {
    /// With places where a long word may be parted. `context` helps to find out the language.
    func hyphenated(context: String? = nil, from letters: Int = 14) -> String {
        guard split(whereSeparator: \.isWhitespace).contains(where: { $0.count >= letters }),
              let language = NLLanguageRecognizer.dominantLanguage(for: [self, context].compactMap(\.self).joined(separator: " ")) else { return self }
        let locale = Locale(identifier: language.rawValue) as CFLocale
        guard CFStringIsHyphenationAvailableForLocale(locale) else { return self }
        let text = NSMutableString(string: self)
        var end = text.length
        while true {
            let place = CFStringGetHyphenationLocationBeforeIndex(self as CFString, end, CFRange(location: 0, length: utf16.count), 0, locale, nil)
            guard place != kCFNotFound, place > 0 else { return text as String }
            text.insert("\u{AD}", at: place)
            end = place
        }
    }
}
