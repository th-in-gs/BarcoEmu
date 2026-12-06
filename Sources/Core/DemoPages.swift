// A few ready-made pages, so the carousel has something to show.
// Rows are 40 characters; control codes use the Teletext values below.

enum TT {
    static let red: UInt8 = 0x01, green: UInt8 = 0x02, yellow: UInt8 = 0x03, blue: UInt8 = 0x04
    static let magenta: UInt8 = 0x05, cyan: UInt8 = 0x06, white: UInt8 = 0x07
    static let flash: UInt8 = 0x08, steady: UInt8 = 0x09
    static let gRed: UInt8 = 0x11, gGreen: UInt8 = 0x12, gYellow: UInt8 = 0x13, gBlue: UInt8 = 0x14
    static let gMagenta: UInt8 = 0x15, gCyan: UInt8 = 0x16, gWhite: UInt8 = 0x17
    static let separated: UInt8 = 0x1A, contiguous: UInt8 = 0x19
    static let blackBackground: UInt8 = 0x1C, newBackground: UInt8 = 0x1D
    static let holdGraphics: UInt8 = 0x1E, releaseGraphics: UInt8 = 0x1F
}

enum DemoPages {
    /// One 40-column row built from control codes and text.
    static func row(_ parts: Any...) -> [UInt8] {
        var out: [UInt8] = []
        for p in parts {
            if let b = p as? UInt8 {
                out.append(b)
            } else if let s = p as? String {
                // On the SAA5050, '#' lives at 0x5F; 0x23 is the pound sign.
                out += s.utf8.map { $0 == 0x23 ? 0x5F : $0 }
            }
        }
        out = Array(out.prefix(40))
        return out + [UInt8](repeating: 0x20, count: 40 - out.count)
    }

    static func fill(_ code: UInt8, _ n: Int) -> String { String(repeating: Character(UnicodeScalar(code)), count: n) }

    static var all: [DisplayPage] {
        let solid = fill(0x7F, 39)
        let top = fill(0x7C, 39), bottom = fill(0x2F, 39)

        let welcome = [
            row(TT.gBlue, top),
            row(TT.blue, TT.newBackground, TT.yellow, "      WELCOME TO THE"),
            row(TT.blue, TT.newBackground, TT.white, "        MAKERSPACE"),
            row(TT.gBlue, bottom),
            row(""),
            row(TT.cyan, "   Make  *  Mend  *  Learn  *  Share"),
            row(""),
            row(TT.gRed, TT.separated, fill(0x7F, 8), TT.gYellow, fill(0x7F, 8), TT.gGreen, fill(0x7F, 8),
                TT.gCyan, fill(0x7F, 8)),
            row(""),
            row(TT.green, "  Open to members every day"),
            row(""),
            row(TT.white, "      Press ", TT.yellow, "*", TT.white, "page", TT.yellow, "#", TT.white, " on the keypad"),
        ]

        let hours = [
            row(TT.red, TT.newBackground, TT.white, "  OPENING HOURS"),
            row(""),
            row(TT.yellow, " Monday   ", TT.white, " 18:00 - 22:00"),
            row(TT.yellow, " Tuesday  ", TT.white, " 18:00 - 22:00"),
            row(TT.yellow, " Wednesday", TT.white, " 10:00 - 22:00"),
            row(TT.yellow, " Thursday ", TT.white, " 18:00 - 22:00"),
            row(TT.yellow, " Friday   ", TT.white, " 18:00 - 23:00"),
            row(TT.yellow, " Saturday ", TT.white, " 10:00 - 18:00"),
            row(TT.yellow, " Sunday   ", TT.white, " 12:00 - 17:00"),
            row(""),
            row(TT.magenta, " Open evening ", TT.flash, TT.white, "EVERY THURSDAY"),
            row(TT.gMagenta, solid),
        ]

        let safety = [
            row(TT.yellow, TT.newBackground, TT.red, "  WORKSHOP SAFETY"),
            row(""),
            row(TT.green, " 1", TT.white, "Wear eye protection"),
            row(TT.green, " 2", TT.white, "Tie back long hair"),
            row(TT.green, " 3", TT.white, "Ask before using the laser"),
            row(TT.green, " 4", TT.white, "Never work alone on machines"),
            row(TT.green, " 5", TT.white, "Tidy up when you finish"),
            row(""),
            row(TT.cyan, " Induction sessions: ask a host"),
            row(""),
            row(TT.red, TT.flash, "        THANK YOU!"),
            row(""),
        ]

        // A little mosaic picture: a 6800 chip with legs.
        let legs = String(repeating: "j ", count: 14)
        let chip = [
            row(TT.cyan, " Powered by the Motorola 6800"),
            row(""),
            row(TT.gWhite, "     ", legs),
            row(TT.gWhite, "    ", fill(0x7F, 30)),
            // Control codes occupy a cell: hold graphics keeps the chip body solid
            // across them, and the background is switched back to white, then black.
            row(TT.gWhite, "    ", UInt8(0x7F), TT.holdGraphics, UInt8(0x7F), TT.blue, TT.newBackground,
                TT.white, " MC6802 1982 ", TT.gWhite, TT.newBackground, fill(0x7F, 8), TT.blackBackground),
            row(TT.gWhite, "    ", fill(0x7F, 30)),
            row(TT.gWhite, "     ", String(repeating: "5 ", count: 14)),
            row(""),
            row(TT.yellow, " 6845 CRTC  ", TT.green, "SAA5050", TT.magenta, " 6821 PIA"),
            row(TT.white, " 6850 ACIA  ", TT.cyan, "32K battery-backed RAM"),
            row(""),
            row(TT.blue, TT.newBackground, TT.white, "  Emulated on a Mac, 2026"),
        ]

        return [
            DisplayPage(number: 1, duration: 8, data: welcome.flatMap { $0 }),
            DisplayPage(number: 2, duration: 8, data: hours.flatMap { $0 }),
            DisplayPage(number: 3, duration: 8, data: safety.flatMap { $0 }),
            DisplayPage(number: 4, duration: 8, data: chip.flatMap { $0 }),
        ]
    }
}
