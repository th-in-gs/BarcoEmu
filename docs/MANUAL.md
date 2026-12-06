# Barco Advertising Display — Operating Manual

*Reconstructed from the controller's firmware (2732 EPROM labelled "BPAD C4C"), with notes on using the emulator.*

> **About this manual.** No original documentation for this product has been found. Everything here was worked out by disassembling the firmware and then checking the behaviour in the emulator. Key names, signal names and some purposes are therefore our own. Where something is an inference rather than a certainty, it is marked *(inferred)*.

---

## Contents

1. [What the system is](#1-what-the-system-is)
2. [Operating modes at a glance](#2-operating-modes-at-a-glance)
3. [Switching on](#3-switching-on)
4. [The slideshow](#4-the-slideshow)
5. [The page keypad](#5-the-page-keypad)
6. [Editing pages](#6-editing-pages)
7. [The memory and modem menu (END)](#7-the-memory-and-modem-menu-end)
8. [Maintenance functions](#8-maintenance-functions)
9. [Remote updating over the phone line](#9-remote-updating-over-the-phone-line)
10. [Memory and power](#10-memory-and-power)
11. [Technical reference](#11-technical-reference)
12. [Using the emulator](#12-using-the-emulator)
13. [Credits](#13-credits)

---

## 1. What the system is

The Barco Advertising Display is a 1980s electronic notice board. A controller box drives an ordinary colour monitor or TV with Teletext-style pages: up to **64 pages**, each **12 lines of 40 characters** in large double-height text, with colours, flashing text and block graphics. The pages cycle as a slideshow, and each page can be shown for its own number of seconds.

Pages can be:

- **typed and edited locally** with a serial editing keyboard;
- **selected by viewers** with a 12-key telephone-style keypad;
- **sent remotely** from a central computer over the telephone network. The display answers the phone by itself and stores the pages it receives.

All pages are kept in battery-backed memory, so they survive a power cut.

| Unit              | Purpose                                                                                             |
| ----------------- | --------------------------------------------------------------------------------------------------- |
| Controller        | MC6802 CPU, MC6845 video controller, SAA5050 Teletext character generator, 32 KB battery-backed RAM |
| Monitor           | Colour PAL monitor or TV (50 Hz)                                                                    |
| Page keypad       | 12 keys: `1`–`9`, `*`, `0`, `#`                                                                     |
| Editing keyboard  | Serial ASCII keyboard with function keys and a numeric navigation pad                               |
| Modem / line unit | Telephone line with ring detection, an answer relay and a serial modem                              |

## 2. Operating modes at a glance

```
            power on
               │
        ┌──────▼──────┐  ESC   ┌──────────┐
        │ Sign-on     ├───────►│  Editor  │◄──────────────┐
        │ screen      │        └────┬─────┘               │
        └──────┬──────┘   END, END  │  ▲ ESC              │
   pages in    │ (after ~20 s)      ▼  │                  │ any other key
   memory      └─────────────►┌──────────┐  END  ┌───────┴──────┐
                              │Slideshow ├──────►│  (from the   │
                              └──┬───┬───┘       │ editor only) │
                    keypad  *    │   │ ring or   │ Memory/modem │
                       ┌─────────┘   │ carrier   │     menu     │
                       ▼             ▼           └──────────────┘
                ┌───────────┐  ┌──────────────┐
                │ Keypad    │  │ Auto Loading │── carrier lost ─► Slideshow
                │ page view │  └──────────────┘
                └─────┬─────┘
                *0#   └──────────────────────────────────────────► Slideshow
```

## 3. Switching on

1. The **sign-on screen** appears: *B A R C O electronic nv — Advertising Display*, in white on a red band.
2. The controller checks whether its battery-backed memory survived. If it did not (for example, the battery went flat), the page list is cleared and the display **stays on the sign-on screen** until someone enters the editor.
3. If memory is intact and holds at least one page, the **slideshow starts after about 20 seconds**.

Press **ESC** on the editing keyboard at any time during the sign-on screen to go straight to the [editor](#6-editing-pages).

During the sign-on screen (after the first 10 seconds) the display also answers the phone and responds to the keypad, just as it does in the slideshow.

## 4. The slideshow

The slideshow shows every stored page in order, **1 to 64**, then starts again at page 1. Each page stays up for the number of seconds given when it was saved (00–99). Pages with a time of **00 are skipped**: they stay in memory but are not shown. If every page has time 00, or memory is empty, the sign-on screen is shown instead.

While the slideshow runs, the display:

- watches the **page keypad**. Pressing `*` starts a page selection; see [section 5](#5-the-page-keypad).
- watches the **phone line**. A ring makes it answer; see [section 9](#9-remote-updating-over-the-phone-line).
- watches the **editing keyboard**. **ESC** stops the slideshow and opens the editor.

In the slideshow the video controller switches to a 12-row, double-scanned picture, so every line of a page fills two text rows on the screen.

## 5. The page keypad

The keypad lets passers-by call up a page. Key in:

| Keys                        | Effect                                     |
| --------------------------- | ------------------------------------------ |
| `*` *n* `#` or `*` *nn* `#` | Show page *nn* (1–64)                      |
| `#`                         | Show the next page                         |
| `*` `#`                     | Show the previous page                     |
| `*` `0` `#`                 | Leave keypad mode and resume the slideshow |

What you type is echoed on the bottom line, along with the page number and its slideshow time. A selected page **stays on screen** until another keypad command is given. While in keypad mode, the editing keyboard and the phone line are ignored. Use `*0#` to get back to the slideshow.

Page numbers above 64, or more than two digits, are ignored and the entry is cleared.

## 6. Editing pages

### 6.1 Entering and leaving the editor

- **Enter:** press **ESC** during the sign-on screen or the slideshow. The editor starts with a blank page.
- **Leave:** press **END** to open the [memory menu](#7-the-memory-and-modem-menu-end), then **END** again to start the slideshow.

Save your page with **END**, **PG DN** before leaving, or it is lost.

### 6.2 The editing screen

The page being edited fills the top of the screen: **12 lines of 40 characters in double height**, exactly as they will appear in the slideshow. The bottom line is the **status line**:

```
  03,17   G BLUE      ESC Graf  Hold      P05-T08
  │  │    │           │   │     │          │   └── slideshow time for this page (seconds)
  │  │    │           │   │     │          └────── page number (from the last load/save)
  │  │    │           │   │     └─ Hold / Rel (graphics mode only)
  │  │    │           │   └─ Text or Graf mode at the cursor, shown in the current colour
  │  │    │           └─ ESC is waiting for its command letter
  │  │    └─ name of the control code under the cursor, if any
  │  └─ column (01–40)
  └─ line (01–12)
```

The control-code names shown are: `A RED`…`A WHITE` (text colours), `G RED`…`G WHITE` (graphics colours), `FLASH`, `STEADY`, `CONT GR`, `SEP GR`, `BLK BKG`, `NEW BKG`, `HOLD GR` and `REL GR`.

### 6.3 Moving the cursor

| Key                 | Code        | Action                                            |
| ------------------- | ----------- | ------------------------------------------------- |
| Cursor up / down    | `^Q` / `^T` | Up or down a line (down stops at line 12)         |
| Cursor left / right | `^R` / `^S` | Left or right; wraps to the previous or next line |
| Backspace           | `^H`        | Left (same as cursor left)                        |
| RETURN              | `^M`        | Start of the next line                            |
| TAB                 | `^I`        | Last column of the line                           |
| F10                 |             | First column of the line                          |
| HOME                |             | Top-left of the page                              |

### 6.4 Typing text

Type normally; upper and lower case are both available. Typing **overwrites** what is under the cursor. Use **INS** to open a gap.

The SAA5050 character set differs from ASCII in a few places, and the editor remaps three keys so the visible result matches the key cap:

| Key              | Appears as    |
| ---------------- | ------------- |
| `#`              | #             |
| `` ` ``          | £             |
| `_`              | — (long dash) |
| `[` `\` `]` `^`  | ← ½ → ↑       |
| `{` `\|` `}` `~` | ¼ ‖ ¾ ÷       |

### 6.5 Colours and effects

Teletext colours and effects are set by **control codes**. Each control code takes up one character position, which shows as a space, and affects the rest of the line from that point. The function keys insert them at the cursor:

| Key         | Then          | Inserts                                                                                     |
| ----------- | ------------- | ------------------------------------------------------------------------------------------- |
| **F1**      | digit `1`–`7` | Text colour: 1 red, 2 green, 3 yellow, 4 blue, 5 magenta, 6 cyan, 7 white                   |
| **F2**      | digit `1`–`7` | Graphics colour (switches to block-graphics mode)                                           |
| **F3**      | digit `1`–`7` | Background colour: inserts that colour followed by *New Background*, which uses 2 positions |
| **F3**      | `8`           | *Black Background*                                                                          |
| **F4**      |               | *Flash* or, if already flashing, *Steady*                                                   |
| **ESC** `S` |               | *Separated graphics* or, if already separated, *Contiguous graphics*                        |
| **ESC** `H` |               | *Hold graphics*                                                                             |
| **ESC** `R` |               | *Release graphics*                                                                          |

To make a coloured band with text in it, for example yellow text on blue: **F3 4** (blue background), then **F1 3** (yellow text), then type.

### 6.6 Block graphics (mosaics)

After a graphics colour (**F2**), the line is in **graphics mode** and the status line shows `Graf`. Each character position is then a 2 × 3 block of cells, and the function keys toggle the cells of the block under the cursor:

```
 ┌────┬────┐
 │ F5 │ F6 │
 ├────┼────┤
 │ F7 │ F8 │
 ├────┼────┤
 │ F9 │F11 │
 └────┴────┘
```

| Key in graphics mode               | Action                                                        |
| ---------------------------------- | ------------------------------------------------------------- |
| F5–F9, F11                         | Toggle a cell of the block at the cursor (cursor stays put)   |
| `.`                                | Move right and copy the current block there, for drawing runs |
| `,`                                | Move right, picking up the block found there                  |
| SPACE                              | Write an empty block and move right                           |
| Capital letters, `@`, `[`–`^`, `#` | Typed as text (Teletext "blast-through" capitals)             |

Other characters are ignored in graphics mode.

### 6.7 Line and character editing

| Key          | Action                                                                       |
| ------------ | ---------------------------------------------------------------------------- |
| **INS**      | Insert a space at the cursor; the rest of the line moves right               |
| **DEL**      | Delete the character at the cursor; the rest moves left                      |
| `^L`         | Insert a blank line at the cursor; lines below move down and line 12 is lost |
| `^D`         | Cut the line into the line buffer; lines below move up                       |
| `^Y`         | Insert the line buffer above the cursor                                      |
| **ESC** `L`  | Clear from the cursor to the end of the line                                 |
| **ESC** `P`  | Clear from the cursor to the end of the page                                 |
| **ESC** HOME | Clear the whole page                                                         |

### 6.8 F12 — hold

**F12** turns the cursor off, switches the controller's line relay on (and its PB4 line off), and waits until **F12** is pressed again. The purpose is not certain *(inferred)*. The same outputs are used when the display answers a call, so F12 probably switches the editor's picture or the modem onto the line, or lets an operator view the page without the cursor.

## 7. The memory and modem menu (END)

Press **END** in the editor. The status line shows:

```
 PG UP - PG DN - END - Load - Save - Dump
```

| Key           | Prompt               | Action                                                                                                                                                                                      |
| ------------- | -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **PG UP**     | `Load Page --`       | Type a 2-digit page number (01–64) to load that page into the editor                                                                                                                        |
| **PG DN**     | `Save Page -- (--)`  | Type a 2-digit page number, then a 2-digit time in seconds (00–99), to save the screen as that page and set its slideshow time. Time 00 stores the page but leaves it out of the slideshow. |
| **END**       |                      | Start the slideshow                                                                                                                                                                         |
| `L`           | `Loading Buffer`     | Receive one page from the modem into the editor (it is not stored). Waits up to 10 s for carrier.                                                                                           |
| `S`           | `Saving Buffer`      | Send the editor page to the modem, with the page number and time shown in the status line                                                                                                   |
| `D`           | `Dump from -- to --` | Send stored pages *from*–*to* (2 digits each) to the modem, one after another                                                                                                               |
| any other key |                      | Back to the editor                                                                                                                                                                          |

**ESC** while typing a number cancels back to the editor. A page number above 64 repeats the prompt.

For `S` and `D` the controller raises its request-to-send line, waits about **3 seconds** for the modem to connect, then transmits. If the modem drops its clear-to-send signal, the transfer stops.

## 8. Maintenance functions

These are reached with keys from the editing keyboard's numeric pad:

| Key                                   | Action                                                                                                                                                                                           |
| ------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Overview** (`*` on the numeric pad) | Shows pages 1–64 in turn for about 1 second each, with `Overview Pnn-Tnn` on the status line. **SPACE** pauses until another key is pressed. **ESC** stops. Returns to the editor after page 64. |
| **ESC** `^R`                          | Clears the page list: every page's time becomes 00, so the slideshow is empty. The page contents stay in memory and can still be loaded with PG UP.                                              |
| Test-pattern key (code `$9E`)         | Overwrites **every page** with its own page number repeated, for example `0101…`, then runs the Overview. Use it to test memory. Page times are not changed.                                     |
| Erase-all key (code `$9F`)            | **Erases all memory and restarts** the controller, as if the battery had failed.                                                                                                                 |

## 9. Remote updating over the phone line

### 9.1 Calling the display

While the slideshow (or the idle sign-on screen) is running, the controller watches the ring detector. When it sees ringing for about half a second:

1. It operates its **line relay** to answer, and waits for a modem carrier.
2. When carrier is present for 1 second, the screen shows **Auto Loading** and the controller waits for pages.
3. Each page received is shown on the screen. If its page number is 01–64 it is **stored** and its slideshow time set. If its page number is 00 it is only displayed.
4. When the carrier drops, the controller hangs up and the **slideshow restarts** with the new pages.

If carrier appears on the line without ringing (for example a permanently connected line), the display goes into Auto Loading in the same way.

### 9.2 Link format

| Item          | Value                                                                                                      |
| ------------- | ---------------------------------------------------------------------------------------------------------- |
| Serial format | 7 data bits, even parity, 1 stop bit                                                                       |
| Speed         | Set by the modem hardware; the emulator uses 1200 baud *(inferred)*                                        |
| Page frame    | `STX` (0x02), *page* (0–64), *time* (0–99), `EOT` (0x04), `FF` (0x0C), then 480 characters (12 lines × 40) |
| Control codes | Characters 0x00–0x1F inside the page are sent as `ESC` (0x1B) followed by the code + 0x40                  |

The display uses the same frame format when it sends pages with `S` or `D`.

## 10. Memory and power

- The controller has **32 KB of battery-backed RAM**: room for 64 pages, the page list, and the working screen.
- On power-up it checks a 256-byte signature to decide whether memory survived. If not, it clears the page list.
- Losing the battery while the power is off loses all pages.

## 11. Technical reference

### 11.1 Memory map

| Address       | Device                                                              |
| ------------- | ------------------------------------------------------------------- |
| `$0000–$007F` | MC6802 internal RAM (variables, stack)                              |
| `$4000–$7FFF` | Battery-backed RAM, two 16 KB banks selected by PIA PB6             |
| `$8000/$8001` | MC6845 CRTC (register select / data)                                |
| `$A004–$A007` | MC6821 PIA                                                          |
| `$A008/$A009` | MC6850 ACIA (modem)                                                 |
| `$F000–$FFFF` | 2732 EPROM. Reset and NMI go to `$F32F`; IRQ and SWI go to `$F2EE`. |

Bank 0 holds the memory signature (`$4000–$40FF`), the editor screen (`$4100`, 25 rows × 41 bytes), the line buffer (`$4501`), the page list (`$4580–$45BF`, one byte of time per page) and pages 1–31. Bank 1 holds pages 32–64. Each page is 480 bytes; page *n* starts at `$4400 + n × $1E0` in bank 0, or at `$4040 + (n − 31) × $1E0` in bank 1.

### 11.2 PIA connections *(inferred from the firmware)*

| Line     | Direction | Use                                                                                  |
| -------- | --------- | ------------------------------------------------------------------------------------ |
| PA0–PA3  | in        | Keypad rows (active low)                                                             |
| PA4, CA2 | in        | Serial editing keyboard. A falling edge on CA2 interrupts; PA4 is then sampled.      |
| PA5–PA7  | out       | Not used by the firmware                                                             |
| CA1      | in        | Vertical sync, 50 Hz. Used for all timing of the sign-on screen, menus and overview. |
| PB0–PB2  | out       | Keypad columns (driven low one at a time)                                            |
| PB4      | out       | Line control: high when idle, low while answering and during F12                     |
| PB5      | out       | Video mode: high = editor (10-line rows), low = slideshow (double-scanned rows)      |
| PB6      | out       | RAM bank select                                                                      |
| PB7      | out       | Line relay: high = off-hook / answering                                              |
| CB1      | in        | Ring detector                                                                        |

### 11.3 Video modes

|                    | Editor / keypad view                          | Slideshow                                    |
| ------------------ | --------------------------------------------- | -------------------------------------------- |
| Characters × rows  | 41 × 25 (column 0 holds a double-height code) | 40 × 12                                      |
| Scan lines per row | 10                                            | 20 (each Teletext line scanned twice)        |
| Frame              | 312 lines, 64 µs, 50 Hz non-interlaced        | same                                         |
| Screen memory      | `$4100`                                       | the page itself, read directly from page RAM |

### 11.4 Timing *(inferred)*

The CPU appears to run at about **750 kHz**, for example a 3 MHz crystal divided by four in the 6802. At that speed the keyboard routine's bit timing is exactly **300 baud**, and the slideshow's "seconds" last about 1.05 s. The video runs from a separate 1 MHz character clock (6 MHz SAA5050 dot clock).

### 11.5 Editing keyboard

The keyboard sends 8-bit codes at 300 baud: 1 start bit, 8 data bits (LSB first), then at least 1 stop bit. The firmware receives them in software.

| Code        | Key               | Code        | Key                 |
| ----------- | ----------------- | ----------- | ------------------- |
| `$04`       | ^D cut line       | `$80`–`$83` | F1–F4               |
| `$08`       | Backspace (left)  | `$84`–`$88` | F5–F9               |
| `$09`       | TAB (end of line) | `$89`       | F10 (start of line) |
| `$0C`       | ^L insert line    | `$8A`       | F11                 |
| `$0D`       | RETURN            | `$8B`       | F12 (hold)          |
| `$11`       | Cursor up         | `$9E`       | Test pattern        |
| `$12`       | Cursor left       | `$9F`       | Erase all           |
| `$13`       | Cursor right      | `$AA`       | Overview            |
| `$14`       | Cursor down       | `$B0`       | INS                 |
| `$19`       | ^Y paste line     | `$B1`       | END                 |
| `$1B`       | ESC               | `$B3`       | PG DN               |
| `$20`–`$7E` | Characters        | `$B7`       | HOME                |
| `$7F`       | DEL               | `$B9`       | PG UP               |

The `$Bx` codes are the digit codes with bit 7 set: the numeric pad's `0` = INS, `1` = END, `3` = PG DN, `7` = HOME, `9` = PG UP, `*` = Overview.

---

## 12. Using the emulator

### 12.1 Building and running

Requires macOS 13 or later with Xcode installed. From the `BarcoEmu` folder:

```sh
make            # builds build/BarcoEmu.app and build/barco-headless
make run        # builds and opens the app
make test       # CPU tests plus end-to-end tests that run the real ROM
```

### 12.2 The window

- **Screen (left):** the monitor. **Click it** so your typing goes to the editing keyboard.
- **Control unit (right):** the page keypad (click and hold keys), status lamps, and the remote computer controls.
- **Key strip (bottom):** buttons for keyboard keys a Mac lacks (F-keys with their editor meaning, INS, DEL, line editing, HOME, END, PG UP, PG DN, VIEW). Hover for a description.

### 12.3 Mac keyboard mapping

| Mac key                          | Display keyboard                                          |
| -------------------------------- | --------------------------------------------------------- |
| Letters, digits, punctuation     | The same characters                                       |
| Return / Enter                   | RETURN                                                    |
| Esc                              | ESC                                                       |
| Arrow keys                       | Cursor keys                                               |
| Tab                              | TAB (end of line)                                         |
| Delete (backspace)               | Cursor left, then DEL (deletes the character to the left) |
| Forward Delete (fn-Delete)       | DEL                                                       |
| Home / End / Page Up / Page Down | HOME / END / PG UP / PG DN                                |
| Help (Insert)                    | INS                                                       |
| F1–F12 (hold fn on most Macs)    | F1–F12                                                    |
| Numeric-pad `*`                  | Overview                                                  |
| Control-letter                   | The control code, e.g. Control-L = insert line            |

### 12.4 Quick start

1. Launch the app. The sign-on screen appears.
2. Click **Send Demo Pages**. The simulated remote computer rings the display, which answers (watch the lamps), loads four demo pages and starts the slideshow.
3. Click the screen, press **Esc** to enter the editor, and design a page.
4. Press **End**, **Page Down**, then type `05` and `08` to save it as page 5, shown for 8 seconds.
5. Press **End** to start the slideshow. On the keypad, try `*5#`, then `*0#`.

### 12.5 The simulated remote computer

The **Host** menu and the panel buttons play the part of the central computer and its modem:

| Command               | What it does                                                                  |
| --------------------- | ----------------------------------------------------------------------------- |
| Send Demo Pages       | Rings the display and sends four built-in pages                               |
| Call & Send Pages…    | Rings the display and sends `.bpage` files you choose                         |
| Send Pages (line up)… | Raises carrier without ringing (a permanently connected line) and sends pages |
| Ring                  | Rings the line without connecting                                             |
| Hang Up               | Cancels whatever the host is doing                                            |
| Export Received…      | Saves pages the display has sent (with menu `S` or `D`) as `.bpage` files     |

The host answers automatically when the display wants to send (menu `S` or `D`). **Machine ▸ Export Stored Pages…** saves every page in the display's memory as `.bpage` files, ready to send back later.

The display only listens for calls during the slideshow and the idle sign-on screen. It ignores them in the editor and in keypad mode.

**`.bpage` files** are 487 bytes: `BPAG`, version byte `1`, page number, time in seconds, then the 480 page bytes (12 × 40, raw Teletext codes).

### 12.6 Memory file

The battery-backed RAM is saved as `BarcoEmu.nvram`, next to the app in the `build` folder, every 10 seconds and on quit. **Machine ▸ Erase Battery-Backed RAM…** simulates a flat battery.

### 12.7 Headless runner

`build/barco-headless` runs the machine without a window, driven by a script. It's useful for automation and debugging:

```sh
build/barco-headless "wait 2; key ESC; type HELLO; key END; key PGDN; type 0105; screen; png hello.png"
```

Commands: `wait`, `type`, `key`, `pad`, `screen`, `editor`, `dir`, `page`, `send`, `call`, `demo`, `ring`, `png`, `status`. The comment at the top of `Sources/Headless/main.swift` documents them.

### 12.8 Known limitations

- The real keyboard's key caps are unknown. The key names are taken from the firmware's own prompts and from the codes it reacts to.
- The modem speed, and the exact purpose of PB4 and F12, are inferred.
- SAA5050 details such as the flash rate and character rounding are modelled on the real chip but are not cycle-exact. The character shapes come from the Bedstead font, which is a faithful recreation, not the original ROM.
- The picture's position on the screen is approximate, as it would be on a real monitor.

## 13. Credits

- Firmware: Barco electronic nv (1980s), dumped from the original 2732 EPROM.
- Character shapes: [Bedstead](https://bjh21.me.uk/bedstead/) by Ben Harris, CC0, included in `third_party/bedstead`.
- Emulator and reconstruction: 2026.
