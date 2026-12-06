// barco-headless: runs the emulator without a window, driven by a script.
//
//   barco-headless [--rom FILE] [--nvram FILE] [--save-nvram FILE] SCRIPT
//
// SCRIPT is a ';'-separated list of commands:
//   wait SECONDS          run the machine
//   type TEXT             type text on the editing keyboard
//   key NAME|0xNN         send one special key (see BarcoKey)
//   pad KEYS              press keypad keys in turn, e.g. "pad *12#"
//   screen                print what the CRTC is displaying
//   editor                print the editor screen buffer
//   dir                   print the page directory
//   page N                print stored page N
//   send N SECS TEXT      host sends a page over a connected line
//   call N SECS TEXT      host rings the display, then sends the page
//   demo                  host sends the built-in demo pages
//   ring SECONDS          ring without connecting
//   png FILE              save a screenshot
//   status                print CPU / port state
// Exit status is non-zero if the CPU hit undefined opcodes.

import Foundation

var args = Array(CommandLine.arguments.dropFirst())
var romPath = "roms/barco_BPAD.bin"
var nvramIn: String?
var nvramOut: String?
while let first = args.first, first.hasPrefix("--") {
    args.removeFirst()
    switch first {
    case "--rom": romPath = args.removeFirst()
    case "--nvram": nvramIn = args.removeFirst()
    case "--save-nvram": nvramOut = args.removeFirst()
    default: FileHandle.standardError.write("unknown option \(first)\n".data(using: .utf8)!); exit(2)
    }
}
guard let rom = FileManager.default.contents(atPath: romPath) else {
    FileHandle.standardError.write("cannot read ROM \(romPath)\n".data(using: .utf8)!); exit(2)
}
let m = Machine(rom: [UInt8](rom))
if let p = nvramIn, let d = FileManager.default.contents(atPath: p) { m.loadNVRAM(d); m.reset() }
m.host.onLog = { print("  [host] \($0)") }

func page(_ n: Int, _ secs: Int, _ text: String) -> DisplayPage {
    // "|" separates rows; "{N}" inserts control code N (decimal).
    var data: [UInt8] = []
    for line in text.split(separator: "|", omittingEmptySubsequences: false) {
        var row: [UInt8] = []
        var s = Substring(line)
        while let ch = s.first {
            if ch == "{", let close = s.firstIndex(of: "}"), let v = UInt8(s[s.index(after: s.startIndex)..<close]) {
                row.append(v); s = s[s.index(after: close)...]
            } else {
                row.append(UInt8(ch.asciiValue ?? 0x20)); s = s.dropFirst()
            }
        }
        row = Array(row.prefix(40)); row += [UInt8](repeating: 0x20, count: 40 - row.count)
        data += row
    }
    return DisplayPage(number: n, duration: secs, data: data)
}

for raw in args.joined(separator: " ").split(separator: ";") {
    let cmd = raw.trimmingCharacters(in: .whitespaces)
    if cmd.isEmpty { continue }
    let parts = cmd.split(separator: " ", maxSplits: 1).map(String.init)
    let rest = parts.count > 1 ? parts[1] : ""
    switch parts[0] {
    case "wait": m.run(seconds: Double(rest) ?? 1)
    case "type":
        m.keyboard.type(Array(rest.utf8))
        while m.keyboard.pendingCount > 0 { m.run(seconds: 0.05) }
        m.run(seconds: 0.1)
    case "key":
        for name in rest.split(separator: " ") {
            guard let code = BarcoKey.named(String(name)) else { print("unknown key \(name)"); exit(2) }
            m.keyboard.type([code])
            while m.keyboard.pendingCount > 0 { m.run(seconds: 0.05) }
            m.run(seconds: 0.1)
        }
    case "pad":
        for k in rest where !k.isWhitespace {
            m.keypad.press(k); m.run(seconds: 0.2); m.keypad.release(k); m.run(seconds: 0.2)
        }
    case "screen": print(m.displayedText())
    case "editor": print(m.editorScreenText())
    case "dir":
        let d = m.pageDirectory()
        print("directory:", d.enumerated().filter { $0.element != 0 }.map { "p\($0.offset + 1)=\($0.element)s" })
    case "page":
        if let p = m.storedPage(Int(rest) ?? 1) { print("page \(p.number) (\(p.duration)s)\n\(p.text)") }
    case "send", "call":
        let f = rest.split(separator: " ", maxSplits: 2).map(String.init)
        m.host.sendPages([page(Int(f[0]) ?? 0, Int(f[1]) ?? 5, f.count > 2 ? f[2] : "")], viaCall: parts[0] == "call")
    case "demo": m.host.sendPages(DemoPages.all, viaCall: false)
    case "ring": m.host.ring(seconds: Double(rest) ?? 3, now: m.cycles)
    case "png":
        var buf: [UInt32] = []
        m.renderFrame(into: &buf)
        if let img = ImageExport.cgImage(buf, width: TeletextRenderer.width, height: TeletextRenderer.height) {
            print(ImageExport.writePNG(img, to: URL(fileURLWithPath: rest)) ? "wrote \(rest)" : "png failed")
        }
    case "status":
        print(String(format: "pc=%04X sp=%04X PB=%02X bank=%d doubleScan=%d offHook=%d host=%@ illegal=%d",
                     m.cpu.pc, m.cpu.sp, m.portB, m.bank, m.doubleScan ? 1 : 0, m.lineRelayOffHook ? 1 : 0,
                     m.host.statusText, m.cpu.illegalOpcodeCount))
    default: print("unknown command: \(cmd)"); exit(2)
    }
}
if let p = nvramOut { try? m.nvramData().write(to: URL(fileURLWithPath: p)) }
exit(m.cpu.illegalOpcodeCount == 0 ? 0 : 1)
