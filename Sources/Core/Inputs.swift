// External input devices: the serial editing keyboard (bit-banged into PIA
// PA4/CA2) and the 12-key page-selection keypad (PB0-PB2 / PA0-PA3).

/// Serial keyboard line. The firmware receives it in software: CA2 falls at
/// the start bit, then the IRQ handler samples PA4 with delay loops of about
/// 2,500 cycles per bit, LSB first, 8 data bits, then checks the stop bit.
final class SerialKeyboard {
    /// Bit length in CPU cycles, matched to the firmware's delay loops.
    var cyclesPerBit: UInt64 = 2522
    /// Minimum idle time between characters.
    var interCharacterGap: UInt64 = 4000

    private var queue: [UInt8] = []
    private var current: UInt8 = 0
    private var startCycle: UInt64 = 0
    private var sending = false
    private var idleSince: UInt64 = 0

    /// Asked before starting a new character; lets the machine wait until the
    /// firmware has consumed the previous key (its receive buffer is one byte).
    var readyForNext: () -> Bool = { true }

    var pendingCount: Int { queue.count + (sending ? 1 : 0) }

    func type(_ codes: [UInt8]) { queue.append(contentsOf: codes) }
    func clear() { queue.removeAll() }

    /// Line level at the given cycle (true = mark/idle).
    func level(at cycle: UInt64) -> Bool {
        if !sending {
            guard !queue.isEmpty, cycle >= idleSince + interCharacterGap, readyForNext() else { return true }
            current = queue.removeFirst()
            startCycle = cycle
            sending = true
        }
        let bit = (cycle - startCycle) / cyclesPerBit
        switch bit {
        case 0: return false  // start bit
        case 1...8: return (current >> (bit - 1)) & 1 != 0
        case 9, 10: return true  // stop bits
        default:
            sending = false
            idleSince = cycle
            return true
        }
    }
}

/// Telephone-style keypad, scanned by driving PB0-PB2 low one at a time and
/// reading rows on PA0-PA3 (active low).
final class Keypad {
    /// Layout as wired: columns PB0, PB1, PB2; rows PA0..PA3.
    static let layout: [[Character]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        ["*", "0", "#"],
    ]

    private(set) var pressed: Set<Character> = []

    func press(_ key: Character) { pressed.insert(key) }
    func release(_ key: Character) { pressed.remove(key) }

    /// Row bits seen on PA0-PA3 given the column drive on PB0-PB3.
    func rowBits(columnDrive: UInt8) -> UInt8 {
        var rows: UInt8 = 0x0F
        for (r, line) in Keypad.layout.enumerated() {
            for (col, key) in line.enumerated() where columnDrive & (1 << col) == 0 && pressed.contains(key) {
                rows &= ~(1 << r)
            }
        }
        return rows
    }
}
