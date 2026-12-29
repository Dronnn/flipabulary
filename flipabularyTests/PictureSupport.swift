import SwiftUI
import XCTest
@testable import flipabulary

/// Pictures of views, compared with the approved ones in `ReferencePictures`.
///
/// To approve a new look, run the test with `TEST_RUNNER_RECORD_PICTURES=1`, look at every changed file, build again
/// and run without it. A recording run is always red, so it cannot pass for a comparison.
@MainActor
enum Picture {
    /// The approved pictures come from this system. Another one draws bars, controls and letters a little differently.
    static let system = (major: 27, minor: 3, screenScale: CGFloat(3))
    static let scale: CGFloat = 1.5
    static let screen = CGSize(width: 402, height: 874)
    /// The two wide layouts: an upright 13-inch iPad and an open iPhone Duo.
    static let pad = CGSize(width: 1_032, height: 1_376), duo = CGSize(width: 890, height: 626)

    /// What bars and corners of the device take. Nil for a widget, which has none.
    private static func insets(_ size: CGSize) -> (top: CGFloat, bottom: CGFloat)? {
        size == screen ? (62, 34) : isWide(size) ? (24, 20) : nil
    }

    private static func isWide(_ size: CGSize) -> Bool { size == pad || size == duo }
    /// A wide picture is large, and its details are in the normal ones.
    private static func scale(_ size: CGSize) -> CGFloat { isWide(size) ? 1 : scale }

    static var isRecording: Bool { ProcessInfo.processInfo.environment["RECORD_PICTURES"] == "1" }

    static func skipOnOtherSystems() throws {
        let now = ProcessInfo.processInfo.operatingSystemVersion, scale = UIScreen.main.scale
        try XCTSkipUnless(
            now.majorVersion == system.major && now.minorVersion == system.minor && scale == system.screenScale && UIDevice.current.userInterfaceIdiom == .phone,
            "The reference pictures belong to an iPhone with iOS \(system.major).\(system.minor) and a \(Int(system.screenScale))x screen, "
                + "this is iOS \(now.majorVersion).\(now.minorVersion) at \(Int(scale))x"
        )
    }

    /// Puts the view into a window of the running app, so that scroll views, materials and controls are drawn too.
    static func window(_ view: some View, size: CGSize, isDark: Bool, text: UIContentSizeCategory) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = isDark ? .dark : .light
        window.traitOverrides.preferredContentSizeCategory = text
        if isWide(size) { window.traitOverrides.horizontalSizeClass = .regular }
        let typeSize = DynamicTypeSize(text) ?? .large
        scaleFonts(for: text)
        let host = UIHostingController(rootView: view.dynamicTypeSize(typeSize).transaction { $0.animation = nil; $0.disablesAnimations = true })
        host.traitOverrides.preferredContentSizeCategory = text
        window.rootViewController = host
        window.isHidden = false
        if let insets = insets(size) {
            let own = window.safeAreaInsets
            host.additionalSafeAreaInsets = UIEdgeInsets(top: insets.top - own.top, left: 0, bottom: insets.bottom - own.bottom, right: 0)
        } else {
            host.safeAreaRegions = []
        }
        return window
    }

    /// The fonts of the app are scaled by the text size of iOS, which a window cannot change.
    private static func scaleFonts(for text: UIContentSizeCategory?) {
        let method = class_getInstanceMethod(UIFontMetrics.self, #selector(UIFontMetrics.scaledValue(for:)))!
        let system = systemScaling ?? method_getImplementation(method)
        systemScaling = system
        guard let text else { return _ = method_setImplementation(method, system) }
        let traits = UITraitCollection(preferredContentSizeCategory: text)
        let scale: @convention(block) (UIFontMetrics, CGFloat) -> CGFloat = { $0.scaledValue(for: $1, compatibleWith: traits) }
        method_setImplementation(method, imp_implementationWithBlock(scale))
    }

    private static var systemScaling: IMP?

    static func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        scaleFonts(for: nil)
    }

    static func shot(_ window: UIWindow) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale(window.bounds.size)
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    static func reference(_ name: String) -> UIImage? {
        Bundle(for: PictureTests.self).url(forResource: name, withExtension: "png")
            .flatMap { try? Data(contentsOf: $0) }.flatMap(UIImage.init(data:))
    }

    static func record(_ image: UIImage, _ name: String) throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("ReferencePictures")
        let small = Pixels(image)?.withFewColors.flatMap { UIImage(cgImage: $0).pngData() }
        try XCTUnwrap(small ?? image.pngData()).write(to: folder.appendingPathComponent(name + ".png"))
    }

    // MARK: Comparison

    struct Difference {
        let text: String
        var picture: UIImage?
    }

    /// Nil when both look the same. A pixel may be a little off, as at the edge of a letter. The picture is judged in
    /// squares of 10 points: a lost letter or a moved row fills some of them, however large the picture is.
    static func difference(_ actual: UIImage, _ expected: UIImage) -> Difference? {
        let scale = actual.scale
        guard let new = Pixels(actual), let old = Pixels(expected) else { return Difference(text: "a picture cannot be read") }
        guard new.width == old.width, new.height == old.height else {
            return Difference(text: "the size is \(new.width)x\(new.height), not \(old.width)x\(old.height)")
        }
        let pixelTolerance = 16, square = Int(10 * scale), allowedInSquare = square * square / 20
        let columns = (new.width + square - 1) / square
        var squares = [Int](repeating: 0, count: columns * ((new.height + square - 1) / square)), all = 0
        var marked = old.bytes.map { 191 + $0 / 4 }
        for index in 0..<(new.width * new.height) {
            let at = index * 4
            let isSame = new.bytes[at] == old.bytes[at] && new.bytes[at + 1] == old.bytes[at + 1] && new.bytes[at + 2] == old.bytes[at + 2]
            let isOff = !isSame && (0..<3).contains { abs(Int(new.bytes[at + $0]) - Int(old.bytes[at + $0])) > pixelTolerance }
            guard isOff else { continue }
            (marked[at], marked[at + 1], marked[at + 2]) = (255, 0, 0)
            all += 1
            squares[index / new.width / square * columns + index % new.width / square] += 1
        }
        guard let worst = squares.indices.max(by: { squares[$0] < squares[$1] }), squares[worst] > allowedInSquare else { return nil }
        let place = CGPoint(x: CGFloat(worst % columns * square) / scale, y: CGFloat(worst / columns * square) / scale)
        let bad = squares.count { $0 > allowedInSquare }
        return Difference(
            text: "\(all) pixels are different, \(bad) squares are over the limit, the worst at \(place)",
            picture: Pixels(width: new.width, height: new.height, bytes: marked).image
        )
    }

    private struct Pixels {
        let width: Int, height: Int
        var bytes: [UInt8]

        init(width: Int, height: Int, bytes: [UInt8]) { (self.width, self.height, self.bytes) = (width, height, bytes) }

        init?(_ image: UIImage) {
            guard let picture = image.cgImage else { return nil }
            self.init(width: picture.width, height: picture.height, bytes: .init(repeating: 0, count: picture.width * picture.height * 4))
            guard let context = Self.context(&bytes, width, height) else { return nil }
            context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        /// At most 256 colors, for a file half as large. Nil when a pixel would change visibly.
        var withFewColors: CGImage? {
            var counts: [UInt32: Int] = [:]
            for at in stride(from: 0, to: bytes.count, by: 4) { counts[color(at), default: 0] += 1 }
            var table = counts.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(128).map(\.key)
            func distance(_ one: UInt32, _ other: UInt32) -> Int {
                max(abs(Int(one >> 16) - Int(other >> 16)), abs(Int(one >> 8 & 255) - Int(other >> 8 & 255)), abs(Int(one & 255) - Int(other & 255)))
            }
            // The color of the table that is nearest to each color. The rest of the table goes to those that are worst off.
            var nearest: [UInt32: (place: Int, distance: Int)] = [:]
            for color in counts.keys.sorted() {
                nearest[color] = table.indices.map { ($0, distance(color, table[$0])) }.min { $0.1 < $1.1 }
            }
            while table.count < 256, let worst = nearest.max(by: { ($0.value.distance, $0.key) < ($1.value.distance, $1.key) }), worst.value.distance > 0 {
                table.append(worst.key)
                for (color, known) in nearest {
                    let distance = distance(color, worst.key)
                    if distance < known.distance { nearest[color] = (table.count - 1, distance) }
                }
            }
            guard nearest.values.allSatisfy({ $0.distance <= 8 }) else { return nil }
            let data = Data(stride(from: 0, to: bytes.count, by: 4).map { UInt8(nearest[color($0)]!.place) })
            guard let provider = CGDataProvider(data: data as CFData),
                  let space = CGColorSpace(
                    indexedBaseSpace: CGColorSpace(name: CGColorSpace.sRGB)!, last: table.count - 1, colorTable: table.flatMap { [UInt8($0 >> 16), UInt8($0 >> 8 & 255), UInt8($0 & 255)] }
                  ) else { return nil }
            return CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: space,
                bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            )
        }

        private func color(_ at: Int) -> UInt32 { UInt32(bytes[at]) << 16 | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) }

        var image: UIImage? {
            var bytes = bytes
            return Self.context(&bytes, width, height)?.makeImage().map(UIImage.init(cgImage:))
        }

        private static func context(_ bytes: UnsafeMutablePointer<UInt8>, _ width: Int, _ height: Int) -> CGContext? {
            CGContext(
                data: bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        }
    }
}

@MainActor
extension XCTestCase {
    /// Waits until the view looks like the approved picture: screens read their data after they appear.
    func checkPicture(
        _ name: String, size: CGSize? = nil, isDark: Bool = false, text: UIContentSizeCategory = .large,
        file: StaticString = #filePath, line: UInt = #line, @ViewBuilder _ view: () -> some View
    ) async throws {
        let window = try Picture.window(view(), size: size ?? Picture.screen, isDark: isDark, text: text)
        defer { Picture.close(window) }
        if Picture.isRecording {
            try Picture.record(try await settled(window), name)
            return XCTFail("\(name) was recorded. Look at it, build again and compare.", file: file, line: line)
        }
        guard let expected = Picture.reference(name) else {
            attach(try await settled(window), "\(name)-actual")
            return XCTFail("There is no reference picture \(name).png", file: file, line: line)
        }
        let end = ContinuousClock.now + .seconds(10)
        var actual: UIImage, difference: Picture.Difference?, same = 0
        repeat {
            try await Task.sleep(for: .milliseconds(100))
            actual = Picture.shot(window)
            let found = Picture.difference(actual, expected)
            // It must stay right: data may still come in after the first look.
            same = found == nil ? same + 1 : 0
            if same == 4 { return }
            difference = found ?? difference
        } while ContinuousClock.now < end
        attach(actual, "\(name)-actual")
        attach(expected, "\(name)-reference")
        if let picture = difference?.picture { attach(picture, "\(name)-difference") }
        XCTFail("\(name) does not look like its reference: \(difference?.text ?? "it changes all the time")", file: file, line: line)
    }

    /// The picture that has not changed for a second and a half.
    private func settled(_ window: UIWindow) async throws -> UIImage {
        var last = Picture.shot(window), same = 0
        for _ in 0..<80 where same < 15 {
            try await Task.sleep(for: .milliseconds(100))
            let next = Picture.shot(window)
            same = next.pngData() == last.pngData() ? same + 1 : 0
            last = next
        }
        XCTAssertGreaterThanOrEqual(same, 15, "The view does not come to rest")
        return last
    }

    private func attach(_ image: UIImage, _ name: String) {
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
