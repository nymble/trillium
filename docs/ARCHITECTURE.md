<!-- Copyright (C) 2026 Paul Lambert -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial -->
# Architecture

Product direction (iPhone-first instruments, Phone or Device, full-screen instruments, built-in audio by default) is in the [charter](CHARTER.md); sections 1 to 8 below describe what is built today, and section 9 describes the target architecture for the charter and where it differs. Overview of how Trillium fits together: the board firmware, the Rust crates, the Apple app and
its Swift package **TrillKit**, the instrument router, the bell voice, phone sensors, the app
targets, and CI and TestFlight. Current state (builds, decisions, gaps) is in [STATUS.md](STATUS.md);
the full list of documents is in the [documentation index](README.md).

## 1. The system in one picture

```text
 XIAO nRF52840 Sense (T0)                     Apple device running the Trillium app
 ┌──────────────────────────┐   USB-MIDI     ┌──────────────────────────────────────────┐
 │ IMU (LSM6DS3TR-C)        │ ─────────────► │ CoreMIDI                                 │
 │ optional Trill Flex      │   BLE-MIDI     │   │                                      │
 │ instrument-events engine │ ─ ─ ─ ─ ─ ─ ─► │   ▼                                      │
 │ port 1: instrument MIDI  │                │ Instrument router (TrillKit)             │
 │ port 2: config SysEx +   │ ◄────────────► │   sources: board gestures,               │
 │         telemetry        │                │            app-generated MIDI,           │
 └──────────────────────────┘                │            phone sensors                 │
                                             │   destinations:                          │
 Phone sensors (Core Motion) ──────────────► │     "Trillium Instrument" ──► other apps │
 App-generated MIDI (instrument view, Bell) ►│     "This device" ──► bell voice (audio) │
                                             │     "Remote devices" (stub: T-Base, ZPOD)│
                                             └──────────────────────────────────────────┘
```

MIDI is the only live link between devices. Audio played by the app ("This device") is local to
that phone, tablet or Mac.

## 2. Firmware (XIAO nRF52840 Sense)

| Path | Role |
|---|---|
| `firmware/xiao-sense` | Embassy firmware (own `Cargo.lock`, target `thumbv7em-none-eabihf`). Tasks: IMU, Trill, USB, battery, microphone test, optional BLE |
| `crates/instrument-events` | Sensor to MIDI engine: modes (tilt notes, theremin, touch, tap percussion, **Bell** mode 4), controllers, gestures, priority queue |
| `crates/motion-synth` | Gyro calibration, orientation filter, tap and strike detection; optional on-board debug synth |
| `crates/lsm6ds3trc` | IMU driver |
| `crates/trill-driver` | Bela Trill I²C driver |
| `crates/trill-config` | SysEx configuration protocol v1 (settings, actions, telemetry); vectors in `protocol/` shared with Swift |
| `crates/trill-usb` | USB descriptors: USB-MIDI plus CDC diagnostics (and a PCM test stream) |
| `crates/trill-board` | Battery voltage curve and presence, Bluetooth settings record in flash |
| `crates/ble-midi` | BLE-MIDI timestamp framing |
| `crates/status-led` | RGB status LED indications |

- **Port 1** (cable 0): instrument MIDI. **Port 2** (cable 1): configuration SysEx and telemetry.
- Two application images: the default USB-MIDI firmware and the `ble-midi` build, which enables
  the S140 SoftDevice **already in flash** (never written). The bootloader and SoftDevice are
  never erased or changed; only application-only UF2 images are used.
- Details: [firmware-xiao-sense.md](firmware-xiao-sense.md), [usb-midi.md](usb-midi.md),
  [ble-midi.md](ble-midi.md), [midi-mapping.md](midi-mapping.md), [config-protocol.md](config-protocol.md).

## 3. TrillKit (Swift package)

`apple/TrillKit` is shared by the macOS and iOS apps (macOS 13+, iOS/iPadOS 16+), Apple
frameworks only. Main parts:

| Area | Files |
|---|---|
| Protocol and sessions | `ConfigProtocol.swift`, `ConfigSession.swift`, `UMP.swift`, `Telemetry.swift`, `DeviceStatus.swift` |
| MIDI | `MIDIClient.swift` (CoreMIDI adapter), `AppMIDISource.swift` (the "Trillium Instrument" virtual source), `AppMIDIRouting.swift`, `Monitor.swift` |
| Instruments | `InstrumentRunner.swift`, `Handpan.swift`, `Bell.swift`, `ImpulseEngine.swift` |
| Router and local voice | `InstrumentRouter.swift`, `RoutedOutput.swift`, `BellVoice.swift`, `VoiceSlot.swift`, `PhoneMotion.swift`, `BackgroundKeepAlive.swift` |
| Presets and firmware | `Presets.swift`, `BuiltInPresets.swift`, `UF2.swift`, `FirmwareInstall.swift`, `SHA256.swift` |

## 4. Instrument router

Design: [instrument-router.md](instrument-router.md) and the
[routing design Page](https://cursor.com/canvas/store-9ae9841c-6c82-4d2a-9c4b-21d9f8ac94e0/4830536d-3cef-4a41-921c-337a60fd73a4).

- **Sources:** board gestures (the board's own instrument MIDI, USB or Bluetooth), app-generated
  MIDI (instrument view and Bell), phone sensors (experimental screen).
- **Destinations:** "Trillium Instrument" (the app's virtual MIDI source and direct sends),
  "This device" (the bell voice), "Remote devices" (T-Base, ZPOD; a stub that delivers nothing).
- Each source × destination pair is a route: on or off, pass everything or keep a channel and
  message types. Notes always end: a note-off follows its note-on, and turning a route off ends
  its sounding notes. System messages are never routed.
- **Default routes** reproduce the output from before the router existed (checked by
  `InstrumentRouterTests` and `RoutedOutputTests`).
- UI: Settings › Output (`AppModel+Output.swift`, `OutputView.swift`). Saved as `instrumentRouter.v1`.

## 5. Bell voice ("This device")

Design: [instrument-router.md](instrument-router.md#local-voice-this-device) and the
[bell design Page](https://cursor.com/canvas/store-9ae9841c-6c82-4d2a-9c4b-21d9f8ac94e0/f157c450-6692-4190-b68c-53a3e827c5bf).

- `TrillKit/BellVoice.swift`: eight partials with bell-like ratios, monophonic with choke like
  firmware Bell mode 4 (a new note chokes the sounding one within 4 ms), velocity sets level and
  brightness. No allocation or lock waits in the render path.
- iPhone and iPad: the existing silent keep-alive audio engine; with the voice on it plays at
  full mixer volume with 5 ms buffers, mixable with other apps.
- Mac: `LocalVoicePlayer` on the default output.
- Separate from the **board's** Bell (firmware mode 4) and its Bell screen in the app
  (`BellView.swift`, `AppModel+Bell.swift`), which follow what the board plays.

## 6. Phone sensors (experimental)

Settings › Experimental › Phone sensors (iPhone and iPad), [instrument-router.md](instrument-router.md#phone-sensors-experimental-iphone-and-ipad).

- Core Motion device motion at 100 Hz, read only while the screen is open and in front; no new
  Info.plist keys and no permission prompt.
- Roll picks one of five pentatonic notes; shake or tap strikes it; pitch and roll send CC1 and
  CC74; a touch pad picks note and loudness.
- Code: `TrillKit/PhoneMotion.swift` (tested with synthetic traces), `PhoneSensorsView.swift`.

## 7. App targets

`apple/project.yml` (XcodeGen; the `.xcodeproj` is generated, not committed) defines:

| Target | Platform | Notes |
|---|---|---|
| `TrillKit` | macOS, iOS | Swift package above |
| `TrilliumMac` | macOS 13+ | Sandboxed; firmware install to the UF2 drive |
| `TrilliumIOS` | iOS/iPadOS 16+ | Declares the `audio` background mode so it can create its MIDI source and keep sending in the background |
| `TrilliumIOSUITests` | iOS | UI tests |

Bundle ID `net.nymbus.trillium` for all targets (App Store Connect record "Trillium Sense",
Apple ID 6836153137). Shared SwiftUI screens are in `apple/App/Shared` (Home, Sensors, Monitor,
Mapping, Presets, Instrument view, Bell, Output, Phone sensors, Firmware, Settings, About).
The app carries the firmware it can install ([apple/Firmware/README.md](../apple/Firmware/README.md)).
Details: [apple-app.md](apple-app.md).

## 8. CI and TestFlight

| Workflow | Trigger | What |
|---|---|---|
| `ci.yml` "CI" | push to `main`, pull requests, manual | fmt, clippy, Rust tests, thumbv7em check, protocol vectors, tool tests; firmware link and UF2 check; unsigned macOS and iOS apps and TrillKit tests (macOS 15); test kit; cross-builds (aarch64 musl, armv7 musl) |
| `testflight.yml` "TestFlight upload (opt-in)" | manual dispatch from any branch | Archives TrilliumIOS and/or TrilliumMac on `xcode-27` (Xcode 27.2, iOS 27 SDK) with cloud-managed signing; `upload` uploads with altool; `build_number` sets the Apple build number (0.8.0 rN = build N). Never submits for review |
| `ios-dev-ipa.yml` | manual | Development IPA (opt-in) |
| `release.yml` | tags `v*.*.*` | Release artifacts and a draft release |

App Store Connect side branch (not on `main`): **`ci/asc-testflight-status`** holds
`.github/workflows/asc-testflight-status.yml` and `tools/asc_testflight_status.py`. It runs only
on pushes to that branch and reports TestFlight state (processing, groups, beta review). With
`FIX: "1"` it can add a build to "Trillium internal" and the external group "Trillium", set What
to Test, and submit for **TestFlight beta review**. It never submits for App Store review. It is
kept read-only (`FIX: "0"`) except while a change is needed. `ci/asc-url-update` holds a one-off
workflow for the privacy, support and marketing URLs.

TestFlight groups: internal "Trillium internal" (has access to all builds) and external
"Trillium". External builds need Beta App Review; a second submission while one is in review
returns 422 `ANOTHER_BUILD_IN_REVIEW`.

## 9. Target architecture for the charter (not built)

Direction: [CHARTER.md](CHARTER.md). Ordered plan with files: [ux-step-through.md](ux-step-through.md). Everything in this section is **design**; sections 1 to 8 are what exists.

### 9.1 Sensor sources

The iPhone becomes a sensor source beside the board, with one event vocabulary:

```text
 iPhone: Core Motion (orientation, rotation rate, user acceleration) + multi-touch (id, x, y, phase, force)
 Board : USB/BLE telemetry and port 1 gestures (existing: TrillKit Telemetry, ImpulseEngine)
            │
            ▼
   SensorEvent  (orientation | rotation | acceleration | strike(velocity) | touch(id,x,y,phase,force) | position)
            │
            ▼
   PhoneInstrument  (basic: direct mapping;  generative: events steer a music graph)
            │  MIDI bytes (+ visual state, haptic cue)
            ▼
   Instrument router (existing)  ──►  "This iPhone" built-in synth (default)
                                  ──►  USB / MIDI apps  (virtual source, direct sends)
                                  ──►  Bluetooth LE MIDI
                                  ──►  Network MIDI (RTP-MIDI)  [new destination]
```

- Today's pure logic stays pure and Linux-testable: `PhoneMotion.swift` (mapping), `Handpan.swift` (scales), `InstrumentRouter.swift`. New logic (`PhoneInstrument` protocol, `PhoneHandpan`, `HandpanVoice`, the catalogue) goes in TrillKit for the same reason.
- The Core Motion reader (`PhoneSensorsEngine`, now inside `PhoneSensorsView.swift`) moves to its own file and publishes `SensorEvent`s; it still reads only while an instrument is on screen and the app is in front, with no permission prompt.
- The board path is unchanged: it can feed the same instruments as another sensor source.

### 9.2 Phone instruments

`PhoneInstrument` (TrillKit protocol): takes sensor events, returns MIDI bytes and a small visual state. A catalogue (`PhoneInstrumentCatalog`) lists them with name, summary and kind (basic or generative). The SwiftUI host (`InstrumentHost`) presents any instrument full screen, runs the sensor source and haptics, and ends all notes on close. First instruments: **Handpan** (touch plus sensors), **Motion** (today's Phone sensors), **Bell**.

### 9.3 Audio

The built-in synth stays inside the existing audio engine host (`SilentAudioKeepAlive` on iOS, `LocalVoicePlayer` on macOS, through `VoiceSlot`). `VoiceSlot` generalises from `BellVoice` to a local-voice protocol so a **polyphonic** handpan voice can be installed; real-time rules are unchanged (no allocation or lock waits in render). Voices to be added are a design choice already listed in [STATUS.md](STATUS.md) (Swift voices versus a Rust bridge).

### 9.4 Output

`RouteDestination` gains `network` (Network MIDI through `MIDINetworkSession`). A thin "Play on" picker per instrument builds a `RouterConfig` through the existing `AppModel+Output.swift`; the full router table stays in Settings › Output. Default stays "This iPhone"; default routes for existing sources do not change.

### 9.5 App shell

`ContentView` chooses the shell by a persisted entry choice: **Phone** (instrument list, then full-screen instruments; a reduced tab bar) or **Device** (today's Home, Presets, Sensors and Settings, reworded around instruments and configurations). The launch screen (`LaunchView`, `ScopeTrace`) replaces the 1.2 s splash; the Light trails curve (`RoseCurve`, r = cos 3θ) is the root of the animated trace.

### 9.6 What does not change

Firmware, the SysEx configuration protocol, the board's USB-MIDI behaviour, the bootloader and SoftDevice safety rules, signing and the TestFlight workflow.

