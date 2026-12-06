// Motorola MC6800 / MC6802 CPU core.
//
// Implements the documented 6800 instruction set with cycle counts from the
// Motorola datasheet. Undefined opcodes are treated as 2-cycle NOPs and
// counted in `illegalOpcodeCount` so tests can detect runaway execution.

protocol Bus6800: AnyObject {
    func read(_ address: UInt16) -> UInt8
    func write(_ address: UInt16, _ value: UInt8)
}

final class CPU6800 {
    // Registers
    var a: UInt8 = 0
    var b: UInt8 = 0
    var x: UInt16 = 0
    var sp: UInt16 = 0
    var pc: UInt16 = 0
    // Condition code bits (H I N Z V C)
    var h = false, i = true, n = false, z = false, v = false, c = false

    /// Level-sensitive IRQ input (true = asserted).
    var irqLine = false
    /// Set to request an NMI (edge); cleared when taken.
    var nmiPending = false
    var waiting = false  // executing WAI
    var illegalOpcodeCount = 0
    var cycles: UInt64 = 0

    unowned let bus: Bus6800

    init(bus: Bus6800) { self.bus = bus }

    var ccr: UInt8 {
        get {
            var r: UInt8 = 0xC0
            if h { r |= 0x20 }; if i { r |= 0x10 }; if n { r |= 0x08 }
            if z { r |= 0x04 }; if v { r |= 0x02 }; if c { r |= 0x01 }
            return r
        }
        set {
            h = newValue & 0x20 != 0; i = newValue & 0x10 != 0; n = newValue & 0x08 != 0
            z = newValue & 0x04 != 0; v = newValue & 0x02 != 0; c = newValue & 0x01 != 0
        }
    }

    func reset() {
        i = true
        waiting = false
        nmiPending = false
        pc = read16(0xFFFE)
    }

    // MARK: memory helpers

    @inline(__always) private func rd(_ a: UInt16) -> UInt8 { bus.read(a) }
    @inline(__always) private func wr(_ a: UInt16, _ v: UInt8) { bus.write(a, v) }
    @inline(__always) func read16(_ a: UInt16) -> UInt16 {
        (UInt16(rd(a)) << 8) | UInt16(rd(a &+ 1))
    }
    @inline(__always) private func write16(_ a: UInt16, _ v: UInt16) {
        wr(a, UInt8(v >> 8)); wr(a &+ 1, UInt8(v & 0xFF))
    }
    @inline(__always) private func fetch() -> UInt8 { let v = rd(pc); pc &+= 1; return v }
    @inline(__always) private func fetch16() -> UInt16 { let v = read16(pc); pc &+= 2; return v }
    @inline(__always) private func push(_ v: UInt8) { wr(sp, v); sp &-= 1 }
    @inline(__always) private func pull() -> UInt8 { sp &+= 1; return rd(sp) }

    // Effective addresses
    @inline(__always) private func eaDirect() -> UInt16 { UInt16(fetch()) }
    @inline(__always) private func eaIndexed() -> UInt16 { x &+ UInt16(fetch()) }
    @inline(__always) private func eaExtended() -> UInt16 { fetch16() }

    // MARK: flag helpers

    @inline(__always) private func setNZ(_ r: UInt8) { n = r & 0x80 != 0; z = r == 0 }
    @inline(__always) private func setNZ16(_ r: UInt16) { n = r & 0x8000 != 0; z = r == 0 }

    private func add(_ l: UInt8, _ r: UInt8, carry: Bool) -> UInt8 {
        let cin: UInt16 = carry ? 1 : 0
        let sum = UInt16(l) + UInt16(r) + cin
        let res = UInt8(sum & 0xFF)
        h = ((l & 0x0F) + (r & 0x0F) + UInt8(cin)) & 0x10 != 0
        c = sum & 0x100 != 0
        v = (~(l ^ r) & (l ^ res) & 0x80) != 0
        setNZ(res)
        return res
    }

    private func sub(_ l: UInt8, _ r: UInt8, borrow: Bool) -> UInt8 {
        let bin: Int = borrow ? 1 : 0
        let diff = Int(l) - Int(r) - bin
        let res = UInt8(truncatingIfNeeded: diff)
        c = diff < 0
        v = ((l ^ r) & (l ^ res) & 0x80) != 0
        setNZ(res)
        return res
    }

    @inline(__always) private func logic(_ r: UInt8) -> UInt8 { setNZ(r); v = false; return r }

    // Read-modify-write ops
    private func neg(_ m: UInt8) -> UInt8 { let r = 0 &- m; setNZ(r); v = r == 0x80; c = r != 0; return r }
    private func com(_ m: UInt8) -> UInt8 { let r = ~m; setNZ(r); v = false; c = true; return r }
    private func lsr(_ m: UInt8) -> UInt8 { c = m & 1 != 0; let r = m >> 1; setNZ(r); v = n != c; return r }
    private func ror(_ m: UInt8) -> UInt8 {
        let r = (m >> 1) | (c ? 0x80 : 0); c = m & 1 != 0; setNZ(r); v = n != c; return r
    }
    private func asr(_ m: UInt8) -> UInt8 { c = m & 1 != 0; let r = (m >> 1) | (m & 0x80); setNZ(r); v = n != c; return r }
    private func asl(_ m: UInt8) -> UInt8 { c = m & 0x80 != 0; let r = m << 1; setNZ(r); v = n != c; return r }
    private func rol(_ m: UInt8) -> UInt8 {
        let r = (m << 1) | (c ? 1 : 0); c = m & 0x80 != 0; setNZ(r); v = n != c; return r
    }
    private func dec(_ m: UInt8) -> UInt8 { let r = m &- 1; v = m == 0x80; setNZ(r); return r }
    private func inc(_ m: UInt8) -> UInt8 { let r = m &+ 1; v = m == 0x7F; setNZ(r); return r }
    private func tst(_ m: UInt8) { setNZ(m); v = false; c = false }
    private func clr() -> UInt8 { n = false; z = true; v = false; c = false; return 0 }

    private func cpx(_ m: UInt16) {
        let diff = Int(x) - Int(m)
        let res = UInt16(truncatingIfNeeded: diff)
        setNZ16(res)
        v = ((x ^ m) & (x ^ res) & 0x8000) != 0
    }

    private func daa() {
        var correction: UInt8 = 0
        var carry = c
        let lo = a & 0x0F, hi = a >> 4
        if h || lo > 9 { correction |= 0x06 }
        if carry || hi > 9 || (hi > 8 && lo > 9) { correction |= 0x60; carry = true }
        let res = UInt16(a) + UInt16(correction)
        a = UInt8(res & 0xFF)
        setNZ(a)
        // V is undefined on the 6800 after DAA; most implementations clear it.
        v = false
        c = carry || res > 0xFF
    }

    private func pushAll() {
        push(UInt8(pc & 0xFF)); push(UInt8(pc >> 8))
        push(UInt8(x & 0xFF)); push(UInt8(x >> 8))
        push(a); push(b); push(ccr)
    }

    private func branch(_ cond: Bool) {
        let off = Int8(bitPattern: fetch())
        if cond { pc = UInt16(truncatingIfNeeded: Int(pc) + Int(off)) }
    }

    // MARK: execution

    /// Executes one instruction (or services an interrupt). Returns cycles used.
    @discardableResult
    func step() -> Int {
        if nmiPending {
            nmiPending = false
            if !waiting { pushAll() }
            waiting = false
            i = true
            pc = read16(0xFFFC)
            cycles += 12
            return 12
        }
        if irqLine && !i {
            if !waiting { pushAll() }
            waiting = false
            i = true
            pc = read16(0xFFF8)
            cycles += 12
            return 12
        }
        if waiting { cycles += 1; return 1 }

        let op = fetch()
        let cyc = execute(op)
        cycles += UInt64(cyc)
        return cyc
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func execute(_ op: UInt8) -> Int {
        switch op {
        // Inherent
        case 0x01: return 2
        case 0x06: ccr = a; return 2
        case 0x07: a = ccr; return 2
        case 0x08: x &+= 1; z = x == 0; return 4
        case 0x09: x &-= 1; z = x == 0; return 4
        case 0x0A: v = false; return 2
        case 0x0B: v = true; return 2
        case 0x0C: c = false; return 2
        case 0x0D: c = true; return 2
        case 0x0E: i = false; return 2
        case 0x0F: i = true; return 2
        case 0x10: a = sub(a, b, borrow: false); return 2
        case 0x11: _ = sub(a, b, borrow: false); return 2
        case 0x16: b = logic(a); return 2
        case 0x17: a = logic(b); return 2
        case 0x19: daa(); return 2
        case 0x1B: a = add(a, b, carry: false); return 2

        // Branches
        case 0x20: branch(true); return 4
        case 0x21: branch(false); return 4  // BRN is undocumented on 6800 but harmless
        case 0x22: branch(!(c || z)); return 4
        case 0x23: branch(c || z); return 4
        case 0x24: branch(!c); return 4
        case 0x25: branch(c); return 4
        case 0x26: branch(!z); return 4
        case 0x27: branch(z); return 4
        case 0x28: branch(!v); return 4
        case 0x29: branch(v); return 4
        case 0x2A: branch(!n); return 4
        case 0x2B: branch(n); return 4
        case 0x2C: branch(n == v); return 4
        case 0x2D: branch(n != v); return 4
        case 0x2E: branch(!z && n == v); return 4
        case 0x2F: branch(z || n != v); return 4

        // Stack / transfer
        case 0x30: x = sp &+ 1; return 4
        case 0x31: sp &+= 1; return 4
        case 0x32: a = pull(); return 4
        case 0x33: b = pull(); return 4
        case 0x34: sp &-= 1; return 4
        case 0x35: sp = x &- 1; return 4
        case 0x36: push(a); return 4
        case 0x37: push(b); return 4
        case 0x39: let hi = pull(), lo = pull(); pc = (UInt16(hi) << 8) | UInt16(lo); return 5
        case 0x3B:
            ccr = pull(); b = pull(); a = pull()
            let xh = pull(), xl = pull(); x = (UInt16(xh) << 8) | UInt16(xl)
            let ph = pull(), pl = pull(); pc = (UInt16(ph) << 8) | UInt16(pl)
            return 10
        case 0x3E: pushAll(); waiting = true; return 9
        case 0x3F: pushAll(); i = true; pc = read16(0xFFFA); return 12

        // Accumulator A / B single operand
        case 0x40: a = neg(a); return 2
        case 0x43: a = com(a); return 2
        case 0x44: a = lsr(a); return 2
        case 0x46: a = ror(a); return 2
        case 0x47: a = asr(a); return 2
        case 0x48: a = asl(a); return 2
        case 0x49: a = rol(a); return 2
        case 0x4A: a = dec(a); return 2
        case 0x4C: a = inc(a); return 2
        case 0x4D: tst(a); return 2
        case 0x4F: a = clr(); return 2
        case 0x50: b = neg(b); return 2
        case 0x53: b = com(b); return 2
        case 0x54: b = lsr(b); return 2
        case 0x56: b = ror(b); return 2
        case 0x57: b = asr(b); return 2
        case 0x58: b = asl(b); return 2
        case 0x59: b = rol(b); return 2
        case 0x5A: b = dec(b); return 2
        case 0x5C: b = inc(b); return 2
        case 0x5D: tst(b); return 2
        case 0x5F: b = clr(); return 2

        // Memory single operand: 0x6x indexed (7 cycles), 0x7x extended (6 cycles)
        case 0x60...0x7F:
            let indexed = op < 0x70
            let ea = indexed ? eaIndexed() : eaExtended()
            let base = indexed ? 7 : 6
            switch op & 0x0F {
            case 0x0: wr(ea, neg(rd(ea))); return base
            case 0x3: wr(ea, com(rd(ea))); return base
            case 0x4: wr(ea, lsr(rd(ea))); return base
            case 0x6: wr(ea, ror(rd(ea))); return base
            case 0x7: wr(ea, asr(rd(ea))); return base
            case 0x8: wr(ea, asl(rd(ea))); return base
            case 0x9: wr(ea, rol(rd(ea))); return base
            case 0xA: wr(ea, dec(rd(ea))); return base
            case 0xC: wr(ea, inc(rd(ea))); return base
            case 0xD: tst(rd(ea)); return base
            case 0xE: pc = ea; return indexed ? 4 : 3
            case 0xF: wr(ea, clr()); return base
            default: return illegal()
            }

        // Accumulator / memory ops: 0x80-0xBF (A), 0xC0-0xFF (B)
        default:
            if op >= 0x80 { return accumulatorOp(op) }
            return illegal()
        }
    }

    private func illegal() -> Int { illegalOpcodeCount += 1; return 2 }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func accumulatorOp(_ op: UInt8) -> Int {
        let isB = op >= 0xC0
        let mode = (op >> 4) & 0x3   // 0 imm, 1 dir, 2 idx, 3 ext
        let low = op & 0x0F

        // 16-bit ops and special cases first
        switch op {
        case 0x8C: cpx(fetch16()); return 3
        case 0x9C: cpx(read16(eaDirect())); return 4
        case 0xAC: cpx(read16(eaIndexed())); return 6
        case 0xBC: cpx(read16(eaExtended())); return 5
        case 0x8D:
            let off = Int8(bitPattern: fetch())
            push(UInt8(pc & 0xFF)); push(UInt8(pc >> 8))
            pc = UInt16(truncatingIfNeeded: Int(pc) + Int(off))
            return 8
        case 0xAD:
            let ea = eaIndexed(); push(UInt8(pc & 0xFF)); push(UInt8(pc >> 8)); pc = ea; return 8
        case 0xBD:
            let ea = eaExtended(); push(UInt8(pc & 0xFF)); push(UInt8(pc >> 8)); pc = ea; return 9
        case 0x8E: sp = fetch16(); setNZ16(sp); v = false; return 3
        case 0x9E: sp = read16(eaDirect()); setNZ16(sp); v = false; return 4
        case 0xAE: sp = read16(eaIndexed()); setNZ16(sp); v = false; return 6
        case 0xBE: sp = read16(eaExtended()); setNZ16(sp); v = false; return 5
        case 0x9F: write16(eaDirect(), sp); setNZ16(sp); v = false; return 5
        case 0xAF: write16(eaIndexed(), sp); setNZ16(sp); v = false; return 7
        case 0xBF: write16(eaExtended(), sp); setNZ16(sp); v = false; return 6
        case 0xCE: x = fetch16(); setNZ16(x); v = false; return 3
        case 0xDE: x = read16(eaDirect()); setNZ16(x); v = false; return 4
        case 0xEE: x = read16(eaIndexed()); setNZ16(x); v = false; return 6
        case 0xFE: x = read16(eaExtended()); setNZ16(x); v = false; return 5
        case 0xDF: write16(eaDirect(), x); setNZ16(x); v = false; return 5
        case 0xEF: write16(eaIndexed(), x); setNZ16(x); v = false; return 7
        case 0xFF: write16(eaExtended(), x); setNZ16(x); v = false; return 6
        default: break
        }

        // Undefined in this block
        if low == 0x3 || low == 0xC || low == 0xD || low == 0xE || low == 0xF { return illegal() }
        if low == 0x7 && mode == 0 { return illegal() }  // STA immediate

        let readCycles = [2, 3, 5, 4][Int(mode)]
        let storeCycles = [0, 4, 6, 5][Int(mode)]

        if low == 0x7 {  // store
            let ea: UInt16
            switch mode {
            case 1: ea = eaDirect()
            case 2: ea = eaIndexed()
            default: ea = eaExtended()
            }
            let r = isB ? b : a
            wr(ea, r); setNZ(r); v = false
            return storeCycles
        }

        let m: UInt8
        switch mode {
        case 0: m = fetch()
        case 1: m = rd(eaDirect())
        case 2: m = rd(eaIndexed())
        default: m = rd(eaExtended())
        }
        var acc = isB ? b : a
        switch low {
        case 0x0: acc = sub(acc, m, borrow: false)
        case 0x1: _ = sub(acc, m, borrow: false)
        case 0x2: acc = sub(acc, m, borrow: c)
        case 0x4: acc = logic(acc & m)
        case 0x5: _ = logic(acc & m)
        case 0x6: acc = logic(m)
        case 0x8: acc = logic(acc ^ m)
        case 0x9: acc = add(acc, m, carry: c)
        case 0xA: acc = logic(acc | m)
        case 0xB: acc = add(acc, m, carry: false)
        default: return illegal()
        }
        if isB { b = acc } else { a = acc }
        return readCycles
    }
}
