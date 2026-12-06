# Builds everything with the Xcode toolchain's swiftc. All output stays in build/.

BUILD      := build
APP        := $(BUILD)/BarcoEmu.app
SWIFTC     := xcrun swiftc
SWIFTFLAGS := -swift-version 5 -O -module-cache-path $(BUILD)/ModuleCache -target arm64-apple-macos13.0
CORE       := $(wildcard Sources/Core/*.swift)
APPSRC     := $(wildcard Sources/App/*.swift)
ROM        := roms/barco_BPAD.bin

.PHONY: all app headless test clean font run icon

all: app headless

app: $(APP)

headless: $(BUILD)/barco-headless

$(BUILD):
	mkdir -p $(BUILD)/ModuleCache

$(BUILD)/barco-headless: $(CORE) Sources/Headless/main.swift | $(BUILD)
	$(SWIFTC) $(SWIFTFLAGS) $(CORE) Sources/Headless/main.swift -o $@

$(BUILD)/barco-tests: $(CORE) Tests/main.swift | $(BUILD)
	$(SWIFTC) $(SWIFTFLAGS) $(CORE) Tests/main.swift -o $@

$(APP): $(CORE) $(APPSRC) $(ROM) Resources/Info.plist Resources/AppIcon.icns docs/MANUAL.md | $(BUILD)
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	$(SWIFTC) $(SWIFTFLAGS) $(CORE) $(APPSRC) -o $(APP)/Contents/MacOS/BarcoEmu
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/
	cp $(ROM) $(APP)/Contents/Resources/barco_BPAD.bin
	cp docs/MANUAL.md $(APP)/Contents/Resources/MANUAL.md
	codesign --force --sign - $(APP) >/dev/null 2>&1 || true

test: $(BUILD)/barco-tests
	$(BUILD)/barco-tests $(ROM)

run: app
	open $(APP)

# Regenerate the SAA5050 font table from the Bedstead subtree.
font:
	python3 -I tools/gen_font.py third_party/bedstead/bedstead.c Sources/Core/SAA5050Font.swift

# Regenerate the app icon (output is committed).
icon: | $(BUILD)
	$(SWIFTC) $(SWIFTFLAGS) tools/make_icon.swift -o $(BUILD)/make_icon
	rm -rf $(BUILD)/AppIcon.iconset
	$(BUILD)/make_icon $(BUILD)/AppIcon.iconset
	iconutil -c icns $(BUILD)/AppIcon.iconset -o Resources/AppIcon.icns

clean:
	rm -rf $(BUILD)
