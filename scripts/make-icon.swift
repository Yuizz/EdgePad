// Draws Resources/AppIcon.icns. Run it after changing the design: swift scripts/make-icon.swift
import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
}

/// Ellipse centered on the middle of the right edge, clockwise from its right end, without the stretches
/// in `gaps`, given in hundredths of its length.
func ridge(radii: NSSize, gaps: [ClosedRange<Double>]) -> NSBezierPath {
    let points = (0...1440).map { step in
        let angle = Double(step) / 1440 * 2 * .pi
        return NSPoint(x: 100 + radii.width * cos(angle), y: 50 - radii.height * sin(angle))
    }
    let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
    let total = lengths.reduce(0, +)
    let path = NSBezierPath()
    var walked = 0.0, drawing = false
    for (index, length) in lengths.enumerated() {
        let place = walked / total * 100
        if gaps.contains(where: { $0.contains(place) }) { drawing = false } else {
            if !drawing { path.move(to: points[index]) }
            path.line(to: points[index + 1])
            drawing = true
        }
        walked += length
    }
    return path
}

func icon(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // Drawn on a 100-point square that covers the 824 of 1024 pixels Apple's grid gives to the tile.
    let transform = NSAffineTransform()
    transform.scale(by: Double(pixels) / 1024)
    transform.translateX(by: 100, yBy: 100)
    transform.scale(by: 8.24)
    transform.concat()

    // A fingerprint that comes out of the right edge, its inner ridges lit like a level.
    let tile = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 100, height: 100), xRadius: 22.5, yRadius: 22.5)
    color(0x17171A).setFill()
    tile.fill()
    tile.addClip()
    let gaps: [[ClosedRange<Double>]] = [[], [30...37], [41...48, 57...64], [35...42], [44...51, 63...70]]
    for (index, gaps) in gaps.enumerated() {
        let path = ridge(radii: NSSize(width: 10 + 12 * Double(index), height: 15 + 12.5 * Double(index)), gaps: gaps)
        path.lineWidth = 6.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color(index < 3 ? 0xFFFFFF : 0x4A4A52).setStroke()
        path.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try icon(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try icon(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let tool = try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"])
tool.waitUntilExit()
exit(tool.terminationStatus)
