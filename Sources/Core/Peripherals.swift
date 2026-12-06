// MC6821 PIA, MC6850 ACIA and MC6845 CRTC models, at the level of detail
// the Barco firmware relies on.

// MARK: - MC6821 PIA

final class PIA6821 {
    struct Side {
        var outputRegister: UInt8 = 0
        var ddr: UInt8 = 0
        var control: UInt8 = 0
        var c1Level = false
        var c2Level = true
    }

    var sideA = Side()
    var sideB = Side()

    /// Levels on the input pins (1 = high). Pins configured as outputs ignore this.
    var portAInput: () -> UInt8 = { 0xFF }
    var portBInput: () -> UInt8 = { 0xFF }
    /// Called whenever port B outputs may have changed.
    var onPortBWrite: (UInt8) -> Void = { _ in }

    var irqA: Bool { irq(sideA) }
    var irqB: Bool { irq(sideB) }

    private func irq(_ s: Side) -> Bool {
        let c = s.control
        let irq1 = c & 0x80 != 0 && c & 0x01 != 0
        let irq2 = c & 0x40 != 0 && c & 0x08 != 0 && c & 0x20 == 0
        return irq1 || irq2
    }

    /// Effective port B output levels (inputs read as high).
    var portBOutputs: UInt8 { (sideB.outputRegister & sideB.ddr) | ~sideB.ddr }

    func read(_ reg: Int) -> UInt8 {
        switch reg & 3 {
        case 0:
            if sideA.control & 0x04 != 0 {
                sideA.control &= 0x3F  // reading the data register clears flags
                let pins = portAInput()
                return (pins & ~sideA.ddr) | (sideA.outputRegister & sideA.ddr)
            }
            return sideA.ddr
        case 1: return sideA.control
        case 2:
            if sideB.control & 0x04 != 0 {
                sideB.control &= 0x3F
                let pins = portBInput()
                return (pins & ~sideB.ddr) | (sideB.outputRegister & sideB.ddr)
            }
            return sideB.ddr
        default: return sideB.control
        }
    }

    func write(_ reg: Int, _ value: UInt8) {
        switch reg & 3 {
        case 0:
            if sideA.control & 0x04 != 0 { sideA.outputRegister = value } else { sideA.ddr = value }
        case 1: sideA.control = (sideA.control & 0xC0) | (value & 0x3F)
        case 2:
            if sideB.control & 0x04 != 0 { sideB.outputRegister = value } else { sideB.ddr = value }
            onPortBWrite(portBOutputs)
        default:
            sideB.control = (sideB.control & 0xC0) | (value & 0x3F)
        }
    }

    // Control line inputs
    func setCA1(_ level: Bool) { setC1(&sideA, level) }
    func setCB1(_ level: Bool) { setC1(&sideB, level) }
    func setCA2(_ level: Bool) { setC2(&sideA, level) }
    func setCB2(_ level: Bool) { setC2(&sideB, level) }

    private func setC1(_ s: inout Side, _ level: Bool) {
        if level == s.c1Level { return }
        let risingActive = s.control & 0x02 != 0
        if level == risingActive { s.control |= 0x80 }
        s.c1Level = level
    }

    private func setC2(_ s: inout Side, _ level: Bool) {
        if level == s.c2Level { return }
        if s.control & 0x20 == 0 {  // C2 is an input
            let risingActive = s.control & 0x10 != 0
            if level == risingActive { s.control |= 0x40 }
        }
        s.c2Level = level
    }
}

// MARK: - MC6850 ACIA

final class ACIA6850 {
    var control: UInt8 = 0x03
    private(set) var rxData: UInt8 = 0
    private(set) var rxFull = false
    private var overrun = false
    private var txBusyUntil: UInt64 = 0
    private var now: UInt64 = 0

    /// Modem status inputs. `carrier` false drives DCD high (no carrier).
    var carrier = false
    var clearToSend = false
    /// Machine cycles needed to shift one character out.
    var cyclesPerCharacter: UInt64 = 8333  // 1200 baud, 10 bits, 1 MHz
    /// Called with each transmitted byte.
    var onTransmit: (UInt8) -> Void = { _ in }
    /// Called when the control register is written.
    var onControlWrite: (UInt8) -> Void = { _ in }

    var statusRegister: UInt8 {
        var s: UInt8 = 0
        if rxFull { s |= 0x01 }
        if now >= txBusyUntil && clearToSend { s |= 0x02 }
        if !carrier { s |= 0x04 }
        if !clearToSend { s |= 0x08 }
        if overrun { s |= 0x20 }
        return s
    }

    func tick(now: UInt64) { self.now = now }

    var isMasterReset: Bool { control & 0x03 == 0x03 }

    /// Data from the remote end arrives here.
    func receive(_ byte: UInt8) {
        if isMasterReset { return }
        if rxFull { overrun = true }
        rxData = byte
        rxFull = true
    }

    func read(_ reg: Int) -> UInt8 {
        if reg & 1 == 0 { return statusRegister }
        rxFull = false
        overrun = false
        return rxData
    }

    func write(_ reg: Int, _ value: UInt8) {
        if reg & 1 == 0 {
            control = value
            onControlWrite(value)
            if isMasterReset { rxFull = false; overrun = false; txBusyUntil = 0 }
        } else {
            if isMasterReset { return }
            txBusyUntil = now + cyclesPerCharacter
            onTransmit(value & dataMask)
        }
    }

    /// 7-bit word formats strip the top bit.
    var dataMask: UInt8 { (control & 0x10) == 0 ? 0x7F : 0xFF }
}

// MARK: - MC6845 CRTC

final class CRTC6845 {
    var registers = [UInt8](repeating: 0, count: 18)
    private var selected = 0

    func write(_ reg: Int, _ value: UInt8) {
        if reg & 1 == 0 { selected = Int(value & 0x1F) } else if selected < 18 {
            registers[selected] = value
        }
    }

    func read(_ reg: Int) -> UInt8 {
        if reg & 1 == 1, selected == 14 || selected == 15 { return registers[selected] }
        return 0
    }

    var horizontalTotal: Int { Int(registers[0]) + 1 }
    var horizontalDisplayed: Int { Int(registers[1]) }
    var hSyncPosition: Int { Int(registers[2]) }
    var verticalTotalRows: Int { Int(registers[4] & 0x7F) + 1 }
    var verticalAdjust: Int { Int(registers[5] & 0x1F) }
    var verticalDisplayed: Int { Int(registers[6] & 0x7F) }
    var vSyncPosition: Int { Int(registers[7] & 0x7F) }
    var scanLinesPerRow: Int { Int(registers[9] & 0x1F) + 1 }
    var cursorStartLine: Int { Int(registers[10] & 0x1F) }
    var cursorMode: Int { Int(registers[10] >> 5) & 3 }  // 0 steady, 1 off, 2 fast, 3 slow
    var cursorEndLine: Int { Int(registers[11] & 0x1F) }
    var startAddress: Int { (Int(registers[12] & 0x3F) << 8) | Int(registers[13]) }
    var cursorAddress: Int { (Int(registers[14] & 0x3F) << 8) | Int(registers[15]) }

    var totalScanLines: Int { verticalTotalRows * scanLinesPerRow + verticalAdjust }
    var isProgrammed: Bool { registers[0] != 0 && registers[9] != 0 }

    /// Length of one frame in character clocks (= CPU cycles at 1 MHz).
    var frameCycles: Int {
        guard isProgrammed else { return 20_000 }
        return max(1000, horizontalTotal * totalScanLines)
    }

    /// Cycle offset within the frame where vertical sync begins.
    var vSyncStartCycle: Int {
        guard isProgrammed else { return 0 }
        return min(frameCycles - 1, vSyncPosition * scanLinesPerRow * horizontalTotal)
    }
}
