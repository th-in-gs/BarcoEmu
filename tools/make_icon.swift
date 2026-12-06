// Draws the app icon: a little CRT showing the Barco banner.
// Built and run by `make icon`; writes an .iconset directory given as argv[1].

import AppKit

func drawIcon(size: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    let s = size / 1024
    // Cabinet
    let body = NSBezierPath(roundedRect: NSRect(x: 90 * s, y: 130 * s, width: 844 * s, height: 760 * s),
                            xRadius: 120 * s, yRadius: 120 * s)
    NSGradient(starting: NSColor(calibratedWhite: 0.32, alpha: 1), ending: NSColor(calibratedWhite: 0.12, alpha: 1))!
        .draw(in: body, angle: -90)
    // Screen
    let screenRect = NSRect(x: 160 * s, y: 220 * s, width: 704 * s, height: 580 * s)
    let screen = NSBezierPath(roundedRect: screenRect, xRadius: 70 * s, yRadius: 70 * s)
    NSColor.black.setFill()
    screen.fill()
    NSGraphicsContext.saveGraphicsState()
    screen.addClip()
    // Red banner with white text, like the firmware's sign-on screen
    NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 1).setFill()
    NSRect(x: 160 * s, y: 450 * s, width: 704 * s, height: 190 * s).fill()
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 120 * s, weight: .bold),
        .foregroundColor: NSColor.white,
    ]
    let text = "BARCO" as NSString
    let ts = text.size(withAttributes: attrs)
    text.draw(at: NSPoint(x: 512 * s - ts.width / 2, y: 545 * s - ts.height / 2), withAttributes: attrs)
    // Mosaic blocks
    let colors: [NSColor] = [.systemYellow, .systemGreen, .cyan, .systemPink]
    for (i, c) in colors.enumerated() {
        c.setFill()
        NSRect(x: (210 + CGFloat(i) * 160) * s, y: 300 * s, width: 120 * s, height: 80 * s).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    // Stand
    NSColor(calibratedWhite: 0.2, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 380 * s, y: 70 * s, width: 264 * s, height: 70 * s), xRadius: 20 * s, yRadius: 20 * s).fill()
    img.unlockFocus()
    return img
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let img = drawIcon(size: CGFloat(px))
    guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { continue }
    try? png.write(to: out.appendingPathComponent("icon_\(name).png"))
}
