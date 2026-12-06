// Test runner (no XCTest dependency): `make test`.
// CPU instruction tests, then end-to-end tests that run the real ROM.

import Foundation

var failures = 0
var passes = 0

func check(_ cond: @autoclosure () -> Bool, _ msg: String, file: String = #file, line: Int = #line) {
    if cond() { passes += 1 } else { failures += 1; print("FAIL \(msg) (line \(line))") }
}

// MARK: - CPU tests

final class TestBus: Bus6800 {
    var mem = [UInt8](repeating: 0, count: 65536)
    func read(_ a: UInt16) -> UInt8 { mem[Int(a)] }
    func write(_ a: UInt16, _ v: UInt8) { mem[Int(a)] = v }
}

/// Loads `code` at $1000, runs `steps` instructions.
func runCPU(_ code: [UInt8], steps: Int, setup: (CPU6800, TestBus) -> Void = { _, _ in }) -> (CPU6800, TestBus) {
    let bus = TestBus()
    for (i, b) in code.enumerated() { bus.mem[0x1000 + i] = b }
    bus.mem[0xFFFE] = 0x10; bus.mem[0xFFFF] = 0x00
    let cpu = CPU6800(bus: bus)
    cpu.reset()
    cpu.sp = 0x01FF
    setup(cpu, bus)
    for _ in 0..<steps { cpu.step() }
    return (cpu, bus)
}

do {  // ADDA with half carry, then DAA: 0x15 + 0x27 = 0x42 (BCD)
    let (c, _) = runCPU([0x86, 0x15, 0x8B, 0x27, 0x19], steps: 3)
    check(c.a == 0x42 && !c.c, "DAA 15+27")
}
do {  // BCD 0x99 + 0x01 = 0x00 carry
    let (c, _) = runCPU([0x86, 0x99, 0x8B, 0x01, 0x19], steps: 3)
    check(c.a == 0x00 && c.c && c.z, "DAA 99+01")
}
do {  // SUBA overflow: 0x80 - 0x01 = 0x7F, V set, C clear
    let (c, _) = runCPU([0x86, 0x80, 0x80, 0x01], steps: 2)
    check(c.a == 0x7F && c.v && !c.c && !c.n, "SUBA overflow")
}
do {  // CMPA borrow sets C
    let (c, _) = runCPU([0x86, 0x10, 0x81, 0x20], steps: 2)
    check(c.c && c.n && !c.z, "CMPA borrow")
}
do {  // LDX/STX direct, CPX equal
    let (c, b) = runCPU([0xCE, 0x12, 0x34, 0xDF, 0x40, 0x8C, 0x12, 0x34], steps: 3)
    check(b.mem[0x40] == 0x12 && b.mem[0x41] == 0x34 && c.z, "LDX/STX/CPX")
}
do {  // INX wraps and sets Z only
    let (c, _) = runCPU([0xCE, 0xFF, 0xFF, 0x0D, 0x08], steps: 3)
    check(c.x == 0 && c.z && c.c, "INX wrap keeps C")
}
do {  // Signed branch: -1 > -2 -> BGT taken
    let (c, _) = runCPU([0x86, 0xFF, 0x81, 0xFE, 0x2E, 0x02, 0x86, 0x00, 0x01], steps: 4)
    check(c.a == 0xFF, "BGT signed")
}
do {  // ASR keeps sign, ROR through carry
    let (c, _) = runCPU([0x86, 0x81, 0x47, 0x0C, 0x46], steps: 4)
    check(c.a == 0x60 && !c.c, "ASR/ROR")  // 0x81 -ASR-> 0xC0 (C=1); CLC; ROR -> 0x60 (C=0)
}
do {  // NEG 0x80 sets V and C
    let (c, _) = runCPU([0x86, 0x80, 0x40], steps: 2)
    check(c.a == 0x80 && c.v && c.c, "NEGA 0x80")
}
do {  // JSR/RTS and PSHA/PULA
    let code: [UInt8] = [0xBD, 0x10, 0x10, 0x86, 0x55, 0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                         0x86, 0x33, 0x36, 0x86, 0x00, 0x32, 0x39]
    let (c, _) = runCPU(code, steps: 6)
    check(c.a == 0x33 && c.pc == 0x1003, "JSR/PSHA/PULA/RTS")
}
do {  // SWI pushes 7 bytes, RTI restores
    let code: [UInt8] = [0x86, 0x12, 0x3F, 0x01]
    let (c, b) = runCPU(code, steps: 4) { _, bus in
        bus.mem[0xFFFA] = 0x20; bus.mem[0xFFFB] = 0x00
        bus.mem[0x2000] = 0x4F  // CLRA
        bus.mem[0x2001] = 0x3B  // RTI
    }
    check(c.a == 0x12 && c.pc == 0x1003 && c.sp == 0x01FF, "SWI/RTI")
    check(b.mem[0x01FF] == 0x03 && b.mem[0x01FE] == 0x10, "SWI stacks PC low first")
}
do {  // IRQ taken only when I clear
    let (c, _) = runCPU([0x0E, 0x01, 0x01], steps: 2) { cpu, bus in
        bus.mem[0xFFF8] = 0x30; bus.mem[0xFFF9] = 0x00; bus.mem[0x3000] = 0x01
        cpu.irqLine = true
    }
    check(c.pc == 0x3000 && c.i, "IRQ vector")
}

// MARK: - ROM integration tests

let romPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "roms/barco_BPAD.bin"
guard let romData = FileManager.default.contents(atPath: romPath) else {
    print("cannot read ROM at \(romPath)"); exit(2)
}

func boot() -> Machine { Machine(rom: [UInt8](romData)) }
func type(_ m: Machine, _ codes: [UInt8]) {
    m.keyboard.type(codes)
    while m.keyboard.pendingCount > 0 { m.run(seconds: 0.05) }
    m.run(seconds: 0.1)
}
func key(_ m: Machine, _ k: BarcoKey) { type(m, [k.code]) }
func text(_ m: Machine, _ s: String) { type(m, Array(s.utf8)) }

do {  // Power-on banner
    let m = boot()
    m.run(seconds: 2)
    check(m.displayedText().contains("B A R C O  electronic  nv"), "banner shown")
    check(m.displayedText().contains("Advertising Display"), "banner subtitle")
    check(m.cpu.illegalOpcodeCount == 0, "no illegal opcodes during boot")
}

let editorMachine = boot()
do {  // Editor: ESC during banner, typing, status line
    let m = editorMachine
    m.run(seconds: 2)
    key(m, .escape)
    text(m, "HELLO")
    let screen = m.editorScreenText().split(separator: "\n").map(String.init)
    check(screen[0].hasPrefix(" HELLO") && screen[1].hasPrefix(" HELLO"), "typed text is double height")
    check(screen[24].contains("01,06"), "status shows row,col")
}
do {  // Save page 1 for 5 s, then start the carousel
    let m = editorMachine
    key(m, .menu)
    check(m.editorScreenText().contains("PG UP - PG DN - END - Load - Save - Dump"), "menu prompt")
    key(m, .pageDown)
    text(m, "0105")
    m.run(seconds: 0.3)
    check(m.pageDirectory()[0] == 5, "directory has page 1 = 5 s")
    check(m.storedPage(1)?.text.hasPrefix("HELLO") == true, "page 1 stored")
    key(m, .menu); key(m, .menu)
    m.run(seconds: 1)
    check(m.doubleScan && m.displayedText().hasPrefix("HELLO"), "carousel shows page 1")
}
do {  // Keypad: *0# from carousel keeps running; host page download
    let m = editorMachine
    m.host.sendPages([DisplayPage(number: 7, duration: 9, data: Array("REMOTE".utf8))], viaCall: false)
    m.run(seconds: 10)
    check(m.pageDirectory()[6] == 9, "downloaded page 7 stored with 9 s")
    check(m.storedPage(7)?.text.hasPrefix("REMOTE") == true, "downloaded page 7 content")
    m.keypad.press("*"); m.run(seconds: 0.2); m.keypad.release("*"); m.run(seconds: 0.2)
    for k in "7#" { m.keypad.press(k); m.run(seconds: 0.2); m.keypad.release(k); m.run(seconds: 0.2) }
    m.run(seconds: 0.5)
    check(m.editorScreenText().hasPrefix(" REMOTE"), "keypad *7# selects page 7")
}
do {  // Upload: menu D (dump) sends pages to the host
    // Power-cycle with the battery-backed RAM from the previous test.
    var received: [DisplayPage] = []
    let fresh = boot()
    fresh.loadNVRAM(editorMachine.nvramData()); fresh.reset()
    fresh.host.onPageReceived = { received.append($0) }
    fresh.run(seconds: 2)
    key(fresh, .escape)
    key(fresh, .menu)
    text(fresh, "D0707")
    fresh.run(seconds: 10)
    check(received.contains { $0.number == 7 && $0.text.hasPrefix("REMOTE") }, "dump uploads page 7")
}
do {  // Dial-in: ring, auto-answer (line relay), carrier, four demo pages stored
    let m = boot()
    var sawOffHook = false
    m.run(seconds: 1)
    m.host.sendPages(DemoPages.all, viaCall: true)
    for _ in 0..<600 { m.run(seconds: 0.1); if m.lineRelayOffHook { sawOffHook = true } }
    check(sawOffHook, "display went off-hook to answer")
    check(Array(m.pageDirectory().prefix(4)) == [8, 8, 8, 8], "demo pages stored via call")
    check(m.storedPage(2)?.text.contains("OPENING HOURS") == true, "demo page 2 content")
    check(m.doubleScan, "slideshow resumes after the call")
    check(m.cpu.illegalOpcodeCount == 0, "no illegal opcodes")
}
do {  // Frame encoding round trip
    var data = [UInt8](repeating: 0x20, count: 480)
    data[0] = 0x01; data[1] = 0x41; data[479] = 0x1D
    let page = DisplayPage(number: 3, duration: 12, data: data)
    var dec = FrameDecoder()
    var out: DisplayPage?
    for b in page.frame { if let p = dec.feed(b) { out = p } }
    check(out == page, "frame encode/decode")
    check(DisplayPage.decode(page.encoded()) == page, ".bpage file round trip")
}

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
