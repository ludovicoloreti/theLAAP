// Build-time AppKit drawing: correct pixel sizes, no Quick Look or Python.
import Cocoa

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        NSColor(srgbRed: 0.09, green: 0.11, blue: 0.13, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 1024, height: 1024), xRadius: 220, yRadius: 220).fill()
        for (y, width, color): (CGFloat, CGFloat, NSColor) in [
            (576, 724, NSColor(srgbRed: 0.49, green: 0.83, blue: 0.99, alpha: 1)),
            (406, 470, NSColor(srgbRed: 0.77, green: 0.71, blue: 0.99, alpha: 1)),
            (236, 280, NSColor(srgbRed: 0.29, green: 0.87, blue: 0.50, alpha: 1))
        ] {
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: 150, y: y, width: width, height: 118), xRadius: 24, yRadius: 24).fill()
        }
        NSColor(srgbRed: 0.98, green: 0.75, blue: 0.14, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 768, y: 421, width: 88, height: 88)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
