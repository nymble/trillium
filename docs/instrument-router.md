# Instrument router, local voice and phone sensors

Additive features in the Apple app. Existing screens, configurations and the
board's own MIDI behave as before; with the default routes the app sends exactly
what it sent before the router existed.

> **Status:** experimental. TrillKit parts are unit-tested; not yet tried on a
> physical iPhone, iPad or Mac with a board.

> **Direction (2026-12-12):** the router stays the engine behind a simpler "Play on" choice on each phone instrument (this iPhone by default; USB or MIDI apps; Bluetooth; Network MIDI, which is planned and not built). Phone sensors become one source among the phone instruments, and the experimental screen is to be folded into the Motion instrument. See [CHARTER.md](CHARTER.md#7-output-internal-audio-by-default-midi-optional) and [ux-step-through.md](ux-step-through.md) steps 3 and 5.

## Router (Settings › Output)

| Source | What it is |
|---|---|
| Board gestures | MIDI the board plays itself on its instrument port (the source the MIDI monitor follows), over USB or Bluetooth |
| App-generated MIDI | Notes from the instrument view, while App-generated MIDI is on |
| Phone sensors | The experimental Phone sensors screen, only while it is open |

| Destination | What it is |
|---|---|
| Trillium Instrument | The app's virtual MIDI source and its direct sends (as before). Needs App-generated MIDI on, which creates it |
| This device | A struck-bell instrument played by the app itself |
| Remote devices | T-Base, ZPOD. Shown as "Coming later"; routes are kept but deliver nothing |

Every source × destination pair is one route: on or off, and either **Pass
everything** or keep one channel (or all) and some message types (notes,
controllers, program, pitch bend, pressure). Notes always end: a note-off goes
wherever its note-on went even after a route changes, switching a route off ends
its sounding notes there, and All Sound Off / All Notes Off pass on every route
that keeps the channel. System messages (0xF0 and up) are never routed.

**Default:** app-generated MIDI → Trillium Instrument, pass everything; phone
sensors → This device; nothing else. The board's MIDI is not forwarded anywhere
by default (music apps that listen to the board directly get it unchanged, as
before). Unit tests check that the default delivers the instrument runner's
bytes unchanged and in order (`InstrumentRouterTests`, `RoutedOutputTests`).

Saved on the device (`instrumentRouter.v1`); a damaged value falls back to the default.

Code: `TrillKit/InstrumentRouter.swift`, `RoutedOutput.swift`; app
`AppModel+Output.swift`, `OutputView.swift`.

## Local voice ("This device")

`TrillKit/BellVoice.swift`: eight partials with bell-like ratios. One note at a
time, like the board's Bell (mode 4): a new note chokes the sounding one within
4 ms and starts at once, so a strike never waits for a fade. Velocity sets level
and brightness; a note-off damps the ring (Bell's note length is 600 ms); All
Notes Off chokes it. The render path does not allocate or wait for a lock.

- **iPhone and iPad:** played by the app's existing audio engine (the silent
  keep-alive engine used for App-generated MIDI) with the `audio` background mode
  already declared. With the voice off that engine renders exactly the silence it
  always did, at volume 0. With it on, the mixer goes to full volume and the app
  asks for 5 ms audio buffers. The session stays mixable with other apps.
- **Mac:** a small engine of its own on the default output (`LocalVoicePlayer`).
- It runs only while a route to it can deliver: board → This device on; or
  app-generated → This device with App-generated MIDI on; or phone sensors →
  This device with the Phone sensors screen open.

Output latency has not been measured yet (expected one or two audio buffers).

## Phone sensors (experimental, iPhone and iPad)

Settings › Experimental › Phone sensors. Core Motion device motion at 100 Hz, read
only while the screen is open and the app is in front; the screen stays on while
it is open. No microphone, camera, ARKit or background motion, and no permission
prompt (Core Motion device motion needs none; no new Info.plist keys).

| Input | Plays |
|---|---|
| Roll (phone flat, tilt left/right) | Picks one of five notes, major pentatonic from the Key (C D E G A from C4); 14° zones with 3° hold bands, as Bell |
| Shake or tap the phone | Strikes the selected note. Threshold 0.6 g by default (user acceleration, gravity removed), velocity from the peak (curve 0.6, minimum 20, 127 at threshold + 2 g), one note at a time, 600 ms note length, 120 ms minimum between strikes |
| Pitch and roll | CC1 and CC74 (0–127, 64 level, ±60°), on change, at most 60 per second each. Can be switched off |
| Touch pad | Left to right picks the note, higher is louder; lifting the finger ends the note |

Code: `TrillKit/PhoneMotion.swift` (tested with synthetic traces), app
`PhoneSensorsView.swift`.
