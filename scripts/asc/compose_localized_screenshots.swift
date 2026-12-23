import AppKit
import Foundation

struct Screen {
    let slug: String
    let line1: String
    let line2: String
    let subhead: String
}

// Usage: compose_localized_screenshots.swift <raw dir> <captions dir> <output dir> <language>...
// Raw files: <raw dir>/<device>/<language>-<screen>.png
let arguments = CommandLine.arguments
guard arguments.count > 4 else { fatalError("usage: <raw dir> <captions dir> <output dir> <language>...") }
let rawDirectory = arguments[1], captionsDirectory = arguments[2], outputDirectory = arguments[3]
let order = ["words", "practice", "pairs", "review", "widgets", "editor", "statistics", "stackSettings"]

struct Texts: Decodable {
    let captions: [String: [String]]
}

func screens(for language: String) -> [Screen] {
    let data = try! Data(contentsOf: URL(fileURLWithPath: "\(captionsDirectory)/\(language).json"))
    let captions = try! JSONDecoder().decode(Texts.self, from: data).captions
    return order.map { Screen(slug: $0, line1: captions[$0]![0], line2: captions[$0]![1], subhead: captions[$0]![2]) }
}

struct Device {
    let key: String
    let source: String
    let width: Int
    let height: Int
    let isPad: Bool
    let hasIsland: Bool
    let frameFraction: CGFloat
}

let devices: [Device] = [
    Device(key: "iphone-69", source: "iphone", width: 1320, height: 2868, isPad: false, hasIsland: true, frameFraction: 0.765),
    Device(key: "iphone-63", source: "iphone", width: 1206, height: 2622, isPad: false, hasIsland: true, frameFraction: 0.765),
    Device(key: "duo", source: "duo", width: 1398, height: 2034, isPad: false, hasIsland: false, frameFraction: 0.72),
    Device(key: "ipad-13", source: "ipad", width: 2064, height: 2752, isPad: true, hasIsland: false, frameFraction: 0.73),
]

let cream = NSColor(srgbRed: 0.984, green: 0.969, blue: 0.933, alpha: 1)
let soft = NSColor(srgbRed: 0.965, green: 0.933, blue: 0.878, alpha: 1)
let charcoal = NSColor(srgbRed: 0.290, green: 0.282, blue: 0.263, alpha: 1)
let secondary = NSColor(srgbRed: 0.459, green: 0.443, blue: 0.373, alpha: 1)
let ochre = NSColor(srgbRed: 0.541, green: 0.416, blue: 0.227, alpha: 1)
let peach = NSColor(srgbRed: 0.965, green: 0.788, blue: 0.702, alpha: 1)
let lavender = NSColor(srgbRed: 0.863, green: 0.796, blue: 0.949, alpha: 1)
let mint = NSColor(srgbRed: 0.804, green: 0.914, blue: 0.839, alpha: 1)
let blue = NSColor(srgbRed: 0.663, green: 0.835, blue: 0.941, alpha: 1)

var activeWidth: CGFloat = 0
var activeHeight: CGFloat = 0

func drawText(_ text: String, x: CGFloat, top: CGFloat, width: CGFloat, font: NSFont,
              color: NSColor, tracking: CGFloat = 0) -> CGFloat {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byWordWrapping
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .kern: tracking,
        .paragraphStyle: paragraph,
    ]
    let attributed = NSAttributedString(string: text, attributes: attributes)
    let height = attributed.boundingRect(
        with: NSSize(width: width, height: 2000),
        options: [.usesLineFragmentOrigin, .usesFontLeading]
    ).height
    let y = activeHeight - top - height
    attributed.draw(with: NSRect(x: x, y: y, width: width, height: height),
                    options: [.usesLineFragmentOrigin, .usesFontLeading])
    return height
}

/// The largest size at which every line fits, so long languages do not wrap.
func fittingSize(_ lines: [String], weight: NSFont.Weight, size: CGFloat, width: CGFloat) -> CGFloat {
    let widest = lines.map {
        NSAttributedString(string: $0, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
    }.max() ?? 0
    return widest > width * 0.98 ? size * width * 0.98 / widest : size
}

func render(_ screen: Screen, device: Device, language: String) -> String {
    activeWidth = CGFloat(device.width)
    activeHeight = CGFloat(device.height)
    let width = activeWidth
    let height = activeHeight

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: device.width,
        pixelsHigh: device.height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("bitmap")
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high

    let canvas = NSRect(x: 0, y: 0, width: width, height: height)
    cream.setFill()
    canvas.fill()
    NSGradient(colors: [cream, soft])?.draw(in: canvas, angle: -90)

    let glow = NSBezierPath(ovalIn: NSRect(
        x: width * 0.55, y: height - height * 0.22,
        width: width * 0.7, height: width * 0.7
    ))
    ochre.withAlphaComponent(0.05).setFill()
    glow.fill()

    let dots: [(NSColor, CGFloat, CGFloat, CGFloat)] = [
        (peach, 0.08, 0.16, 0.07), (lavender, 0.08, 0.28, 0.05),
        (mint, 0.08, 0.38, 0.04), (blue, 0.08, 0.47, 0.03),
    ]
    for (color, xf, yf, size) in dots {
        color.withAlphaComponent(0.55).setFill()
        let diameter = width * size
        NSBezierPath(ovalIn: NSRect(
            x: width * xf, y: height * yf, width: diameter, height: diameter
        )).fill()
    }

    let scale = width / (device.isPad ? 2064.0 : 1320.0)
    let labelSize = (device.isPad ? 30.0 : 24.0) * scale
    let margin = width * (device.isPad ? 0.054 : 0.064)
    let textWidth = width - margin * 2
    let headlineSize = fittingSize([screen.line1, screen.line2], weight: .bold, size: (device.isPad ? 132.0 : 128.0) * scale, width: textWidth)
    let subheadSize = fittingSize([screen.subhead], weight: .regular, size: (device.isPad ? 54.0 : 48.0) * scale, width: textWidth)

    let frameWidth = width * device.frameFraction
    let frameHeight = height * device.frameFraction
    let frameX = (width - frameWidth) / 2
    let frameY = height * 0.018
    let frameRect = NSRect(x: frameX, y: frameY, width: frameWidth, height: frameHeight)
    let frameTop = frameY + frameHeight
    let frameTopInset = height - frameTop

    let subheadHeight = subheadSize * 1.35
    let subTop = frameTopInset - subheadHeight - height * 0.012
    let line2Top = subTop - subheadSize * 0.35 - headlineSize * 1.05
    let line1Top = line2Top - headlineSize * 0.98
    let labelTop = line1Top - labelSize * 1.6

    _ = drawText("FLIPABULARY", x: margin, top: labelTop,
                 width: textWidth, font: NSFont.systemFont(ofSize: labelSize, weight: .semibold),
                 color: ochre, tracking: labelSize * 0.33)
    _ = drawText(screen.line1, x: margin, top: line1Top,
                 width: textWidth, font: NSFont.systemFont(ofSize: headlineSize, weight: .bold),
                 color: charcoal)
    _ = drawText(screen.line2, x: margin, top: line2Top,
                 width: textWidth, font: NSFont.systemFont(ofSize: headlineSize, weight: .bold),
                 color: ochre)
    _ = drawText(screen.subhead, x: margin, top: subTop,
                 width: textWidth, font: NSFont.systemFont(ofSize: subheadSize, weight: .regular),
                 color: secondary)

    let frameRadius = frameWidth * (device.isPad ? 0.052 : 0.098)
    let screenRadius = frameRadius * 0.82
    let frame = NSBezierPath(roundedRect: frameRect, xRadius: frameRadius, yRadius: frameRadius)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor(srgbRed: 0.54, green: 0.42, blue: 0.23, alpha: 0.3)
    shadow.shadowBlurRadius = 48 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -16 * scale)
    shadow.set()
    NSColor(srgbRed: 0.10, green: 0.09, blue: 0.08, alpha: 1).setFill()
    frame.fill()
    NSGraphicsContext.saveGraphicsState()
    NSShadow().set()
    NSColor(srgbRed: 0.10, green: 0.09, blue: 0.08, alpha: 1).setFill()
    frame.fill()
    NSGraphicsContext.restoreGraphicsState()

    let inset = device.isPad ? frameWidth * 0.032 : max(5, frameWidth * 0.011)
    let screenRect = frameRect.insetBy(dx: inset, dy: inset)
    let screenshotPath = "\(rawDirectory)/\(device.source)/\(language)-\(screen.slug).png"
    guard let screenshot = NSImage(contentsOfFile: screenshotPath) else {
        fatalError("missing screenshot \(screenshotPath)")
    }

    NSGraphicsContext.saveGraphicsState()
    let clip = NSBezierPath(roundedRect: screenRect, xRadius: screenRadius, yRadius: screenRadius)
    clip.addClip()
    let sourceSize = screenshot.size
    let sourceAspect = sourceSize.width / sourceSize.height
    let targetAspect = screenRect.width / screenRect.height
    let drawRect: NSRect
    if sourceAspect > targetAspect {
        let drawHeight = screenRect.height
        let drawWidth = drawHeight * sourceAspect
        drawRect = NSRect(x: screenRect.midX - drawWidth / 2, y: screenRect.minY,
                          width: drawWidth, height: drawHeight)
    } else {
        let drawWidth = screenRect.width
        let drawHeight = drawWidth / sourceAspect
        drawRect = NSRect(x: screenRect.minX, y: screenRect.maxY - drawHeight,
                          width: drawWidth, height: drawHeight)
    }
    screenshot.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()

    if device.hasIsland {
        let islandWidth = frameWidth * 0.225
        let islandHeight = frameWidth * 0.053
        let island = NSRect(
            x: frameRect.midX - islandWidth / 2,
            y: frameTop - inset - islandHeight - frameWidth * 0.017,
            width: islandWidth,
            height: islandHeight
        )
        NSColor.black.setFill()
        NSBezierPath(roundedRect: island, xRadius: islandHeight / 2,
                     yRadius: islandHeight / 2).fill()
    }

    let rim = NSBezierPath(roundedRect: frameRect.insetBy(dx: 1, dy: 1),
                           xRadius: frameRadius - 1, yRadius: frameRadius - 1)
    ochre.withAlphaComponent(0.22).setStroke()
    rim.lineWidth = 2
    rim.stroke()

    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.95]) else {
        fatalError("jpeg")
    }
    let outputDir = URL(fileURLWithPath: "\(outputDirectory)/\(language)/\(device.key)", isDirectory: true)
    try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
    let url = outputDir.appendingPathComponent("\(screen.slug).jpg")
    try? data.write(to: url)
    return url.path
}

for language in arguments.dropFirst(4) {
    let screens = screens(for: language)
    for device in devices {
        for screen in screens { _ = render(screen, device: device, language: language) }
    }
    print(language)
}
