// Quo's disk image window, drawn rather than exported, like Search's one
// folder up. The window is Quo itself: a space in Dusk, tabs down the side
// that are the three things to do, and a page with the app, an arrow and
// Applications. The Finder draws the two icons and their names on top; this
// draws everything else.
//
// Run by build.sh from the repo's root (SEARCH_INSTALLER=Installer/Quo):
//   swift Installer/Quo/background.swift <folder>
// It writes background.png and background@2x.png; build.sh folds them into
// one background.tiff. The places here are the ones in Installer/Quo/dmg.py:
// change one, change the other. Colours and sizes are DESIGN.md's.

import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

/// The window's content, in points from the top-left, as the Finder measures.
/// Someone's tab, path and status bars, if they keep them on, come out of its
/// height: about 92 of it. So what matters sits a little above the middle, and
/// has room under it either way.
let window = CGSize(width: 720, height: 520)
/// The picture runs on past it. A Finder with its sidebar or tabs on opens the
/// window at a size of its own, and the space's colour then fills the rest,
/// where a picture cut to the window would stop at a hard edge.
let canvas = CGSize(width: 1440, height: 900)
let app = CGPoint(x: 331, y: 274)
let applications = CGPoint(x: 561, y: 274)

/// The page, and the column of tabs beside it.
let page = CGRect(x: 180, y: 38, width: window.width - 188, height: window.height - 46)
let column = CGRect(x: 8, y: 38, width: 164, height: page.height)

func hex(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: alpha)
}
func ink(_ alpha: CGFloat = 1) -> NSColor { hex(0x171717, alpha) }

func rounded(_ rect: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

/// Words with their middle at a height, from the left or centred on a point,
/// and how wide they came out.
@discardableResult
func write(_ words: String, _ size: CGFloat, _ weight: NSFont.Weight, _ colour: NSColor,
           at point: CGPoint, centred: Bool = false, tracking: CGFloat = 0) -> CGFloat {
    let text = NSAttributedString(string: words, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: colour, .kern: tracking * size,
    ])
    let box = text.size()
    text.draw(at: CGPoint(x: centred ? point.x - box.width / 2 : point.x, y: point.y - box.height / 2))
    return box.width
}

func symbol(_ name: String, _ size: CGFloat, _ colour: NSColor, at point: CGPoint) {
    let look = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        .applying(.init(paletteColors: [colour]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(look) else { fatalError("no symbol called \(name)") }
    let box = CGRect(x: point.x - image.size.width / 2, y: point.y - image.size.height / 2,
                     width: image.size.width, height: image.size.height)
    image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}

/// The space's colour: Dusk, corner to corner of the window and on past it.
func wash() {
    let dusk = [hex(0xC9D4FA), hex(0xE6CDF0), hex(0xF8CFCF), hex(0xF9D9BF)].map(\.cgColor)
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: dusk as CFArray, locations: [0, 0.45, 0.8, 1])!
    NSGraphicsContext.current!.cgContext.drawLinearGradient(
        gradient, start: .zero, end: CGPoint(x: window.width, y: window.height),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// Its grain, felt rather than seen. The same speckle every build, and gone
/// a little way past the window: noise doesn't compress, and over the whole
/// canvas it put megabytes on the download.
func grain(_ strength: CGFloat) {
    let side = 256
    let noise = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32)!
    var seed: UInt64 = 7
    for pixel in 0..<(side * side) {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        let alpha = UInt8(255 * strength * ((seed >> 40) & 1 == 0 ? 0.25 : 0.75))
        let level = (seed >> 33) & 1 == 0 ? 0 : alpha   // black or white, premultiplied
        for channel in 0..<3 { noise.bitmapData![pixel * 4 + channel] = level }
        noise.bitmapData![pixel * 4 + 3] = alpha
    }
    let tile = NSImage(size: CGSize(width: side / 2, height: side / 2))
    tile.addRepresentation(noise)
    let context = NSGraphicsContext.current!.cgContext
    let reach: CGFloat = 160
    context.saveGState()
    context.clip(to: CGRect(x: 0, y: 0, width: window.width + reach, height: window.height + reach))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    NSColor(patternImage: tile).setFill()
    CGRect(origin: .zero, size: canvas).fill(using: .sourceOver)
    // Faded out to the right and down, so it has no edge.
    let fade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                          colors: [hex(0, 1).cgColor, hex(0, 0).cgColor] as CFArray, locations: [0, 1])!
    context.setBlendMode(.destinationIn)
    for (from, to) in [(CGPoint(x: window.width, y: 0), CGPoint(x: window.width + reach, y: 0)),
                       (CGPoint(x: 0, y: window.height), CGPoint(x: 0, y: window.height + reach))] {
        context.drawLinearGradient(fade, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    context.endTransparencyLayer()
    context.restoreGState()
}

/// The icon's own Q, read from Icon/Quo.icon so there's one drawing of it.
/// Its path has only absolute M, C and Z in it.
let mark: CGPath = {
    let file = "Icon/Quo.icon/Assets/quo-q-vector.svg"
    guard let svg = try? String(contentsOfFile: file, encoding: .utf8),
          let start = svg.range(of: " d=\""),
          let end = svg.range(of: "\"", range: start.upperBound..<svg.endIndex)
    else { fatalError("no path in \(file)") }
    let scanner = Scanner(string: String(svg[start.upperBound..<end.lowerBound]))
    func point() -> CGPoint {
        guard let x = scanner.scanDouble(), let y = scanner.scanDouble() else { fatalError("a path in \(file) this can't read") }
        return CGPoint(x: x, y: y)
    }
    let path = CGMutablePath()
    while !scanner.isAtEnd {
        switch scanner.scanCharacter() {
        case "M": path.move(to: point())
        case "C": let one = point(), two = point(); path.addCurve(to: point(), control1: one, control2: two)
        case "Z": path.closeSubpath()
        default: fatalError("a path in \(file) this can't read")
        }
    }
    return path
}()

/// Quo's site icon: an ink tile with the Q low on the left.
func siteIcon(_ box: CGRect) {
    ink().setFill()
    rounded(box, box.width * 0.24).fill()
    let scale = box.width * 0.52 / mark.boundingBox.width
    var place = CGAffineTransform(translationX: box.minX + box.width * 0.17, y: box.minY + box.height * 0.32)
        .scaledBy(x: scale, y: scale)
    NSColor.white.setFill()
    NSBezierPath(cgPath: mark.copy(using: &place)!).fill()
}

func draw() {
    wash()
    grain(0.07)

    // The bar: back, forward and reload, then the address.
    let bar: CGFloat = 20
    symbol("chevron.left", 11, ink(0.28), at: CGPoint(x: page.minX + 12, y: bar))
    symbol("chevron.right", 11, ink(0.28), at: CGPoint(x: page.minX + 34, y: bar))
    symbol("arrow.clockwise", 11, ink(0.5), at: CGPoint(x: page.minX + 57, y: bar))
    let address = page.minX + 78
    let scheme = write("quo://", 13, .regular, ink(0.45), at: CGPoint(x: address, y: bar))
    write("install", 13, .medium, ink(), at: CGPoint(x: address + scheme, y: bar))

    // Pinned squares.
    let gap: CGFloat = 4
    let square = (column.width - gap * 2) / 3
    for (index, name) in ["envelope.fill", "calendar", "music.note"].enumerated() {
        let box = CGRect(x: column.minX + CGFloat(index) * (square + gap), y: column.minY, width: square, height: 34)
        ink(0.055).setFill()
        rounded(box, 8).fill()
        symbol(name, 13, ink(0.55), at: CGPoint(x: box.midX, y: box.midY))
    }

    // The tabs: what to do now, and what comes after.
    for (index, title) in ["Install Quo", "Open it", "Bring your things"].enumerated() {
        let row = CGRect(x: column.minX, y: column.minY + 46 + CGFloat(index) * 32, width: column.width, height: 30)
        let live = index == 0
        if live {
            ink(0.09).setFill()
            rounded(row, 8).fill()
            siteIcon(CGRect(x: row.minX + 9, y: row.midY - 7.5, width: 15, height: 15))
        } else {
            symbol(index == 1 ? "arrow.up.forward" : "shippingbox", 11.5, ink(0.5), at: CGPoint(x: row.minX + 16.5, y: row.midY))
        }
        write(title, 13, live ? .medium : .regular, ink(live ? 1 : 0.58), at: CGPoint(x: row.minX + 32, y: row.midY))
    }

    // The spaces along the bottom.
    let foot = column.maxY - 13
    ink(0.09).setFill()
    rounded(CGRect(x: column.midX - 37, y: foot - 12, width: 24, height: 24), 7).fill()
    symbol("house", 11.5, ink(), at: CGPoint(x: column.midX - 25, y: foot))
    symbol("briefcase", 11.5, ink(0.45), at: CGPoint(x: column.midX, y: foot))
    symbol("book", 11.5, ink(0.45), at: CGPoint(x: column.midX + 25, y: foot))
    symbol("plus", 11.5, ink(0.45), at: CGPoint(x: column.maxX - 12, y: foot))

    // The page: what to do, and the arrow that does it.
    NSColor.white.setFill()
    rounded(page, 10).fill()
    write("Drag Quo to Applications", 22, .semibold, ink(), at: CGPoint(x: page.midX, y: 136), centred: true, tracking: -0.01)

    let middle = (app.x + applications.x) / 2
    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: middle - 21, y: app.y))
    arrow.line(to: CGPoint(x: middle + 21, y: app.y))
    arrow.move(to: CGPoint(x: middle + 12, y: app.y - 9))
    arrow.line(to: CGPoint(x: middle + 21, y: app.y))
    arrow.line(to: CGPoint(x: middle + 12, y: app.y + 9))
    arrow.lineWidth = 2
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    ink().setStroke()
    arrow.stroke()
}

for (scale, name) in [(1, "background.png"), (2, "background@2x.png")] {
    let picture = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(canvas.width) * scale, pixelsHigh: Int(canvas.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!.retagging(with: .sRGB)!
    picture.size = canvas
    let context = NSGraphicsContext(bitmapImageRep: picture)!.cgContext
    // From the top-left, as the places above are.
    context.translateBy(x: 0, y: canvas.height)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    draw()
    try! picture.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}
