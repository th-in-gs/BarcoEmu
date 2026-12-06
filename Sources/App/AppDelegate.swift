import AppKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var machine: Machine!
    private var window: NSWindow!
    private let screen = ScreenView()
    private let panel = ControlPanel()
    private let keyBar = FunctionKeyBar()
    private var timer: Timer?
    private var lastTick = Date()
    private var pixels: [UInt32] = []
    private var tickCount = 0
    private var received: [DisplayPage] = []
    private var paused = false

    private var nvramURL: URL {
        // Keep the battery-backed RAM next to the app bundle (inside the project's build folder).
        Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("BarcoEmu.nvram")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let romURL = Bundle.main.url(forResource: "barco_BPAD", withExtension: "bin"),
              let rom = try? Data(contentsOf: romURL), rom.count == 4096 else {
            let alert = NSAlert()
            alert.messageText = "The display ROM is missing from the app bundle."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        machine = Machine(rom: [UInt8](rom))
        if let nv = try? Data(contentsOf: nvramURL) { machine.loadNVRAM(nv); machine.reset() }
        machine.host.onPageReceived = { [weak self] page in self?.received.append(page) }

        buildMenus()
        buildWindow()

        timer = Timer(timeInterval: 1.0 / 50.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer!, forMode: .common)
        NSApp.activate(ignoringOtherApps: true)
        handleSnapshotArguments()
    }

    /// Developer aid: `--snapshot FILE [--after SECONDS] [--keys TEXT] [--demo]` runs the
    /// machine, saves a PNG of the whole window and quits (no screen-recording permission needed).
    private func handleSnapshotArguments() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let path = args[i + 1]
        var after = 3.0
        if let j = args.firstIndex(of: "--after"), j + 1 < args.count { after = Double(args[j + 1]) ?? after }
        if args.contains("--demo") { sendDemoPages(nil) }
        if let k = args.firstIndex(of: "--keys"), k + 1 < args.count { machine.keyboard.type(Array(args[k + 1].utf8)) }
        // Run the emulation quickly up to the requested time, then capture.
        machine.run(seconds: after)
        machine.renderFrame(into: &pixels)
        screen.image = ImageExport.cgImage(pixels, width: TeletextRenderer.width, height: TeletextRenderer.height)
        updatePanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                exit(1)
            }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            exit(0)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { saveNVRAM() }

    private func saveNVRAM() {
        guard let machine else { return }
        try? machine.nvramData().write(to: nvramURL)
    }

    // MARK: Window

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Barco Advertising Display"
        window.minSize = NSSize(width: 900, height: 700)
        window.delegate = self
        window.isRestorable = false

        let content = NSView()
        window.contentView = content
        for v in [screen, panel, keyBar] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            panel.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            panel.topAnchor.constraint(equalTo: content.topAnchor),
            panel.bottomAnchor.constraint(equalTo: keyBar.topAnchor),
            panel.widthAnchor.constraint(equalToConstant: 230),
            screen.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: panel.leadingAnchor),
            screen.topAnchor.constraint(equalTo: content.topAnchor),
            screen.bottomAnchor.constraint(equalTo: keyBar.topAnchor),
            keyBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            keyBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            keyBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            keyBar.heightAnchor.constraint(equalToConstant: 38),
        ])

        screen.onKeyCodes = { [weak self] codes in self?.machine.keyboard.type(codes) }
        keyBar.onKey = { [weak self] key in
            guard let self else { return }
            machine.keyboard.type([key.code])
            window.makeFirstResponder(screen)
        }
        panel.onKeypad = { [weak self] key, down in
            if down { self?.machine.keypad.press(key) } else { self?.machine.keypad.release(key) }
        }
        panel.onAction = { [weak self] sel in _ = self?.perform(sel, with: nil) }

        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(screen)
    }

    // MARK: Emulation loop

    @objc private func tick() {
        let now = Date()
        let elapsed = min(now.timeIntervalSince(lastTick), 0.1)
        lastTick = now
        guard !paused else { return }
        machine.run(cycles: Int(elapsed * Double(Machine.clockHz)))
        machine.renderFrame(into: &pixels)
        screen.image = ImageExport.cgImage(pixels, width: TeletextRenderer.width, height: TeletextRenderer.height)

        tickCount += 1
        if tickCount % 5 == 0 { updatePanel() }
        if tickCount % 500 == 0 { saveNVRAM() }  // every 10 s
    }

    private func updatePanel() {
        panel.modeLamp.on = machine.doubleScan
        panel.relayLamp.on = machine.lineRelayOffHook
        panel.ringLamp.on = machine.host.ringing
        panel.carrierLamp.on = machine.host.carrier
        panel.txLamp.on = machine.host.displayRTS
        panel.bankLamp.on = machine.bank == 1
        panel.hostStatus.stringValue = "Host: \(machine.host.statusText)"
        panel.receivedLabel.stringValue = "Received: \(received.count) page\(received.count == 1 ? "" : "s")"
        let pages = machine.pageDirectory().filter { $0 > 0 }.count
        panel.modeLabel.stringValue = "\(pages) page\(pages == 1 ? "" : "s") in memory"
    }

    // MARK: Menus

    private func buildMenus() {
        let main = NSMenu()

        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Barco Advertising Display", action: #selector(about(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let machineMenu = NSMenu(title: "Machine")
        machineMenu.addItem(withTitle: "Reset", action: #selector(resetMachine(_:)), keyEquivalent: "r")
        machineMenu.addItem(withTitle: "Pause", action: #selector(togglePause(_:)), keyEquivalent: "p")
        machineMenu.addItem(.separator())
        machineMenu.addItem(withTitle: "Save Screenshot…", action: #selector(saveScreenshot(_:)), keyEquivalent: "s")
        machineMenu.addItem(withTitle: "Export Stored Pages…", action: #selector(exportStored(_:)), keyEquivalent: "e")
        machineMenu.addItem(.separator())
        machineMenu.addItem(withTitle: "Erase Battery-Backed RAM…", action: #selector(eraseRAM(_:)), keyEquivalent: "")
        addSubmenu(main, machineMenu)

        let keyMenu = NSMenu(title: "Keyboard")
        for (key, title) in [
            (BarcoKey.escape, "ESC"), (.menu, "END – Menu / start slideshow"), (.pageUp, "PG UP – Load page"),
            (.pageDown, "PG DN – Save page"), (.overview, "Overview (show all pages)"), (.home, "HOME – cursor home"),
            (.insertChar, "INS – insert character"), (.deleteChar, "DEL – delete character"),
            (.insertLine, "Insert blank line (Ctrl-L)"), (.cutLine, "Cut line (Ctrl-D)"),
            (.pasteLine, "Paste line (Ctrl-Y)"),
        ] {
            let item = keyMenu.addItem(withTitle: title, action: #selector(sendKeyItem(_:)), keyEquivalent: "")
            item.tag = Int(key.code)
        }
        keyMenu.addItem(.separator())
        let pattern = keyMenu.addItem(withTitle: "Fill All Pages With Test Pattern…", action: #selector(dangerousKey(_:)), keyEquivalent: "")
        pattern.tag = Int(BarcoKey.testPattern.code)
        let erase = keyMenu.addItem(withTitle: "Firmware Erase-All Key…", action: #selector(dangerousKey(_:)), keyEquivalent: "")
        erase.tag = Int(BarcoKey.eraseAll.code)
        addSubmenu(main, keyMenu)

        let hostMenu = NSMenu(title: "Host")
        hostMenu.addItem(withTitle: "Send Demo Pages", action: #selector(sendDemoPages(_:)), keyEquivalent: "d")
        hostMenu.addItem(withTitle: "Call Display & Send Pages…", action: #selector(callAndSendPages(_:)), keyEquivalent: "")
        hostMenu.addItem(withTitle: "Send Pages Over Connected Line…", action: #selector(sendPagesDirect(_:)), keyEquivalent: "")
        hostMenu.addItem(.separator())
        hostMenu.addItem(withTitle: "Ring Display", action: #selector(ringDisplay(_:)), keyEquivalent: "")
        hostMenu.addItem(withTitle: "Hang Up", action: #selector(hangUp(_:)), keyEquivalent: "")
        hostMenu.addItem(.separator())
        hostMenu.addItem(withTitle: "Export Received Pages…", action: #selector(exportReceived(_:)), keyEquivalent: "")
        addSubmenu(main, hostMenu)

        let helpMenu = NSMenu(title: "Help")
        helpMenu.addItem(withTitle: "Operating Manual", action: #selector(openManual(_:)), keyEquivalent: "?")
        addSubmenu(main, helpMenu)

        NSApp.mainMenu = main
    }

    private func addSubmenu(_ main: NSMenu, _ menu: NSMenu) {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }

    // MARK: Actions

    @objc func about(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Barco Advertising Display",
            .credits: NSAttributedString(string:
                "An emulator for a 1980s Barco Teletext advertising display controller (MC6802, MC6845, SAA5050), "
                + "reconstructed from its 2732 EPROM.\n\nCharacter shapes from Bedstead by Ben Harris (CC0)."),
        ])
    }

    @objc func resetMachine(_ sender: Any?) { machine.reset() }

    @objc func togglePause(_ sender: Any?) {
        paused.toggle()
        (sender as? NSMenuItem)?.title = paused ? "Resume" : "Pause"
    }

    @objc func sendKeyItem(_ sender: NSMenuItem) { machine.keyboard.type([UInt8(sender.tag)]) }

    @objc func dangerousKey(_ sender: NSMenuItem) {
        let alert = NSAlert()
        alert.messageText = sender.tag == Int(BarcoKey.eraseAll.code)
            ? "Erase every page and restart the display?" : "Overwrite every page with its page number?"
        alert.informativeText = "This sends the firmware's own key code. Stored pages will be lost."
        alert.addButton(withTitle: "Send Key")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { machine.keyboard.type([UInt8(sender.tag)]) }
    }

    @objc func eraseRAM(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Erase the battery-backed RAM?"
        alert.informativeText = "All stored pages are lost and the display restarts as if its battery had gone flat."
        alert.addButton(withTitle: "Erase")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        machine.clearNVRAM()
        machine.reset()
        saveNVRAM()
    }

    @objc func saveScreenshot(_ sender: Any?) {
        guard let img = screen.image else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Barco Display.png"
        if panel.runModal() == .OK, let url = panel.url { _ = ImageExport.writePNG(img, to: url) }
    }

    @objc func sendDemoPages(_ sender: Any?) { machine.host.sendPages(DemoPages.all, viaCall: true) }
    @objc func callAndSendPages(_ sender: Any?) { if let p = choosePages() { machine.host.sendPages(p, viaCall: true) } }
    @objc func sendPagesDirect(_ sender: Any?) { if let p = choosePages() { machine.host.sendPages(p, viaCall: false) } }
    @objc func ringDisplay(_ sender: Any?) { machine.host.ring(seconds: 4, now: machine.cycles) }
    @objc func hangUp(_ sender: Any?) { machine.host.cancel() }

    private func choosePages() -> [DisplayPage]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "bpage") ?? .data]
        panel.message = "Choose .bpage files to send to the display"
        guard panel.runModal() == .OK else { return nil }
        let pages = panel.urls.compactMap { (try? Data(contentsOf: $0)).flatMap(DisplayPage.decode) }
        if pages.count != panel.urls.count {
            let alert = NSAlert()
            alert.messageText = "Some files were not valid .bpage files and were skipped."
            alert.runModal()
        }
        return pages.isEmpty ? nil : pages
    }

    private func export(_ pages: [DisplayPage], prefix: String) {
        guard !pages.isEmpty else {
            let alert = NSAlert(); alert.messageText = "There are no pages to export."; alert.runModal(); return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        for (i, p) in pages.enumerated() {
            let name = String(format: "%@-%02d-page%02d.bpage", prefix, i + 1, p.number)
            try? p.encoded().write(to: dir.appendingPathComponent(name))
        }
    }

    @objc func exportReceived(_ sender: Any?) { export(received, prefix: "received") }

    @objc func exportStored(_ sender: Any?) {
        let pages = (1...64).compactMap { n in machine.pageDirectory()[n - 1] > 0 ? machine.storedPage(n) : nil }
        export(pages, prefix: "stored")
    }

    @objc func openManual(_ sender: Any?) {
        if let url = Bundle.main.url(forResource: "MANUAL", withExtension: "md") { NSWorkspace.shared.open(url) }
    }
}
