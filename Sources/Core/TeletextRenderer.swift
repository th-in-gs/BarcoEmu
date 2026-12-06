// SAA5050 Teletext character generator, driven by the 6845's timing.
//
// Produces an RGBA frame of the visible PAL picture. Each character cell is
// 12 x (2 * scanlines) output pixels: horizontal half-pixels allow the
// SAA5050's diagonal character rounding, and each scanline is drawn twice.

struct TeletextRenderer {
    static let charWidth = 12
    /// Visible picture: 52 character clocks (52 us) x 287 lines, doubled vertically.
    static let visibleChars = 52
    static let visibleLines = 287
    static let width = visibleChars * charWidth
    static let height = visibleLines * 2

    static let palette: [UInt32] = [
        0xFF00_0000, 0xFF00_00FF, 0xFF00_FF00, 0xFF00_FFFF,
        0xFFFF_0000, 0xFFFF_00FF, 0xFFFF_FF00, 0xFFFF_FFFF,
    ]  // ABGR (little-endian RGBA bytes): black red green yellow blue magenta cyan white

    struct Cell {
        var code: UInt8 = 0x20
        var fg: UInt8 = 7
        var bg: UInt8 = 0
        var mosaic = false
        var separated = false
        var flash = false
        var doubleHeight = false
        var blank = false
        var conceal = false
    }

    /// Decodes one row of character codes into display cells (SAA5050 rules).
    static func decodeRow(_ codes: [UInt8], bottomHalfRow: Bool) -> (cells: [Cell], hasDoubleHeight: Bool) {
        var cells = [Cell](repeating: Cell(), count: codes.count)
        var fg: UInt8 = 7, bg: UInt8 = 0
        var graphics = false, separated = false, flash = false, dh = false
        var hold = false, conceal = false
        var held: UInt8 = 0x20, heldSeparated = false
        var hasDH = false

        for (idx, raw) in codes.enumerated() {
            let ch = raw & 0x7F
            var cell = Cell()
            if ch < 0x20 {
                // Set-at attributes
                switch ch {
                case 0x09: flash = false
                case 0x0C: if dh { held = 0x20 }; dh = false
                case 0x18: conceal = true
                case 0x19: separated = false
                case 0x1A: separated = true
                case 0x1C: bg = 0
                case 0x1D: bg = fg
                case 0x1E: hold = true
                default: break
                }
                if hold && graphics {
                    cell.code = held; cell.mosaic = true; cell.separated = heldSeparated
                } else {
                    cell.code = 0x20
                }
                cell.fg = fg; cell.bg = bg; cell.flash = flash; cell.doubleHeight = dh; cell.conceal = conceal
                // Set-after attributes
                switch ch {
                case 0x01...0x07: fg = ch; graphics = false; conceal = false; held = 0x20
                case 0x08: flash = true
                case 0x0D: if !dh { held = 0x20 }; dh = true
                case 0x11...0x17: fg = ch - 0x10; graphics = true; conceal = false
                case 0x1F: hold = false
                default: break
                }
            } else {
                cell.code = ch
                cell.fg = fg; cell.bg = bg; cell.flash = flash; cell.doubleHeight = dh; cell.conceal = conceal
                if graphics && ch & 0x20 != 0 {
                    cell.mosaic = true; cell.separated = separated
                    held = ch; heldSeparated = separated
                }
            }
            if cell.doubleHeight { hasDH = true }
            if bottomHalfRow && !cell.doubleHeight { cell.blank = true }
            cells[idx] = cell
        }
        return (cells, hasDH)
    }

    /// Glyph row bits (6 px wide, bit 5 = leftmost) for SAA5050 line 0-9.
    @inline(__always) static func glyphLine(_ code: UInt8, _ line: Int) -> UInt8 {
        guard line >= 1, line <= 9, code >= 0x20 else { return 0 }
        return SAA5050Font.glyphs[Int(code) - 0x20][line - 1]  // occupies bits 4..0 (cols 1-5)
    }

    /// 12 half-pixel mask (bit 11 = leftmost) for an alphanumeric with rounding.
    static func roundedLine(_ code: UInt8, line: Int, lowerHalf: Bool) -> UInt16 {
        let cur = glyphLine(code, line)
        let nb = glyphLine(code, lowerHalf ? line + 1 : line - 1)
        var out: UInt16 = 0
        for px in 0..<6 where cur & (0x20 >> px) != 0 {
            out |= 0b11 << (10 - 2 * px)
        }
        // Diagonal rounding: fill half-pixels where the stroke steps diagonally.
        for px in 0..<5 {
            let l = UInt8(0x20 >> px), r = UInt8(0x20 >> (px + 1))
            let curL = cur & l != 0, curR = cur & r != 0
            let nbL = nb & l != 0, nbR = nb & r != 0
            if curL && !curR && nbR && !nbL { out |= 1 << (10 - 2 * (px + 1) + 1) }
            if curR && !curL && nbL && !nbR { out |= 1 << (10 - 2 * px) }
        }
        return out
    }

    static func mosaicLine(_ code: UInt8, line: Int, separated: Bool) -> UInt16 {
        let band: Int
        let lastLineOfBand: Bool
        switch line {
        case 0...2: band = 0; lastLineOfBand = line == 2
        case 3...6: band = 1; lastLineOfBand = line == 6
        default: band = 2; lastLineOfBand = line == 9
        }
        if separated && lastLineOfBand { return 0 }
        let bits: [(UInt8, UInt8)] = [(0x01, 0x02), (0x04, 0x08), (0x10, 0x40)]
        let (lb, rb) = bits[band]
        var out: UInt16 = 0
        // 12 half-pixels: left cell = bits 11..6, right cell = bits 5..0.
        // Separated graphics drop the leftmost pixel of each cell.
        if code & lb != 0 { out |= separated ? 0b0011_1100_0000 : 0b1111_1100_0000 }
        if code & rb != 0 { out |= separated ? 0b0000_0000_1111 : 0b0000_0011_1111 }
        return out
    }

    struct Inputs {
        var crtc: CRTC6845
        var readVideo: (Int) -> UInt8  // 14-bit 6845 memory address -> byte
        var doubleScan: Bool           // PB5 low: SAA5050 line counter driven at half rate
        var frameCount: Int
    }

    /// Renders a frame into `buffer` (width*height pixels, ABGR).
    static func render(_ inp: Inputs, into buffer: inout [UInt32]) {
        let black = palette[0]
        if buffer.count != width * height { buffer = [UInt32](repeating: black, count: width * height) }
        for i in buffer.indices { buffer[i] = black }
        let crtc = inp.crtc
        guard crtc.isProgrammed, crtc.horizontalDisplayed > 0, crtc.verticalDisplayed > 0 else { return }

        let lines = crtc.scanLinesPerRow
        let htotal = crtc.horizontalTotal
        // Horizontal framing: the monitor's visible area starts a fixed time after
        // horizontal sync (chosen so both of the firmware's modes sit centred).
        let firstVisibleChar = Double(crtc.hSyncPosition) + 8.75
        let leftOffsetChars = Double(htotal) - firstVisibleChar
        let leftPx = Int(leftOffsetChars * Double(charWidth))
        // Vertical framing: picture starts ~23 lines after the start of vsync.
        let vsyncLine = crtc.vSyncPosition * lines
        let topLine = crtc.totalScanLines - vsyncLine - 23

        let flashOn = (inp.frameCount % 50) < 37
        let cursorBlinkOn: Bool
        switch crtc.cursorMode {
        case 2: cursorBlinkOn = (inp.frameCount / 8) % 2 == 0
        case 3: cursorBlinkOn = (inp.frameCount / 16) % 2 == 0
        default: cursorBlinkOn = true
        }
        let cursorVisible = crtc.cursorMode != 1 && cursorBlinkOn

        var previousRowHadDH = false
        var previousWasBottom = false
        for row in 0..<crtc.verticalDisplayed {
            let rowAddr = crtc.startAddress + row * crtc.horizontalDisplayed
            var codes = [UInt8](repeating: 0x20, count: crtc.horizontalDisplayed)
            for col in codes.indices { codes[col] = inp.readVideo((rowAddr + col) & 0x3FFF) }
            let bottom = previousRowHadDH && !previousWasBottom
            let (cells, hasDH) = decodeRow(codes, bottomHalfRow: bottom)
            previousRowHadDH = hasDH
            previousWasBottom = bottom

            for scan in 0..<lines {
                let crtLine = topLine + row * lines + scan
                for sub in 0..<2 {
                    let y = crtLine * 2 + sub
                    guard y >= 0, y < height else { continue }
                    // Position within the 20 half-lines of an SAA5050 character.
                    let halfLine = inp.doubleScan ? (scan * 2 + sub) / 2 : scan * 2 + sub
                    let cursorRow = cursorVisible && scan >= crtc.cursorStartLine && scan <= crtc.cursorEndLine
                    for (col, cell) in cells.enumerated() {
                        let x0 = leftPx + col * charWidth
                        if x0 + charWidth <= 0 || x0 >= width { continue }
                        var hl = halfLine
                        if cell.doubleHeight { hl = hl / 2 + (bottom ? 10 : 0) }
                        let gl = min(hl / 2, 9)
                        var mask: UInt16 = 0
                        let showFg = !(cell.flash && !flashOn) && !cell.conceal && !cell.blank
                        if showFg && hl < 20 {
                            if cell.mosaic {
                                mask = mosaicLine(cell.code, line: gl, separated: cell.separated)
                            } else {
                                mask = roundedLine(cell.code, line: gl, lowerHalf: hl % 2 == 1)
                            }
                        }
                        if cursorRow && ((rowAddr + col) & 0x3FFF) == (crtc.cursorAddress & 0x3FFF) {
                            mask ^= 0x0FFF
                        }
                        let fgc = palette[Int(cell.fg & 7)], bgc = palette[Int(cell.bg & 7)]
                        let base = y * width
                        for px in 0..<charWidth {
                            let x = x0 + px
                            guard x >= 0, x < width else { continue }
                            buffer[base + x] = mask & (0x800 >> px) != 0 ? fgc : bgc
                        }
                    }
                }
            }
        }
    }
}
