# BarcoEmu

A macOS emulator for a 1980s **Barco Teletext advertising display controller**, reconstructed from its 2732 EPROM (labelled "BPAD C4C"). The app shows the display's monitor in a window, alongside an emulated page keypad, editing keyboard and a simulated remote computer that dials the display and loads pages.

![The emulator showing a demo page in the slideshow](docs/screenshot.png)

- **Operating manual:** [docs/MANUAL.md](docs/MANUAL.md). It covers the original system, worked out from the firmware, and how to use the emulator.

## Build

Requires macOS 13+ and Xcode (uses `xcrun swiftc`; there's no Xcode project). Everything builds into `build/`.

```sh
make          # build/BarcoEmu.app and build/barco-headless
make run      # build and open the app
make test     # CPU tests + end-to-end tests against the real ROM
```

## What's emulated

- **MC6802 CPU** (`CPU6800.swift`)  
  Full documented 6800 instruction set with cycle counts, running at
  750 kHz (inferred).

- **MC6845 CRTC + SAA5050** (`Peripherals.swift`, `TeletextRenderer.swift`)  
  Both of the firmware's video modes, double height, mosaics,
  hold/separated graphics, flash, cursor and character rounding.

- **MC6821 PIA** (`Peripherals.swift`, `Inputs.swift`)  
  Keypad scanning, bit-banged 300-baud keyboard on PA4/CA2, 50 Hz vsync
  on CA1, ring detect on CB1, RAM banking and line relay on port B.

- **MC6850 ACIA + modem** (`HostLink.swift`)  
  The firmware's page protocol (`STX page time EOT FF` + 480 ESC-escaped
  characters), auto-answer, uploads and downloads.

- **32 KB battery-backed RAM** (`Machine.swift`)  
  Two banked 16 KB halves, saved to `build/BarcoEmu.nvram`.

## Layout

```
Sources/Core      emulator core (no UI)
Sources/App       AppKit app: screen, control panel, menus
Sources/Headless  scriptable command-line runner
Tests             test runner (make test)
roms              the firmware image
docs              operating manual
tools             font and icon generators
third_party/bedstead   SAA5050 glyphs (git subtree, CC0)
```

`Sources/Core/SAA5050Font.swift` is generated from the Bedstead subtree by `make font`.

## Credits and licences

- Firmware © Barco electronic nv, included here for preservation and study.
- [Bedstead](https://bjh21.me.uk/bedstead/) by Ben Harris (CC0), subtree from `github.com/glxxyz/bedstead`.
