<p align="center">
  <img src="Resources/AppIcon.png" alt="Ducky Mac Mapper App Icon" width="128" height="128" />
</p>

<h1 align="center">Ducky Mac Mapper (<code>DuckyKeyboardMod</code>)</h1>

<p align="center">
  Native Swift macOS menu bar utility that automatically detects <strong>Ducky One</strong> keyboards on <strong>USB</strong> and applies a scoped <strong>PC → Mac</strong> HID key mapping — leaving Apple Magic Keyboards and built-in MacBook keyboards untouched.
</p>

<p align="center">
  <a href="https://neuroccm.github.io/DuckyKeyboardMod/"><strong>Live Project Page</strong></a> ·
  <a href="https://github.com/neuroccm/DuckyKeyboardMod/releases/latest"><strong>Download DMG</strong></a>
</p>

<p align="center">
  <img src="Resources/AboutGraphic.png" alt="Ducky Mac Mapper Hero Graphic" width="760" />
</p>

## Features

- **Real-time USB Detection (Zero Permissions Required):** Watches macOS `IOHIDEventService` arrival/removal via IOKit `IONotificationPort` and recovers automatically after sleep/wake (`NSWorkspace.didWakeNotification`). Requires no Input Monitoring or Accessibility permissions.
- **Per-Device Scoped HID Mapping:** Uses macOS's native `UserKeyMapping` (`hidutil`, Apple Technical Note TN2450) scoped to the detected Ducky keyboard's exact `VendorID`, `ProductID`, `LocationID`, and `USB` transport. Works in password prompts, Spotlight, Terminal, and all apps with zero latency.
- **Native Menu Bar Status Indicator:**
  - `⌨ ⌘` (filled): Ducky One USB detected and Mac-mapped
  - `⌨ PC`: Ducky One USB detected, mapping paused
  - `⌨`: Waiting for Ducky One USB keyboard
- **Customizable PC → Mac Mapping Rules:**
  - Swap **Left Alt ↔ Left ⌘ Command (Win)** (default: ON)
  - Swap **Right Alt ↔ Right ⌘ Command (Win)** (default: ON)
  - **`Fn + PgUp` / `Fn + PgDn` → Volume Up / Volume Down** on the currently selected macOS audio output with native HUD & key repeat (default: ON)
  - **`Fn + Del` → Mission Control** (all windows zoomed out across all displays — uses HID fallback out of the box and upgrades seamlessly to native `Mission Control.app` launch with Accessibility enabled; default: ON)
  - Map **Print Screen / Scroll Lock / Pause → F13 / F14 / F15** (default: ON)
  - Remap **Menu (App) key** → Right ⌘ Command, Right ⌥ Option, or Unchanged (default: Right ⌘)
  - Optional **Caps Lock** → ⎋ Escape or ⌃ Left Control
  - Optional **ISO `§ / ±` ↔ `` ` / ~ ``** swap
  - Optional **Match any Ducky USB keyboard** (expands matching beyond Ducky One series)
- **Clean Lifecycle:** Optional **Launch at Login** (`SMAppService.mainApp`), a native **About** window with custom hero artwork and build info, bespoke macOS squircle app icon, auto-incrementing build numbers, and automatic restoration to default PC layout on app quit.

## Build & Run

### Build `.app` bundle (Release, auto-increments build number)

Every invocation of `scripts/build-app.sh` automatically increments `Resources/build-number.txt` and updates `CFBundleVersion` in `Info.plist`.

```bash
./scripts/build-app.sh
open build/DuckyKeyboardMod.app
```

### Build `.dmg` Installer

```bash
# Build into build/DuckyKeyboardMod.dmg
./scripts/build-dmg.sh

# Build and copy directly to ~/Desktop/DuckyKeyboardMod.dmg
./scripts/build-dmg.sh --desktop
```

### Install to `/Applications` and Launch

```bash
./scripts/install-app.sh
```

### Run Unit Tests

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

## Architecture

- `Sources/DuckyCore/` — Pure Swift core library:
  - `HIDKeyCodes.swift`: Apple HID Usage Page `0x07` key codes, mapping rules, and `UserDefaults`-persisted settings.
  - `HIDKeyboardDevice.swift`: NDJSON service parser, multi-interface physical keyboard deduplication (6KRO + NKRO), and `DuckyDeviceMatcher` (USB transport + Ducky One product names & known USB VID/PID fallbacks).
  - `HIDUtilBackend.swift`: Native `/usr/bin/hidutil` runner for listing keyboards and scoping `UserKeyMapping` per physical USB device.
  - `USBDeviceWatcher.swift`: IOKit `IONotificationPort` hot-plug watcher with debouncing and sleep/wake handling.
  - `KeyboardMapperController.swift`: `@MainActor` state machine coordinating detection, auto-mapping, verification, and cleanup.
- `Sources/DuckyKeyboardMod/` — Native SwiftUI + AppKit menu bar app (`LSUIElement = true`).
- `Tests/DuckyCoreTests/` — Swift Testing suite covering matching, NDJSON parsing, rule generation, controller lifecycle, and read-only live macOS HID enumeration.
