<!-- Copyright (C) 2026 Paul Lambert -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial -->
# Charter: a usable instrument, starting with the iPhone

This is the product charter for **Trillium** (the Apple app, App Store Connect record "Trillium Sense") and the boards that play with it. It records the product direction set on 2026-12-12. Where another document disagrees with this one, this one wins until the other is updated. How the code does (or will do) it is in [ARCHITECTURE.md](ARCHITECTURE.md); what is built today is in [STATUS.md](STATUS.md); the ordered plan for the app's screens is [ux-step-through.md](ux-step-through.md).

> **Status of this page:** direction, not a description of the current app. Sections 3 to 7 are the target. The current app is described in [apple-app.md](apple-app.md) and in section 9 below.

## 1. Mission

**Make a usable instrument from an iPhone, or from a USB or Bluetooth LE attached microcontroller board, that makes audio or MIDI.**

**Usable is the key.** The first minutes must be simple and attractive: someone who has never heard of MIDI should open the app, pick **Phone**, tap an instrument and be playing something that sounds good, with no setup, no cable, no permission prompt and no second app.

Every design decision below is judged against that. A feature that makes the first minutes harder belongs behind Settings.

## 2. Principles

1. **Play first, configure later.** The default path needs no choices beyond "Phone or Device" and "which instrument".
2. **The built-in synth is the default.** Instruments make audio inside the app out of the box, so the phone is an easy-to-use "toy" for interesting audio and music. Sending MIDI elsewhere is an option, never a requirement.
3. **The iPhone is a sensor.** Motion, orientation, taps, impacts, rotation, acceleration and touch are inputs, treated in the same way as a board's sensors. See section 5.
4. **Full-screen, visual, tactile.** A chosen instrument takes the whole screen and answers every event with visuals and, where the hardware allows, haptics.
5. **MIDI is the contract.** Instruments produce MIDI events (or, for generative instruments, an event graph that ends in MIDI). The same events drive the built-in synth, or go out over USB, Bluetooth LE or Ethernet. See section 7.
6. **Offline and private.** Nothing leaves the device; no account, no network service, no analytics (the app's existing stance; Ethernet MIDI is local-network only).
7. **Words.** UI copy says **instrument** or **configuration**, not "sound". Documents may say "built-in synth" or "internal audio" for the audio engine.
8. **Brand.** All visuals follow [brand/BRAND.md](../brand/BRAND.md): Stage palette, one petal always up, the Rhodonea mark is never rotated or redrawn.

## 3. First screen (launch experience)

- **It lasts longer than today's 1.2 s splash.** On first launch it stays until the person chooses; on later launches it plays a short intro and offers the same choice with the last choice pre-selected.
- **It shows the flowing Trillium logo.** An animated trace like an X/Y oscilloscope, with the three-lobed rose curve (r = cos 3θ, the "Light trails" curve the splash already draws) at its root: the trace flows, drifts and re-forms from that pattern. The Rhodonea **mark** itself is not rotated or redrawn; the animation is a separate trace that grows from the same curve. Reduce Motion shows a still trace.
- **It asks one question: Phone or Device.**
  - **Phone**: play with this iPhone alone. Leads to the phone instrument list (section 4).
  - **Device**: a Trillium board (T0 to F1) or another MCU attached by USB or Bluetooth LE. Leads to the connect-and-configure flow the app has today (Home, Presets, Sensors, Settings), reorganised around instruments and configurations.
- The choice is remembered and can be changed from Settings (and from a control on the instrument list).

## 4. Phone instruments

Choosing **Phone** shows a set of instruments, each with its own name, look and features. Choosing one **takes the full screen** (no tab bar, no navigation chrome, a single close gesture) and gives **visual and, where available, haptic feedback** for every event the system generates from the iPhone's sensors and touch.

Instruments fall on a spectrum:

| Kind | What it is | Examples (names are working names) |
|---|---|---|
| **Basic** | Maps phone motion, position, taps, impacts, rotation or acceleration, plus touch, directly to MIDI events | **Handpan** (first, below); the existing Phone sensors screen (roll picks a note, shake or tap strikes it) becomes a basic instrument |
| **Complex / generative** | Uses the inputs to steer the graph flow of music models (generators, sequencers, probabilistic or learned models) whose output is MIDI | Later; they use the same sensor and output model |

### First instrument: Handpan

(The working name was "Hang Pan". **"Hang" is a protected product name; the UI and docs say "Handpan" until a trademark check says otherwise. Not yet checked.**)

- **Clean look:** a dark, uncluttered disc of tone fields (dome and ding in the centre) that glow and ripple where touched. Nothing else on screen but a small scale name and a close control.
- **Selectable scales and types:** the scale list the app already carries ([instrument-view.md](instrument-view.md#handpan-scales): Kurd, Celtic Minor, Integral, Hijaz, Pygmy, Amara, Equinox, La Sirena), any ding, and a type choice (for example 9 or 10 tone fields).
- **Touch to play:** a tap on a field plays its note; velocity from touch position or contact area where the device reports it, otherwise a default; several fingers play several notes.
- **Phone sensors add expression:** impacts and taps on the phone body strike, tilt shapes brightness or ring, rotation can bend or shift register. Sensors enhance; touch alone always works.
- **Audio:** the built-in synth by default (a polyphonic handpan voice); the option to send MIDI instead of, or as well as, the built-in synth (section 7).
- **Feedback:** ripples and glow per strike, sized by velocity; a light haptic tap on each strike where the hardware has a haptic engine.

## 5. The iPhone as a sensor source

The iPhone is "a type of sensor", with a touch pad, in the same model as a board:

| Input | Source on iPhone | Used for |
|---|---|---|
| Orientation (pitch, roll, yaw) | Core Motion device motion | Note or zone selection, controllers, register |
| Rotation rate | Core Motion | Controllers, pitch bend, effects |
| Acceleration, taps on the body, impacts | Core Motion user acceleration (peak detection) | Strikes with velocity |
| Position / pose | Orientation and gravity; (later) other sensors | Zones, up/down, face-down mute |
| Touch | Multi-touch with position, and force or contact size where available | Notes, velocity, glides |

Rules: motion is read only while an instrument is on screen and the app is in front; Core Motion device motion needs no permission prompt (the app adds no new Info.plist usage keys for it); touch always works when motion does not (iPad, Simulator, access refused). A board connected by USB or Bluetooth is a second sensor source that can be used with, or instead of, the phone ("Device" path); the board's gestures and the phone's can drive the same instrument.

## 6. Spectrum of behaviour

1. **Direct mapping (basic).** Sensor event, then MIDI event, immediately (strike, note, controller). Predictable, low latency; the Handpan and the motion instrument.
2. **Generative (complex).** Sensor events change parameters of a generative graph (density, register, mode, chord, tempo, or which model branch runs); the graph, not the gesture, creates the notes. Same output model.

Both kinds are *instruments* in one list. Whether an instrument is basic or generative is invisible to the player.

## 7. Output: internal audio by default, MIDI optional

MIDI events from an instrument are processed **internally** by the built-in synth (default), **or** sent to:

- **USB** (the iPhone or iPad as a MIDI source on a USB-C cable to a Mac or synth);
- **Bluetooth LE** (BLE-MIDI);
- **Ethernet / local network** (Network MIDI, i.e. RTP-MIDI, over Wi-Fi or an Ethernet adapter).

The player picks one simple setting ("Play on: this iPhone / USB / Bluetooth / Network") from the instrument screen; the full routing table stays in Settings › Output ([instrument-router.md](instrument-router.md)). The default is "this iPhone". Notes always end (no hung notes after changing output).

## 8. Out of scope for now

- Cloud, accounts, or any internet requirement.
- Learned or LLM models running on the phone (a research track, not a promise; see section 10).
- Android.
- Anything that changes the board's firmware safety rules (the bootloader and SoftDevice are never touched; application-only images only).

## 9. Where the app is today (2026-12-12)

The installed app is **device-first**: a splash of at most 1.2 s, then four tabs (Home, Presets, Sensors, Settings) that assume a connected board. The phone can play only through **Settings › Experimental › Phone sensors**, a forms screen with a five-note bell voice. The only handpan is the **board** instrument view (strikes from the board's telemetry), not a phone instrument. The router has no Ethernet destination. Details and the file-by-file gap are in [ux-step-through.md](ux-step-through.md).

## 10. Research track

Two research papers sit alongside the app work, in this repository:

1. [Motion and Touch Musical Instruments on Mobile Phones: A Survey of Paradigms, Algorithms, and Ensemble Systems](research/phone-instruments-survey.md) (Paper 1): a review of academic (NIME and related) and commercial phone instruments that use motion and touch to play music. It sorts them into nine single-player paradigms and five multi-player topologies, describes the sensing, mapping and synthesis algorithms of each, and ends with design requirements for Trillium Sense and a bibliography.
2. [Playable Intelligence: AI in Motion-and-Touch Instruments and Multi-Human/AI Ensembles](research/playable-intelligence-ai.md) (Paper 2): where AI fits the most interesting scenarios from Paper 1: how to make better instruments, which problems AI solves and where it makes them worse, and how to make viable multi-human plus AI music.

Both are research for review, not a product commitment. Their findings may add or reorder instruments in [ux-step-through.md](ux-step-through.md).

## 11. Terminology

| Use | Not |
|---|---|
| instrument, configuration, preset | sound, patch (in UI) |
| Phone, Device | Local, Remote (in the launch choice) |
| Handpan | Hang, Hang Drum |
| built-in synth, internal audio (docs) | "sound engine" in UI |
| Trillium (the app), Trill (the sensor, firmware, USB device, crates, repo) | |
