<!-- Copyright (C) 2026 Paul Lambert -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial -->
# Trillium Sense UX step-through plan

Ordered plan to take the app from today's device-first screens to the phone-first instrument described in the [charter](CHARTER.md). Each step is small enough to review, build and try on a real iPhone on its own. Paths are relative to the repository root; line numbers are from `main` at 231d20c (2026-12-12) and will drift.

**How to use it:** do one step, build, try it on a device, write down what was and was not tested (simulation versus hardware), then move on. Nothing here changes firmware, the config protocol or the board's MIDI. No step is merged, tagged or released without explicit approval.

Guardrails that apply to every step: UI copy says "instrument" or "configuration", never "sound"; brand tokens only (`brand/BRAND.md`, `Color.Trillium`), the mark is not rotated or redrawn; no new Info.plist permission strings for motion; iOS 16 deployment target (`apple/project.yml`); the board path must keep working unchanged; a `--skip-splash` style launch flag must still let UI tests and screenshots reach any screen.

## Where the app is today (what the steps change)

| Area | Today | Where |
|---|---|---|
| Launch | `SplashView`: Light trails rose curves draw in 0.65 s, lockup fades in; auto-dismisses after 0.95 s plus 0.25 s fade (1.2 s total); tap skips | `apple/App/Shared/TrilliumApp.swift` lines 33 to 79 (`ContentView`), 86 to 124 (`SplashView`), 130 to 149 (`LightTrails`), 152 to 172 (`RoseCurve`) |
| Navigation | Four tabs: Home, Presets, Sensors, Settings (`AppTab`), all assume a board | `TrilliumApp.swift` `ContentView`; `AppModel.tab` in `AppModel.swift` line 135 |
| Home | "Connect your Trillium": cable instructions, Connect, firmware card, "Current sound" card | `apple/App/Shared/HomeView.swift` |
| Phone as instrument | Only Settings › Experimental › Phone sensors: a `Form` with five pentatonic notes picked by roll, shake or tap strikes, CC1/CC74 tilt, a 160 pt touch pad | `SettingsView.swift` lines 50 to 54; `PhoneSensorsView.swift`; logic in `apple/TrillKit/Sources/TrillKit/PhoneMotion.swift` |
| Phone sensor engine | `PhoneSensorsEngine` (Core Motion at 100 Hz, own queue, lock) lives inside the view file, iOS only | `PhoneSensorsView.swift` lines 20 to 101 |
| Handpan | Board instrument view: strikes from board telemetry, compass ring, scales, scrolling controls. Not touch-played; needs a connected board | `InstrumentView.swift`, `AppModel+Instrument.swift`, TrillKit `Handpan.swift` (scales: `HandpanScale.all`), `ImpulseEngine.swift`, `InstrumentRunner.swift` |
| Built-in audio | `BellVoice`: eight partials, **monophonic** with choke; hosted by `SilentAudioKeepAlive` on iOS (5 ms buffer), `LocalVoicePlayer` on macOS | `BellVoice.swift`, `VoiceSlot.swift`, `BackgroundKeepAlive.swift` |
| Output | Router with sources board, app-generated, phone sensors and destinations "Trillium Instrument", "This device", "Remote devices" (stub). Default: phone sensors to "This device" | `InstrumentRouter.swift`, `RoutedOutput.swift`, `AppModel+Output.swift`, `OutputView.swift` |
| Network MIDI, haptics | None (no `MIDINetworkSession`, no Core Haptics or feedback generators) | not in repo |
| Bluetooth MIDI | System panel only (`CABTMIDICentralViewController`) for pairing a board | `BluetoothMIDI.swift` |
| Copy | "Sound" still in UI strings: Home (`HomeView.swift` 40, 102, 126, 141, 150, 165), Presets (72, 191), Mapping (116, 165, 306, 388), Settings (39 "Sound & mapping", 181, 227), About (24), MotionOverview (70, 111) | the files listed |
| Tests / screenshots | TrillKit unit tests (Linux-testable logic); `apple/UITests/SimulatorScreenshots.swift`; launch flags `--skip-splash`, `--tab=…`, `--instrument-demo` | `apple/TrillKit/Tests`, `apple/UITests`, `apple/scripts/ipad_sim_shots.py` |

## Step 1. Launch screen and the Phone / Device choice

**Goal:** the first screen lasts, shows the flowing scope logo, and asks one question.

- **Today:** 1.2 s, static rose-curve draw-in, then straight to Home (`ContentView.task`, `Task.sleep` 950 ms).
- **Target:** charter section 3.
- **Changes:**
  - New `apple/App/Shared/LaunchView.swift`: the intro plus two large choices, **Phone** and **Device**, in the Stage style (`TrilliumPrimaryButtonStyle` for the main choice, `TrilliumSecondaryButtonStyle` for the other).
  - New `apple/App/Shared/ScopeTrace.swift`: a `TimelineView(.animation)` + `Canvas` drawing a flowing X/Y trace whose base curve is `RoseCurve` (r = cos 3θ). Phase-modulate two oscillators so the trace drifts and re-forms; layered glow like `LightTrails`. Cap at 30 fps on low-power mode. Reduce Motion: a still trace (reuse `LightTrails(progress: 1)`).
  - Move `SplashView`, `LightTrails`, `RoseCurve` out of `TrilliumApp.swift` into their own file so `ContentView` shrinks.
  - `AppModel`: add `entryChoice` (`.phone` / `.device` / nil) persisted in `UserDefaults`. First launch (nil): stay until chosen. Later: short intro (about 1.5 s), last choice pre-highlighted, one tap to continue, and a small "Switch" entry in Settings.
  - Keep `--skip-splash`; add `--entry=phone|device` to `applyLaunchOverrides()`.
- **Done when:** a fresh install shows the animation until Phone or Device is tapped; Reduce Motion works; VoiceOver reads two buttons; the logo mark is not rotated.
- **Test:** unit test for the persistence helper; Simulator screenshot (add to `SimulatorScreenshots.swift`); on-device check of animation smoothness and battery.
- **Size:** small to medium.

## Step 2. Phone home: the instrument list

**Goal:** choosing Phone shows a set of named instruments; choosing Device shows today's flow.

- **Today:** Presets tab lists board presets plus two entry cards (`BellEntryCard` in `BellView.swift` line 238, `InstrumentEntryCard` in `InstrumentView.swift` line 564); nothing lists phone instruments.
- **Changes:**
  - New TrillKit `PhoneInstrumentCatalog.swift`: a small value type (`id`, `name`, `summary`, `kind` basic or generative, `symbol`) and the built-in list: **Handpan**, **Motion** (today's Phone sensors behaviour), **Bell** (the five-note bell). Pure logic, tested on Linux.
  - New `apple/App/Shared/PhoneHomeView.swift`: a grid of large instrument cards (reuse `PresetCard` styling from `PresetsView.swift` and `Card` from `HomeView.swift`). One sentence per instrument. A small "Output: this iPhone" chip and a link back to the launch choice.
  - `ContentView` (`TrilliumApp.swift`): when `entryChoice == .phone`, show `PhoneHomeView` and a reduced tab bar (Instruments, Output, Settings). When `.device`, keep today's four tabs. `AppTab` gains `instruments`.
  - Rename the Device-path Home copy now (see Step 6 for the full list) so the two paths read consistently.
- **Done when:** Phone lands on the list with no cable or board; Device still reaches Home, Presets, Sensors, Settings unchanged.
- **Size:** medium.

## Step 3. Full-screen instrument host and the phone sensor source

**Goal:** an instrument takes the whole screen, shows feedback and gives haptics; the phone is a proper sensor source.

- **Today:** instruments are pushed inside a `NavigationStack` (`navigationDestination` in `PresetsView.swift` lines 97 to 99) with a title bar; `PhoneSensorsEngine` is tied to `PhoneSensorsView`.
- **Changes:**
  - Move `PhoneSensorsEngine` out of `PhoneSensorsView.swift` into `apple/App/Shared/PhoneSensorSource.swift` and widen it to publish a stream of events: orientation (pitch, roll), rotation rate, user acceleration, strikes (peak, velocity), and touches (id, x, y, phase, force). The existing `PhoneMotionInstrument` stays the pure mapping logic in TrillKit (`PhoneMotion.swift`), reused by the Motion instrument.
  - New TrillKit `PhoneInstrument` protocol: `handle(sensor event) -> [MIDI bytes]`, `visualState`, so instruments are testable without UI. Basic instruments implement mapping; generative ones will implement the same protocol later.
  - New `apple/App/Shared/InstrumentHost.swift`: `fullScreenCover` containing the instrument, status bar and home indicator hidden, `isIdleTimerDisabled` while open (as `PhoneSensorsView.begin()` does), one close gesture (long press or edge swipe) plus a small top "output" chip, begin/end on `scenePhase` (as today's `onChange(of: scenePhase)`).
  - New `apple/App/Shared/Haptics.swift`: `UIImpactFeedbackGenerator` (light, medium, rigid by velocity) with prepared generators; optional Core Haptics later. No-op on Mac and iPad without haptics. Setting to turn haptics off.
  - `AppModel`: `phoneSensorsVisible` (line 120) becomes `phoneInstrumentActive`, still driving `updateLocalVoice()`.
- **Done when:** Motion instrument opens full screen from the list, plays, closes cleanly with no hung notes; haptics fire on strikes on an iPhone.
- **Test:** TrillKit tests for the event mapping; device test for haptics and motion latency (not Simulator).
- **Size:** medium.

## Step 4. First phone instrument: Handpan

**Goal:** a clean, touch-played handpan with selectable scales, built-in audio, sensor expression.

- **Today:** handpan exists only for a board (`InstrumentView.swift`, compass ring, `InstrumentRunner`); scale data is reusable: `HandpanScale.all`, `toneFields(dingMIDI:)`, `title(dingMIDI:)` in TrillKit `Handpan.swift`; the only built-in voice is monophonic (`BellVoice`, one `Slot` choked by each new note).
- **Changes:**
  - New TrillKit `HandpanVoice.swift`: a polyphonic voice (8 to 12 simultaneous notes), handpan-like partials and decay, same real-time rules as `BellVoice` (no allocation or lock waits in render, fixed queue). Install through the existing `VoiceSlot` (generalise it from `BellVoice` to a small `LocalVoice` protocol) so `SilentAudioKeepAlive` and `LocalVoicePlayer` host it unchanged.
  - New TrillKit `PhoneHandpan.swift`: layout (ding in the centre, tone fields on a ring; second ring for 10 fields), hit-testing from normalised touch position to note, velocity from force or default, tilt to brightness (CC74) and register, impact on the body to strike the nearest or last field. Reuses `HandpanScale` and `SpelledNote`.
  - New `apple/App/Shared/PhoneHandpanView.swift`: Canvas disc with glow and expanding ripples per strike (size by velocity), scale name, a bottom sheet for scale and type (scale list, ding, 9 or 10 fields), multi-touch via a `UIViewRepresentable` touch surface (SwiftUI `DragGesture` is single touch).
  - Copy: "Handpan"; never "Hang".
- **Done when:** open, tap fields, hear polyphonic notes with no config; change scale; tilt changes brightness; ripples and haptics match strikes; "Play on" can switch to MIDI (Step 5).
- **Test:** TrillKit tests (hit-test, scale to notes, polyphony and note-off, voice render without allocation like `BellVoiceTests`); on-device latency check (target at or under 20 ms touch to audio; to be measured, not assumed).
- **Size:** large (voice plus view). Split in two reviews: voice and logic first, then the screen.

## Step 5. Output: built-in by default, USB, Bluetooth, Network

**Goal:** one simple "Play on" control, with Ethernet MIDI added.

- **Today:** `RouteDestination` has `appSource` ("Trillium Instrument"), `localVoice` ("This device") and `remote` (stub, never delivers) (`InstrumentRouter.swift` lines 44 to 62); the router table is complex (`OutputView.swift`); "Trillium Instrument" needs App-generated MIDI on (`AppModel+Instrument.swift`).
- **Changes:**
  - New TrillKit `NetworkMIDI.swift` + app glue: a `MIDINetworkSession` (Network MIDI / RTP-MIDI) destination, `RouteDestination.network`, with a session list and enable switch (iOS, macOS). Local network only; the app needs `NSLocalNetworkUsageDescription` and Bonjour entries in `apple/App/iOS/Info.plist` (new permission prompt; decide copy and timing, ask only when the player turns Network on).
  - Replace the remote stub or keep it for T-Base; no change to existing route defaults (existing `InstrumentRouterTests`, `RoutedOutputTests` must still pass).
  - New `apple/App/Shared/PlayOnPicker.swift`: four choices on the instrument chip, **This iPhone** (default, `localVoice`), **USB / MIDI apps** (`appSource` plus direct sends), **Bluetooth** (the pairing panel in `BluetoothMIDI.swift`), **Network** (new). "Also play on this iPhone" toggle for MIDI modes. Stored per instrument in `UserDefaults`; builds the `RouterConfig` through `AppModel+Output.swift`.
  - Settings › Output (`OutputView.swift`) stays as the advanced table; `PlayOnPicker` is a thin layer over it.
  - Notes-end rule stays: switching "Play on" ends sounding notes.
- **Done when:** Handpan plays on this iPhone by default; switching to USB shows notes in a Mac MIDI monitor; Network shows the iPhone as a session on a Mac.
- **Test:** router tests for the new destination; real-device checks for USB, BLE, Network (none done yet).
- **Size:** medium to large.

## Step 6. Device path polish, copy, retire Experimental, screenshots

**Goal:** the Device flow reads in the same language, and the old experiment is folded in.

- **Changes:**
  - Rename all UI "sound" strings to "instrument" or "configuration" (list in the table above). The `MappingView` title "Sound & mapping" (`SettingsView.swift` line 39, `MappingView.swift` line 306) becomes "Configuration".
  - Home (`HomeView.swift`): lead line "Play your Trillium board" in the Device path; "Current instrument" and "Change instrument" replace "Current sound" and "Change sound".
  - Remove Settings › Experimental › Phone sensors (`SettingsView.swift` 50 to 54, `SettingsPage.phoneSensors`) once the Motion instrument (Step 3) covers it; keep its settings type `PhoneMotionSettings` and key `phoneSensors.v1` so saved values carry over.
  - Update `apple/UITests/SimulatorScreenshots.swift` and `apple/scripts/ipad_sim_shots.py` with the launch, phone home and Handpan screens (`--entry=phone`, `--instrument=handpan`, synthetic touches).
  - Update `docs/apple-app.md`, `docs/instrument-router.md`, `STATUS.md`, `CHANGELOG.md` as each step lands.
- **Done when:** a search for "sound" in `apple/App` UI strings finds none except "sounding" in code names and comments; both paths work; screenshots regenerate.
- **Size:** small to medium.

## After step 6 (not planned in detail)

- **More basic instruments** (chimes, drone, theremin-like, percussion) using the same `PhoneInstrument` protocol.
- **Generative instruments:** sensors steer a music graph (density, mode, register); same output path. Ideas come from the [research track](CHARTER.md#10-research-track).
- **Groups:** several phones playing together over Network MIDI or a local session; needs a design before any code.
- **Device path in the same shell:** a connected board's gestures as another sensor source for the phone instruments (charter section 5).

## Open points for the product owner

1. **Name:** "Handpan" in UI and docs; confirm after the trademark check on "Hang".
2. **Instrument list for the first release:** Handpan, Motion, Bell (proposed). Anything to add or cut?
3. **Phone path default tab bar:** reduced (Instruments, Output, Settings) as proposed in Step 2, or no tab bar at all?
4. **Local network prompt** (Step 5): acceptable for a first TestFlight, or hold Network MIDI until later?
5. **Haptics:** on by default (proposed), with a Settings switch.
6. **Latency budget** for touch to audio on iPhone; to be measured in Step 4.
