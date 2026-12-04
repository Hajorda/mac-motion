import AppKit

// Draws the installer window background at 1x and 2x: swift make-dmg-background.swift <folder> [unsigned]
// `unsigned` adds the first-launch instructions an app that Apple has not notarized needs.
let folder = CommandLine.arguments[1]
let unsigned = CommandLine.arguments.contains("unsigned")
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

// Window size in points. Keep in step with make-dmg.sh.
let width: CGFloat = 640, height: CGFloat = 420
let teal = NSColor(srgbRed: 0.16, green: 0.72, blue: 0.60, alpha: 1)
let ink = NSColor(srgbRed: 0.09, green: 0.10, blue: 0.11, alpha: 1)
let muted = NSColor(srgbRed: 0.36, green: 0.39, blue: 0.42, alpha: 1)

/// `top` is measured from the top of the window, like Finder positions.
func text(_ string: String, top: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
    ]
    let bounds = string.size(withAttributes: attributes)
    string.draw(at: NSPoint(x: (width - bounds.width) / 2, y: height - top - bounds.height), withAttributes: attributes)
}

func render(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Light on purpose: Finder writes icon names in black over a background picture.
    NSGradient(starting: NSColor(srgbRed: 0.97, green: 0.975, blue: 0.98, alpha: 1),
               ending: NSColor(srgbRed: 0.90, green: 0.96, blue: 0.945, alpha: 1))!
        .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 90)

    text("Install Mac Motion", top: 34, size: 24, weight: .semibold, color: ink)
    text("Drag the app onto the Applications folder", top: 70, size: 13, weight: .regular, color: muted)

    // Fading dots lead from the app (x 170) to Applications (x 470).
    let middle = height - 200
    for (index, x) in stride(from: CGFloat(260), through: 352, by: 23).enumerated() {
        teal.withAlphaComponent(0.25 + CGFloat(index) * 0.18).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 3.5, y: middle - 3.5, width: 7, height: 7)).fill()
    }
    let head = NSBezierPath()
    head.move(to: NSPoint(x: 368, y: middle + 11))
    head.line(to: NSPoint(x: 381, y: middle))
    head.line(to: NSPoint(x: 368, y: middle - 11))
    head.lineWidth = 4.5
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    teal.setStroke()
    head.stroke()

    if unsigned {
        let box = NSRect(x: 40, y: 28, width: width - 80, height: 74)
        NSColor.white.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 14, yRadius: 14).fill()
        text("First launch: macOS will say it cannot verify the app", top: 332, size: 12, weight: .semibold, color: ink)
        text("Open System Settings ▸ Privacy & Security, then choose “Open Anyway”.", top: 355, size: 12,
             weight: .regular, color: muted)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try render(scale: 1).write(to: URL(fileURLWithPath: "\(folder)/background.png"))
try render(scale: 2).write(to: URL(fileURLWithPath: "\(folder)/background@2x.png"))
