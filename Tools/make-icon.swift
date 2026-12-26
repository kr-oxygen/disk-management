// Draws the app icon: a treemap on a dark plate. Run from the project root: swift Tools/make-icon.swift
import AppKit

let folder = "Sources/App/Assets.xcassets/AppIcon.appiconset"

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// Coordinates in a 1024×1024 grid, origin at the bottom left.
func drawIcon() {
    // An 824×824 plate with margins is the standard macOS icon shape.
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: color(0x2B3440), ending: color(0x161B22))!.draw(in: plate, angle: -90)

    let tiles: [(NSRect, Int)] = [
        (NSRect(x: 212, y: 212, width: 330, height: 600), 0x338CED),
        (NSRect(x: 566, y: 502, width: 246, height: 310), 0xF47230),
        (NSRect(x: 566, y: 212, width: 111, height: 266), 0x5BA6F5),
        (NSRect(x: 701, y: 212, width: 111, height: 266), 0x8A94A3),
    ]
    for (rect, hex) in tiles {
        color(hex).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 36, yRadius: 36).fill()
    }
}

func png(pixels: Int) -> Data {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return image.representation(using: .png, properties: [:])!
}

var entries: [String] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)@\(scale)x.png"
        try png(pixels: size * scale).write(to: URL(filePath: "\(folder)/\(name)"))
        entries.append(#"    { "idiom": "mac", "size": "\#(size)x\#(size)", "scale": "\#(scale)x", "filename": "\#(name)" }"#)
    }
}
let contents = """
{
  "images": [
\(entries.joined(separator: ",\n"))
  ],
  "info": { "author": "xcode", "version": 1 }
}

"""
try contents.write(toFile: "\(folder)/Contents.json", atomically: true, encoding: .utf8)
