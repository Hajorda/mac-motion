import AppKit

// Draws the app icon into an .iconset folder: swift make-icon.swift <folder>
let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels)
    let tile = NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8),
                            xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(starting: NSColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1),
               ending: NSColor(red: 0.13, green: 0.17, blue: 0.24, alpha: 1))!.draw(in: tile, angle: 90)
    for (radius, alpha) in [(0.29, 0.18), (0.22, 0.35), (0.14, 1.0)] {
        NSColor(red: 0.16, green: 0.72, blue: 0.60, alpha: alpha).setFill()
        let r = s * radius
        NSBezierPath(ovalIn: NSRect(x: s / 2 - r, y: s / 2 - r, width: r * 2, height: r * 2)).fill()
    }
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: s * 0.52, y: s * 0.52, width: s * 0.07, height: s * 0.07)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size).png"))
    try render(size * 2).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size)@2x.png"))
}
