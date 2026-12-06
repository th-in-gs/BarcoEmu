// The Barco advertising display controller, as reconstructed from its ROM.
//
// Memory map
//   $0000-$007F  MC6802 internal RAM
//   $4000-$7FFF  battery-backed RAM, two 16 KB banks selected by PIA PB6
//   $8000/$8001  MC6845 CRTC (address / data)
//   $A004-$A007  MC6821 PIA
//   $A008/$A009  MC6850 ACIA (modem)
//   $F000-$FFFF  2732 EPROM (mirrored from $C000)
//
// PIA wiring
//   PA0-PA3  keypad rows (in)          PB0-PB2  keypad columns (out)
//   PA4/CA2  serial keyboard (in)      PB4      line control (high = idle)
//   CA1      vertical sync (50 Hz)     PB5      video: high = 10-line rows, low = double-scan
//   CB1      ring detect               PB6      RAM bank select
//                                      PB7      line relay (high = off-hook / answer)

import Foundation

final class Machine: Bus6800 {
    /// CPU clock (E). Inferred from the firmware: its keyboard bit loop gives
    /// exactly 300 baud and its carousel "seconds" come out at ~1 s at 750 kHz
    /// (e.g. a 3 MHz crystal divided by four in the 6802).
    static let clockHz: UInt64 = 750_000
    /// 6845 character clock: 1 MHz gives 64 us PAL lines (6 MHz SAA5050 dot clock).
    static let videoClockHz: UInt64 = 1_000_000

    let rom: [UInt8]
    var internalRAM = [UInt8](repeating: 0, count: 128)
    var pageRAM = [[UInt8]](repeating: [UInt8](repeating: 0, count: 0x4000), count: 2)

    let pia = PIA6821()
    let acia = ACIA6850()
    let crtc = CRTC6845()
    let keyboard = SerialKeyboard()
    let keypad = Keypad()
    let host = HostLink()
    private(set) var cpu: CPU6800!

    /// Position within the video frame, in thirds of a microsecond so that CPU
    /// cycles (4/3 us) and character clocks (1 us) are both whole numbers.
    private var framePosition = 0
    private(set) var frameCount = 0
    private var lastRingToggle: UInt64 = 0
    private var ringLevel = false

    var cycles: UInt64 { cpu.cycles }
    var portB: UInt8 { pia.portBOutputs }
    var bank: Int { portB & 0x40 != 0 ? 1 : 0 }
    var doubleScan: Bool { portB & 0x20 == 0 }
    var lineRelayOffHook: Bool { portB & 0x80 != 0 }

    init(rom: [UInt8]) {
        precondition(rom.count == 4096, "expected a 4 KB (2732) ROM image")
        self.rom = rom
        cpu = CPU6800(bus: self)

        pia.portAInput = { [unowned self] in
            let rows = keypad.rowBits(columnDrive: pia.portBOutputs & 0x0F)
            let serial: UInt8 = keyboard.level(at: cpu.cycles) ? 0x10 : 0
            return 0xE0 | serial | rows
        }
        acia.onTransmit = { [unowned self] byte in host.displaySent(byte) }
        // 1200 baud, 10 bits per character.
        acia.cyclesPerCharacter = Machine.clockHz / 120
        host.cyclesPerCharacter = Machine.clockHz / 120
        host.cyclesPerSecond = Machine.clockHz
        // The firmware writes $49 (7E1, RTS off) just before waiting for a page.
        acia.onControlWrite = { [unowned self] value in if value == 0x49 { host.receiverArmed = true } }
        // The firmware's keyboard buffer is the single byte at $04.
        keyboard.readyForNext = { [unowned self] in internalRAM[4] == 0 }
        reset()
    }

    func reset() {
        internalRAM = [UInt8](repeating: 0, count: 128)
        pia.sideA = .init(); pia.sideB = .init()
        acia.control = 0x03
        crtc.registers = [UInt8](repeating: 0, count: 18)
        framePosition = 0
        cpu.reset()
    }

    // MARK: Bus

    func read(_ address: UInt16) -> UInt8 {
        switch address {
        case 0x0000..<0x0080: return internalRAM[Int(address)]
        case 0x4000..<0x8000: return pageRAM[bank][Int(address) - 0x4000]
        case 0x8000..<0xA000: return crtc.read(Int(address))
        case 0xA000..<0xC000:
            if address & 0x08 != 0 { return acia.read(Int(address)) }
            if address & 0x04 != 0 { return pia.read(Int(address)) }
            return 0xFF
        case 0xC000...0xFFFF: return rom[Int(address) & 0x0FFF]
        default: return 0xFF
        }
    }

    func write(_ address: UInt16, _ value: UInt8) {
        switch address {
        case 0x0000..<0x0080: internalRAM[Int(address)] = value
        case 0x4000..<0x8000: pageRAM[bank][Int(address) - 0x4000] = value
        case 0x8000..<0xA000: crtc.write(Int(address), value)
        case 0xA000..<0xC000:
            if address & 0x08 != 0 { acia.write(Int(address), value) } else if address & 0x04 != 0 {
                pia.write(Int(address), value)
            }
        default: break
        }
    }

    /// Video fetch: the 6845's 14-bit address maps onto $4000-$7FFF of the selected bank.
    func videoRead(_ ma: Int) -> UInt8 { pageRAM[bank][ma & 0x3FFF] }

    // MARK: Running

    /// Runs the machine for at least `count` CPU cycles.
    func run(cycles count: Int) {
        let target = cpu.cycles + UInt64(count)
        while cpu.cycles < target {
            let used = cpu.step()
            advance(used)
        }
    }

    /// Runs whole frames (one frame ≈ 20 ms).
    func runFrame() { run(cycles: crtc.frameCycles * 3 / 4) }

    func run(seconds: Double) { run(cycles: Int(seconds * Double(Machine.clockHz))) }

    private func advance(_ used: Int) {
        let now = cpu.cycles

        // Serial keyboard drives CA2 (and PA4, sampled on read).
        pia.setCA2(keyboard.level(at: now))

        // Vertical sync on CA1: high from vsync start to the end of the frame.
        let frameLen = crtc.frameCycles * 3
        framePosition += used * 4
        if framePosition >= frameLen {
            framePosition -= frameLen
            frameCount += 1
            pia.setCA1(false)
        }
        if framePosition >= crtc.vSyncStartCycle * 3 { pia.setCA1(true) }

        // Host / modem
        host.displayOffHook = lineRelayOffHook
        host.displayRTS = !acia.isMasterReset && (acia.control & 0x60) == 0
        if let byte = host.tick(now: now) { acia.receive(byte) }
        acia.carrier = host.carrier
        acia.clearToSend = host.carrier
        acia.tick(now: now)

        // Ring detect: rising edge on CB1 every 10 ms while ringing.
        if host.ringing {
            if now - lastRingToggle >= Machine.clockHz / 200 { ringLevel.toggle(); lastRingToggle = now; pia.setCB1(ringLevel) }
        } else if ringLevel {
            ringLevel = false; pia.setCB1(false)
        }

        cpu.irqLine = pia.irqA || pia.irqB
    }

    // MARK: Inspection helpers

    /// Characters currently in the editor screen buffer ($4100, 25 rows x 41).
    func editorScreenText() -> String {
        (0..<25).map { r in
            String((0..<41).map { c -> Character in
                let b = pageRAM[0][0x100 + r * 41 + c] & 0x7F
                return b < 0x20 ? " " : Character(UnicodeScalar(b))
            })
        }.joined(separator: "\n")
    }

    /// Text of what the 6845 is displaying right now.
    func displayedText() -> String {
        guard crtc.isProgrammed else { return "" }
        return (0..<crtc.verticalDisplayed).map { r in
            String((0..<crtc.horizontalDisplayed).map { c -> Character in
                let b = videoRead(crtc.startAddress + r * crtc.horizontalDisplayed + c) & 0x7F
                return b < 0x20 ? " " : Character(UnicodeScalar(b))
            })
        }.joined(separator: "\n")
    }

    /// Page directory: display time for pages 1...64 (0 = empty).
    func pageDirectory() -> [Int] { (0..<64).map { Int(pageRAM[0][0x580 + $0]) } }

    /// Reads a stored page straight from RAM (same layout the firmware uses).
    func storedPage(_ number: Int) -> DisplayPage? {
        guard (1...64).contains(number) else { return nil }
        var bankIdx = 0, base = 0x0400, n = number
        if n > 31 { bankIdx = 1; base = 0x0040; n -= 31 }
        let start = base + n * 0x1E0
        let data = Array(pageRAM[bankIdx][start..<(start + DisplayPage.size)])
        return DisplayPage(number: number, duration: pageDirectory()[number - 1], data: data)
    }

    func renderFrame(into buffer: inout [UInt32]) {
        TeletextRenderer.render(
            .init(crtc: crtc, readVideo: { [unowned self] in videoRead($0) }, doubleScan: doubleScan, frameCount: frameCount),
            into: &buffer)
    }

    // MARK: Battery-backed RAM

    func nvramData() -> Data { Data(pageRAM[0] + pageRAM[1]) }

    func loadNVRAM(_ data: Data) {
        guard data.count == 0x8000 else { return }
        let b = [UInt8](data)
        pageRAM[0] = Array(b[0..<0x4000])
        pageRAM[1] = Array(b[0x4000..<0x8000])
    }

    func clearNVRAM() {
        pageRAM = [[UInt8]](repeating: [UInt8](repeating: 0, count: 0x4000), count: 2)
    }
}
