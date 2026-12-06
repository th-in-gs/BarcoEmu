import AppKit

/// The monitor: draws the emulated picture inside a CRT bezel and turns Mac
/// key presses into codes for the display's serial editing keyboard.
final class ScreenView: NSView {
    var image: CGImage? { didSet { needsDisplay = true } }
    var onKeyCodes: ([UInt8]) -> Void = { _ in }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        // Cabinet
        NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
        bounds.fill()

        // Picture area with 4:3 aspect, centred
        let inset: CGFloat = 26
        let avail = bounds.insetBy(dx: inset, dy: inset)
        var w = avail.width, h = w * 3 / 4
        if h > avail.height { h = avail.height; w = h * 4 / 3 }
        let screen = NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)

        let bezel = NSBezierPath(roundedRect: screen.insetBy(dx: -14, dy: -14), xRadius: 22, yRadius: 22)
        NSGradient(starting: NSColor(calibratedWhite: 0.05, alpha: 1), ending: NSColor(calibratedWhite: 0.22, alpha: 1))?
            .draw(in: bezel, angle: 90)

        let glass = NSBezierPath(roundedRect: screen, xRadius: 18, yRadius: 18)
        NSGraphicsContext.saveGraphicsState()
        glass.addClip()
        NSColor.black.setFill()
        screen.fill()
        if let img = image, let ctx = NSGraphicsContext.current?.cgContext {
            ctx.interpolationQuality = .medium
            ctx.draw(img, in: screen)
            // Faint scanlines
            ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: 0.18).cgColor)
            let lines = 287
            let step = screen.height / CGFloat(lines)
            var y = screen.minY
            while y < screen.maxY {
                ctx.fill(CGRect(x: screen.minX, y: y, width: screen.width, height: max(0.5, step * 0.35)))
                y += step
            }
        }
        // Glass reflection
        NSGradient(starting: NSColor(calibratedWhite: 1, alpha: 0.06), ending: NSColor(calibratedWhite: 1, alpha: 0))?
            .draw(in: glass, angle: -60)
        NSGraphicsContext.restoreGraphicsState()

        // Focus hint
        if window?.firstResponder !== self {
            let hint = "Click the screen to use the keyboard" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(calibratedWhite: 0.6, alpha: 1),
            ]
            let size = hint.size(withAttributes: attrs)
            hint.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: 6), withAttributes: attrs)
        }
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self); needsDisplay = true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    override func keyDown(with event: NSEvent) {
        if let codes = ScreenView.codes(for: event) { onKeyCodes(codes) } else { super.keyDown(with: event) }
    }

    /// Maps a Mac key event to the codes the display's keyboard would send.
    static func codes(for event: NSEvent) -> [UInt8]? {
        let flags = event.modifierFlags
        if flags.contains(.command) { return nil }
        switch event.keyCode {
        case 126: return [BarcoKey.up.code]
        case 125: return [BarcoKey.down.code]
        case 123: return [BarcoKey.left.code]
        case 124: return [BarcoKey.right.code]
        case 36, 76: return [BarcoKey.enter.code]
        case 53: return [BarcoKey.escape.code]
        case 48: return [BarcoKey.lineEnd.code]
        case 51: return [BarcoKey.backspace.code, BarcoKey.deleteChar.code]  // backspace = left + delete
        case 117: return [BarcoKey.deleteChar.code]
        case 115: return [BarcoKey.home.code]
        case 119: return [BarcoKey.menu.code]
        case 116: return [BarcoKey.pageUp.code]
        case 121: return [BarcoKey.pageDown.code]
        case 114: return [BarcoKey.insertChar.code]   // Help / Insert key
        case 67: return [BarcoKey.overview.code]      // numeric keypad *
        default: break
        }
        let fkeys: [UInt16: BarcoKey] = [
            122: .f1, 120: .f2, 99: .f3, 118: .f4, 96: .f5, 97: .f6,
            98: .f7, 100: .f8, 101: .f9, 109: .f10, 103: .f11, 111: .f12,
        ]
        if let f = fkeys[event.keyCode] { return [f.code] }

        if flags.contains(.control), let ch = event.charactersIgnoringModifiers?.lowercased().unicodeScalars.first,
           ch.value >= 0x61, ch.value <= 0x7A {
            return [UInt8(ch.value - 0x60)]
        }
        guard let chars = event.characters, !chars.isEmpty else { return nil }
        let codes = chars.unicodeScalars.compactMap { $0.value >= 0x20 && $0.value < 0x7F ? UInt8($0.value) : nil }
        return codes.isEmpty ? nil : codes
    }
}
