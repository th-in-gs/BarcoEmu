// The remote end of the display's serial/modem link.
//
// Protocol (reconstructed from the firmware):
//   STX(0x02) page duration 0x04 0x0C  then 480 characters (12 rows x 40)
// Control codes (0x00-0x1F) inside the page are sent as ESC (0x1B) followed by
// the code + 0x40. Page 0 means "display only, don't store". The line runs
// 7 data bits, even parity, 1 stop bit.

import Foundation

struct DisplayPage: Equatable {
    static let rows = 12
    static let columns = 40
    static let size = rows * columns

    var number: Int      // 1...64, or 0 for "display only"
    var duration: Int    // seconds on screen in the carousel, 0...99 (0 = skip)
    var data: [UInt8]    // 480 bytes, row-major

    init(number: Int, duration: Int, data: [UInt8]) {
        self.number = number
        self.duration = duration
        var d = Array(data.prefix(DisplayPage.size))
        if d.count < DisplayPage.size { d += [UInt8](repeating: 0x20, count: DisplayPage.size - d.count) }
        self.data = d
    }

    /// Wire encoding as the firmware expects it.
    var frame: [UInt8] {
        var out: [UInt8] = [0x02, UInt8(number & 0x7F), UInt8(duration & 0x7F), 0x04, 0x0C]
        for b in data {
            let c = b & 0x7F
            if c < 0x20 { out += [0x1B, c | 0x40] } else { out.append(c) }
        }
        return out
    }

    func row(_ r: Int) -> ArraySlice<UInt8> { data[(r * DisplayPage.columns)..<((r + 1) * DisplayPage.columns)] }

    /// Plain-text rendering with control codes shown as spaces (for logs/tests).
    var text: String {
        (0..<DisplayPage.rows).map { r in
            String(row(r).map { $0 < 0x20 ? " " : Character(UnicodeScalar($0 & 0x7F)) })
        }.joined(separator: "\n")
    }

    // MARK: file format (.bpage): "BPAG", version 1, page, duration, 480 data bytes

    func encoded() -> Data {
        Data([0x42, 0x50, 0x41, 0x47, 1, UInt8(number), UInt8(duration)] + data)
    }

    static func decode(_ d: Data) -> DisplayPage? {
        let b = [UInt8](d)
        guard b.count == 7 + size, b[0...3] == [0x42, 0x50, 0x41, 0x47], b[4] == 1 else { return nil }
        return DisplayPage(number: Int(b[5]), duration: Int(b[6]), data: Array(b[7...]))
    }
}

/// Incremental decoder for frames the display transmits.
struct FrameDecoder {
    private enum State { case idle, page, duration, skip(Int), data }
    private var state = State.idle
    private var number = 0, duration = 0
    private var data: [UInt8] = []
    private var escape = false

    mutating func feed(_ byte: UInt8) -> DisplayPage? {
        let b = byte & 0x7F
        switch state {
        case .idle: if b == 0x02 { state = .page }
        case .page: number = Int(b); state = .duration
        case .duration: duration = Int(b); state = .skip(2)
        case .skip(let n): state = n > 1 ? .skip(n - 1) : .data; data = []; escape = false
        case .data:
            if escape { data.append(b & 0x1F); escape = false } else if b == 0x1B { escape = true } else if b >= 0x20 {
                data.append(b)
            }
            if data.count == DisplayPage.size {
                state = .idle
                return DisplayPage(number: number, duration: duration, data: data)
            }
        }
        return nil
    }
}

/// Simulated remote computer + modem attached to the ACIA and phone line.
final class HostLink {
    enum Event {
        case wait(UInt64)
        case carrierOn
        case carrierOff
        case send([UInt8])
        /// Ring the display until it goes off-hook, then raise carrier.
        case callAndConnect(timeout: UInt64)
        /// Wait until the display has set its ACIA up to receive a page.
        case waitReceiverArmed(timeout: UInt64)
    }

    private(set) var carrier = false
    private(set) var log: [String] = []
    private var script: [Event] = []
    private var waitUntil: UInt64 = 0
    private var outgoing: [UInt8] = []
    private var nextByteAt: UInt64 = 0
    private var decoder = FrameDecoder()
    private var answeredRTS = false
    private var callDeadline: UInt64?
    private var answeredAt: UInt64?
    private var armDeadline: UInt64?
    /// Set when the display programs its ACIA for receiving (control = $49).
    var receiverArmed = false

    var cyclesPerCharacter: UInt64 = 8333
    var cyclesPerSecond: UInt64 = 1_000_000
    /// Set by the machine: PB7 (line relay) state and whether the display asserts RTS.
    var displayOffHook = false
    var displayRTS = false
    /// True while ring-detect pulses should be applied to CB1.
    private(set) var ringing = false
    private var manualRingUntil: UInt64 = 0

    var onPageReceived: (DisplayPage) -> Void = { _ in }
    var onLog: (String) -> Void = { _ in }

    var busy: Bool { !script.isEmpty || !outgoing.isEmpty }
    var statusText: String {
        if ringing { return displayOffHook ? "Answered – connecting" : "Ringing" }
        if carrier { return busy ? "Online – sending" : "Online" }
        return busy ? "Waiting" : "Idle"
    }

    private func note(_ s: String) { log.append(s); onLog(s) }

    /// Sends pages to the display, either over an already-connected line or by
    /// ringing it first so it auto-answers.
    func sendPages(_ pages: [DisplayPage], viaCall: Bool) {
        var s: [Event] = []
        if viaCall { s.append(.callAndConnect(timeout: 60 * cyclesPerSecond)) } else { s.append(.carrierOn) }
        for p in pages {
            s.append(.waitReceiverArmed(timeout: 30 * cyclesPerSecond))
            s.append(.send(p.frame))
        }
        s.append(.wait(cyclesPerSecond))
        s.append(.carrierOff)
        script += s
        note("Queued \(pages.count) page(s)\(viaCall ? " – calling the display" : "")")
    }

    /// Rings the line for a while without connecting.
    func ring(seconds: Double, now: UInt64) {
        manualRingUntil = now + UInt64(seconds * Double(cyclesPerSecond))
        note("Ringing the display")
    }

    func setCarrier(_ on: Bool) {
        guard on != carrier else { return }
        carrier = on
        note(on ? "Carrier on" : "Carrier off")
    }

    func cancel() {
        script.removeAll(); outgoing.removeAll(); manualRingUntil = 0
        callDeadline = nil; answeredAt = nil; armDeadline = nil; ringing = false
        setCarrier(false)
    }

    /// Byte transmitted by the display.
    func displaySent(_ byte: UInt8) {
        if let page = decoder.feed(byte) {
            note("Received page \(page.number) (\(page.duration) s)")
            onPageReceived(page)
        }
    }

    /// Advances the host. Returns a byte to deliver to the ACIA, if one is due.
    func tick(now: UInt64) -> UInt8? {
        ringing = now < manualRingUntil || callDeadline != nil

        // Answer the display's request-to-send when it wants to upload.
        if displayRTS && !carrier && script.isEmpty {
            setCarrier(true); answeredRTS = true
        } else if answeredRTS && !displayRTS && outgoing.isEmpty {
            answeredRTS = false
            if script.isEmpty { setCarrier(false) }
        }

        if !outgoing.isEmpty {
            guard now >= nextByteAt else { return nil }
            nextByteAt = now + cyclesPerCharacter
            return outgoing.removeFirst()
        }
        while !script.isEmpty && now >= waitUntil {
            switch script[0] {
            case .wait(let c): script.removeFirst(); waitUntil = now + c
            case .carrierOn: script.removeFirst(); setCarrier(true)
            case .carrierOff: script.removeFirst(); setCarrier(false)
            case .send(let bytes): script.removeFirst(); outgoing = bytes; nextByteAt = now; return nil
            case .waitReceiverArmed(let timeout):
                if receiverArmed {
                    receiverArmed = false; armDeadline = nil; script.removeFirst()
                    waitUntil = now + cyclesPerSecond / 10
                    continue
                }
                if armDeadline == nil { armDeadline = now + timeout }
                if now >= armDeadline! {
                    note("Display is not listening – giving up")
                    script.removeAll(); armDeadline = nil; setCarrier(false)
                }
                return nil
            case .callAndConnect(let timeout):
                if callDeadline == nil { callDeadline = now + timeout; note("Calling the display") }
                if let answered = answeredAt {
                    // Keep the ring-detect line active briefly, then connect.
                    if now >= answered + cyclesPerSecond / 2 {
                        setCarrier(true)
                        script.removeFirst(); callDeadline = nil; answeredAt = nil
                        ringing = false
                        continue
                    }
                    return nil
                }
                if displayOffHook { answeredAt = now; note("Display answered"); return nil }
                if now >= callDeadline! {
                    note("No answer"); script.removeAll(); callDeadline = nil; ringing = false
                }
                return nil
            }
        }
        return nil
    }
}
