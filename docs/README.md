<!-- Copyright (C) 2026 Paul Lambert -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial -->
# Documentation index

Start here. Four pages give a new agent or contributor the whole picture:

| Read first | What it is |
|---|---|
| [CHARTER.md](CHARTER.md) | **Charter:** the product direction. A usable iPhone-first instrument (Phone or Device), full-screen instruments, Handpan first, built-in audio by default, MIDI over USB, Bluetooth or Ethernet |
| [STATUS.md](STATUS.md) | **Current status:** what is merged, TestFlight builds r12 and r13, open decisions, known gaps, App Store carry-overs, kept branches and the checkpoint tag |
| [ARCHITECTURE.md](ARCHITECTURE.md) | **Architecture:** firmware, Rust crates, TrillKit, the instrument router, the bell voice, phone sensors, the app targets, CI and TestFlight |
| [../CHANGELOG.md](../CHANGELOG.md) | Every change, newest first (Unreleased on top) |

Agent rules are in [../AGENTS.md](../AGENTS.md) and [../CLAUDE.md](../CLAUDE.md). `CLAUDE_HANDOFF.md` below is an older 0.6.0 checkpoint; use [STATUS.md](STATUS.md) for today's state.

## Design docs (Pages)

Visual design Pages kept outside the repository (they need access to the store):

| Page | Link |
|---|---|
| Routing design | https://cursor.com/canvas/store-9ae9841c-6c82-4d2a-9c4b-21d9f8ac94e0/4830536d-3cef-4a41-921c-337a60fd73a4 |
| Bell design | https://cursor.com/canvas/store-9ae9841c-6c82-4d2a-9c4b-21d9f8ac94e0/f157c450-6692-4190-b68c-53a3e827c5bf |
| Audit | https://cursor.com/canvas/store-9ae9841c-6c82-4d2a-9c4b-21d9f8ac94e0/740417a9-a3e3-4724-ae5b-70c8ec880bc2 |

The repository design for the same area is [instrument-router.md](instrument-router.md).

## Apple app and routing

| Document | What it covers |
|---|---|
| [instrument-router.md](instrument-router.md) | Instrument router (Settings › Output): sources, destinations, per-route filters; the local bell voice ("This device"); the experimental phone sensors screen |
| [ux-step-through.md](ux-step-through.md) | **Trillium Sense UX step-through plan:** six ordered steps from today's screens to the charter, with the Swift files each step touches |
| [apple-app.md](apple-app.md) | **Trillium**, the companion app for Mac, iPhone and iPad: screens, TrillKit, build, run, signing, TestFlight archive |
| [instrument-view.md](instrument-view.md) | Instrument view prototype (handpan): strikes in 8 directions, scales, App-generated MIDI, Reconnect MIDI and direct sends |
| [test-kit.md](test-kit.md) | Trill test kit: Mac app, iOS Simulator app and matching firmware from one commit |

## Firmware, protocol and mapping

| Document | What it covers |
|---|---|
| [firmware-xiao-sense.md](firmware-xiao-sense.md) | XIAO nRF52840 Sense firmware: build, safe application-only UF2 loading with backup, diagnostics, bring-up |
| [usb-midi.md](usb-midi.md) | What the board presents over USB-MIDI, setup, acceptance procedure, latency targets |
| [ble-midi.md](ble-midi.md) | MIDI over Bluetooth LE build option (uses the SoftDevice already in flash; never writes it) |
| [battery.md](battery.md) | Battery detection and level |
| [config-protocol.md](config-protocol.md) | SysEx configuration protocol v1 on USB-MIDI port 2, shared test vectors |
| [midi-mapping.md](midi-mapping.md) | Sensor events to MIDI: modes, controllers, priorities, reconnect and panic |
| [motion-synth.md](motion-synth.md) | Motion-to-music engine and the optional on-board debug synth |
| [protocol.md](protocol.md) | Bela Trill I²C protocol notes |

## Hardware designs

| Document | What it covers |
|---|---|
| [hardware/trillium-zero.md](hardware/trillium-zero.md) | Trillium Zero (T0): one XIAO nRF52840 Sense on USB-C |
| [../hardware/README.md](../hardware/README.md) | Model lineup T0, T1, T2, F1 (hardware designs: CERN-OHL-S-2.0 OR LicenseRef-Commercial) |
| [../hardware/t2/README.md](../hardware/t2/README.md) | T2 build guide |
| [../hardware/f1/README.md](../hardware/f1/README.md) | F1 build guide (printed and wood variants) |
| [design-xiao-nrf52840.md](design-xiao-nrf52840.md) | Trill Flex to XIAO nRF52840 wiring notes (superseded for wiring by `hardware/`) |
| [design-raspberry-pi.md](design-raspberry-pi.md) | Trill Flex to Raspberry Pi wiring notes |

## Build and release

| Document | What it covers |
|---|---|
| [build.md](build.md) | Host checks and cross-compiling |
| [releasing.md](releasing.md) | Release workflow, artifacts, checksums |

## Roadmap, status and research

| Document | What it covers |
|---|---|
| [roadmap.md](roadmap.md) | Roadmap and design status per component, model lineup, planned UI terms |
| [current-design.md](current-design.md) | Historical design snapshot (2026-11-08) with later notes |
| [CLAUDE_HANDOFF.md](CLAUDE_HANDOFF.md) | Older agent handoff for 0.6.0 (2026-11-15): architecture table, hardware evidence, flashing rules, App Store checklist |
| [music-connectivity.md](music-connectivity.md) | USB-MIDI vs BLE-MIDI vs custom: research and plan |
| [omi-integration.md](omi-integration.md) | Omi DevKit firmware: evidence, reuse and licensing |
| [design-themes.md](design-themes.md) | Design note: themes, alternate accents, dark venues (not implemented) |
| [research/motion-mapping.md](research/motion-mapping.md) | Research report: mapping inertial sensors to musical action |
| [research/microphone.md](research/microphone.md) | Onboard PDM microphone: constraints and a test path |
| [research/xiao-mcu-midi-comparison.md](research/xiao-mcu-midi-comparison.md) | XIAO MCU comparison for multi-mode MIDI controllers |
| [research/phone-instruments-survey.md](research/phone-instruments-survey.md) | Research paper 1: motion and touch musical instruments on mobile phones, single- and multi-player, with bibliography (see the [charter](CHARTER.md#10-research-track)) |
| [research/playable-intelligence-ai.md](research/playable-intelligence-ai.md) | Research paper 2: AI in motion-and-touch instruments and multi-human/AI ensembles, building on paper 1 |

## Brand

| Document | What it covers |
|---|---|
| [../brand/BRAND.md](../brand/BRAND.md) | Trillium brand guide (Stage palette, marks, icons) |
| [../brand/README.md](../brand/README.md) | Brand kit contents |
| [../brand/AGENTS.md](../brand/AGENTS.md) | Brand rules for agents |
