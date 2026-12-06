import AppKit

/// A button that reports press and release separately (for the keypad).
final class HoldButton: NSButton {
    var onPress: () -> Void = {}
    var onRelease: () -> Void = {}
    override func mouseDown(with event: NSEvent) {
        onPress()
        super.mouseDown(with: event)  // tracks until the mouse is released
        onRelease()
    }
}

/// A small status lamp.
final class LampView: NSView {
    var on = false { didSet { if on != oldValue { needsDisplay = true } } }
    var color: NSColor = .systemGreen

    override var intrinsicContentSize: NSSize { NSSize(width: 12, height: 12) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(ovalIn: r)
        (on ? color : NSColor(calibratedWhite: 0.25, alpha: 1)).setFill()
        path.fill()
        NSColor(calibratedWhite: 0, alpha: 0.6).setStroke()
        path.stroke()
        if on {
            NSColor(calibratedWhite: 1, alpha: 0.5).setFill()
            NSBezierPath(ovalIn: NSRect(x: r.minX + 2, y: r.midY, width: r.width / 3, height: r.height / 3)).fill()
        }
    }
}

/// The right-hand "control unit": keypad, lamps and the remote host controls.
final class ControlPanel: NSView {
    var onKeypad: (Character, Bool) -> Void = { _, _ in }
    var onAction: (Selector) -> Void = { _ in }

    let relayLamp = LampView(), ringLamp = LampView(), carrierLamp = LampView()
    let txLamp = LampView(), bankLamp = LampView(), modeLamp = LampView()
    let hostStatus = NSTextField(labelWithString: "Idle")
    let receivedLabel = NSTextField(labelWithString: "Received: 0 pages")
    let modeLabel = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.20, green: 0.21, blue: 0.23, alpha: 1).cgColor
        build()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func heading(_ s: String) -> NSTextField {
        let t = NSTextField(labelWithString: s)
        t.font = .systemFont(ofSize: 10, weight: .semibold)
        t.textColor = NSColor(calibratedWhite: 0.7, alpha: 1)
        return t
    }

    private func lampRow(_ lamp: LampView, _ title: String, _ color: NSColor) -> NSView {
        lamp.color = color
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.textColor = NSColor(calibratedWhite: 0.9, alpha: 1)
        let row = NSStackView(views: [lamp, label])
        row.spacing = 6
        return row
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: #selector(buttonPressed(_:)))
        b.bezelStyle = .rounded
        b.controlSize = .small
        b.font = .systemFont(ofSize: 11)
        b.identifier = NSUserInterfaceItemIdentifier(NSStringFromSelector(action))
        return b
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        if let id = sender.identifier?.rawValue { onAction(NSSelectorFromString(id)) }
    }

    private func build() {
        let title = NSTextField(labelWithString: "BARCO")
        title.font = .systemFont(ofSize: 20, weight: .heavy)
        title.textColor = NSColor(calibratedRed: 0.9, green: 0.15, blue: 0.15, alpha: 1)
        let subtitle = NSTextField(labelWithString: "Advertising Display – control unit")
        subtitle.font = .systemFont(ofSize: 10)
        subtitle.textColor = NSColor(calibratedWhite: 0.75, alpha: 1)

        // Keypad
        let grid = NSGridView(numberOfColumns: 3, rows: 0)
        grid.rowSpacing = 4; grid.columnSpacing = 6
        for line in Keypad.layout {
            let buttons: [NSView] = line.map { key in
                let b = HoldButton(title: String(key), target: nil, action: nil)
                b.bezelStyle = .regularSquare
                b.font = .monospacedSystemFont(ofSize: 18, weight: .medium)
                b.widthAnchor.constraint(equalToConstant: 52).isActive = true
                b.heightAnchor.constraint(equalToConstant: 32).isActive = true
                b.onPress = { [weak self] in self?.onKeypad(key, true) }
                b.onRelease = { [weak self] in self?.onKeypad(key, false) }
                return b
            }
            grid.addRow(with: buttons)
        }
        let keypadHint = NSTextField(wrappingLabelWithString: "*nn# shows page nn · # next · *# previous · *0# resume slideshow")
        keypadHint.font = .systemFont(ofSize: 10)
        keypadHint.textColor = NSColor(calibratedWhite: 0.7, alpha: 1)

        modeLabel.font = .systemFont(ofSize: 11, weight: .medium)
        modeLabel.textColor = NSColor(calibratedRed: 1, green: 0.85, blue: 0.4, alpha: 1)

        let lamps = NSStackView(views: [
            lampRow(modeLamp, "Slideshow video mode", .systemYellow),
            lampRow(relayLamp, "Line relay (off-hook)", .systemOrange),
            lampRow(ringLamp, "Ringing", .systemRed),
            lampRow(carrierLamp, "Carrier", .systemGreen),
            lampRow(txLamp, "Modem RTS", .systemTeal),
            lampRow(bankLamp, "RAM bank 2 selected", .systemBlue),
        ])
        lamps.orientation = .vertical; lamps.alignment = .leading; lamps.spacing = 4

        hostStatus.font = .systemFont(ofSize: 11, weight: .medium)
        hostStatus.textColor = .white
        receivedLabel.font = .systemFont(ofSize: 11)
        receivedLabel.textColor = NSColor(calibratedWhite: 0.85, alpha: 1)

        let hostButtons = NSStackView(views: [
            button("Send Demo Pages", #selector(AppDelegate.sendDemoPages(_:))),
            button("Call & Send Pages…", #selector(AppDelegate.callAndSendPages(_:))),
            button("Send Pages (line up)…", #selector(AppDelegate.sendPagesDirect(_:))),
            button("Ring", #selector(AppDelegate.ringDisplay(_:))),
            button("Hang Up", #selector(AppDelegate.hangUp(_:))),
            button("Export Received…", #selector(AppDelegate.exportReceived(_:))),
        ])
        hostButtons.orientation = .vertical; hostButtons.alignment = .leading; hostButtons.spacing = 4

        let stack = NSStackView(views: [
            title, subtitle, modeLabel,
            heading("PAGE KEYPAD"), grid, keypadHint,
            heading("STATUS"), lamps,
            heading("REMOTE COMPUTER / MODEM"), hostStatus, receivedLabel, hostButtons,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(2, after: title)
        stack.setCustomSpacing(12, after: keypadHint)
        stack.setCustomSpacing(12, after: lamps)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            keypadHint.widthAnchor.constraint(equalToConstant: 180),
        ])
    }
}

/// The strip of special keys along the bottom, for keys a Mac keyboard lacks.
final class FunctionKeyBar: NSView {
    var onKey: (BarcoKey) -> Void = { _ in }

    static let keys: [(BarcoKey, String, String)] = [
        (.escape, "ESC", "Command prefix (ESC then a letter)"),
        (.f1, "F1", "Text colour (then 1-7)"),
        (.f2, "F2", "Graphics colour (then 1-7)"),
        (.f3, "F3", "Background (then 1-7, 8 = black)"),
        (.f4, "F4", "Flash / steady"),
        (.f5, "F5", "Mosaic: top left"),
        (.f6, "F6", "Mosaic: top right"),
        (.f7, "F7", "Mosaic: middle left"),
        (.f8, "F8", "Mosaic: middle right"),
        (.f9, "F9", "Mosaic: bottom left"),
        (.f11, "F11", "Mosaic: bottom right"),
        (.f10, "F10", "Start of line"),
        (.f12, "F12", "Hold: cursor off and PB7 relay on until F12 is pressed again"),
        (.insertChar, "INS", "Insert a space at the cursor"),
        (.deleteChar, "DEL", "Delete the character at the cursor"),
        (.insertLine, "INS LN", "Insert a blank line (Ctrl-L)"),
        (.cutLine, "CUT LN", "Cut the line into the line buffer (Ctrl-D)"),
        (.pasteLine, "PASTE", "Paste the line buffer above the cursor (Ctrl-Y)"),
        (.home, "HOME", "Cursor to top left"),
        (.menu, "END", "Memory / modem menu (END again: start slideshow)"),
        (.pageUp, "PG UP", "In menu: load a page from memory"),
        (.pageDown, "PG DN", "In menu: save the screen as a page"),
        (.overview, "VIEW", "Overview: show every page"),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.16, alpha: 1).cgColor
        let buttons: [NSView] = FunctionKeyBar.keys.map { key, title, tip in
            let b = NSButton(title: title, target: self, action: #selector(pressed(_:)))
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.font = .systemFont(ofSize: 10, weight: .medium)
            b.toolTip = tip
            b.tag = Int(key.code)
            return b
        }
        let stack = NSStackView(views: buttons)
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 8),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func pressed(_ sender: NSButton) {
        if let key = BarcoKey.allCases.first(where: { Int($0.code) == sender.tag }) { onKey(key) }
    }
}
