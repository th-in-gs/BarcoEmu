// Codes the editing keyboard sends, as dispatched by the firmware's key table
// at $F0B1 and its menus. Names follow the firmware's own prompts.

enum BarcoKey: String, CaseIterable {
    case escape = "ESC"
    case enter = "CR"
    case up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT"
    case lineEnd = "TAB"
    case backspace = "BS"
    case deleteChar = "DEL"
    case insertChar = "INS"
    case insertLine = "INSLINE"  // Ctrl-L: insert a blank line
    case cutLine = "CUTLINE"     // Ctrl-D: delete the line into the line buffer
    case pasteLine = "PASTELINE" // Ctrl-Y: insert the line buffer above the cursor
    case home = "HOME"          // cursor to top left (ESC HOME clears the screen)
    case menu = "END"           // memory/serial menu; END again starts the display
    case pageUp = "PGUP"        // menu: load page from memory
    case pageDown = "PGDN"      // menu: save page to memory
    case overview = "OVERVIEW"  // show every page in turn
    case testPattern = "TESTPATTERN"
    case eraseAll = "ERASEALL"
    case f1 = "F1", f2 = "F2", f3 = "F3", f4 = "F4", f5 = "F5", f6 = "F6"
    case f7 = "F7", f8 = "F8", f9 = "F9", f10 = "F10", f11 = "F11", f12 = "F12"

    var code: UInt8 {
        switch self {
        case .escape: return 0x1B
        case .enter: return 0x0D
        case .up: return 0x11
        case .down: return 0x14
        case .left: return 0x12
        case .right: return 0x13
        case .lineEnd: return 0x09
        case .backspace: return 0x08
        case .deleteChar: return 0x7F
        case .insertChar: return 0xB0
        case .insertLine: return 0x0C
        case .cutLine: return 0x04
        case .pasteLine: return 0x19
        case .home: return 0xB7
        case .menu: return 0xB1
        case .pageUp: return 0xB9
        case .pageDown: return 0xB3
        case .overview: return 0xAA
        case .testPattern: return 0x9E
        case .eraseAll: return 0x9F
        case .f1: return 0x80
        case .f2: return 0x81
        case .f3: return 0x82
        case .f4: return 0x83
        case .f5: return 0x84
        case .f6: return 0x85
        case .f7: return 0x86
        case .f8: return 0x87
        case .f9: return 0x88
        case .f10: return 0x89
        case .f11: return 0x8A
        case .f12: return 0x8B
        }
    }

    static func named(_ s: String) -> UInt8? {
        if let k = BarcoKey(rawValue: s.uppercased()) { return k.code }
        if s.lowercased().hasPrefix("0x"), let v = UInt8(s.dropFirst(2), radix: 16) { return v }
        return nil
    }
}
