<!-- Copyright (C) 2026 Paul Lambert -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial -->
# Current status

Written 2026-12-07 (PT), after the cleanup of branches and pull requests. Re-check anything
that can change with `git log`, `gh pr list` and `gh run list`. Architecture:
[ARCHITECTURE.md](ARCHITECTURE.md). Product direction: [CHARTER.md](CHARTER.md). All documents: [index](README.md).

## 1. Checkpoint

| Item | Value |
|---|---|
| Repository | `github.com/nymble/trillium`, default branch `main` |
| Checkpoint tag | `checkpoint-2026-12-07` (annotated), on `main` after this status page landed. The same tag is on `nymble/trillium-base` `main`. No GitHub Release was made |
| Version | 0.8.0 (workspace, firmware and app `MARKETING_VERSION`). TestFlight builds are named **0.8.0 rN**, where N is the Apple build number |
| Last merged pull request | #41 "Instrument router, local bell voice and experimental phone sensors", merge commit `82f1cf6` (2026-12-07, 1:08 PM PT) |

## 2. TestFlight builds

| Build | Source | iOS | macOS |
|---|---|---|---|
| 0.8.0 r12 | `feature/router-local-bell-sensors` (now merged as #41) | In "Trillium internal" and external "Trillium" | In "Trillium internal" and external "Trillium" (ASC status run of 2026-12-06, 1:57 PM PT) |
| 0.8.0 r13 | `main` at `82f1cf6` (same tree as r12; #41 merged) | "Trillium internal"; external "Trillium": in beta testing | "Trillium internal"; external "Trillium": waiting for beta review |

Both r13 builds were uploaded from `main` (`82f1cf6`) by the TestFlight upload workflow with
`build_number` 13 (run 47920188601) and are processed (VALID). The App Store Connect status route
(`ci/asc-testflight-status`, run 47923582348) set What to Test, added both to the external group
"Trillium" and submitted both for TestFlight beta review (201, WAITING_FOR_REVIEW). Both are in
"Trillium internal", which has access to all builds. After that run the route was set back to
read-only. The iOS upload reported the known warning 90725 (SDK version; due before April 2027).

## 3. What is merged on main

- **PR #41** instrument router, local bell voice and experimental phone sensors (Settings ›
  Output, Settings › Experimental › Phone sensors). Additive; default routes unchanged.
- **PR #40** Bell: one playable instrument (firmware mode 4).
- **PR #39** licence cleanup: copyright Paul Lambert, `GPL-3.0-or-later OR LicenseRef-Commercial`.
- **PR #38** instrument view: MIDI counters, test note, TestFlight `build_number` input.
- **PR #37** Reconnect MIDI and opt-in direct sends; **PR #36** iOS background MIDI; **PR #35**
  CoreMIDI source fix on iPhone and iPad.
- Earlier: instrument view prototype (#30), release 0.8.0 (#31), Xcode 26 TestFlight archives (#33),
  brand kit (#27), BLE controls and battery (#26), BLE-MIDI build option (#25).

## 3a. Product direction (2026-12-12)

The product is now **iPhone-first**: a usable instrument from the phone alone, or from a USB or Bluetooth LE board, simple and attractive from the first minute. See [CHARTER.md](CHARTER.md). The app today is still device-first (four tabs that assume a board; the phone plays only through Settings › Experimental › Phone sensors). The ordered plan to close that gap is [ux-step-through.md](ux-step-through.md): (1) launch screen and Phone / Device choice, (2) phone instrument list, (3) full-screen instrument host and phone sensor source, (4) Handpan, (5) output (built-in audio default; USB, Bluetooth, Network MIDI), (6) device-path copy, retiring Experimental, screenshots. **None of it is implemented yet; docs only.**

## 4. Open decisions

1. **Mute the board's own notes** when the app plays them: needs a firmware setting.
2. **T-Base link:** Bluetooth first, then network MIDI.
3. **Voices:** a Rust bridge versus Swift voices (the bell voice is Swift on AVAudioEngine today).
4. **Phone sensors:** background use versus screen-on only (screen-on only today).
5. **Charter questions** (see the end of [ux-step-through.md](ux-step-through.md)): Handpan naming and trademark check, first instrument list, phone tab bar, the local network prompt for Network MIDI, haptics default, touch-to-audio latency budget.
6. **Research track:** the phone-instrument review ([research/phone-instruments-survey.md](research/phone-instruments-survey.md)) and the AI-and-instruments paper ([research/playable-intelligence-ai.md](research/playable-intelligence-ai.md)) are now in the repository and linked from the [charter](CHARTER.md#10-research-track); both are for review.

## 5. Known gaps

- The router, bell voice and phone sensors have **not been tried on a real device** yet.
- **Bell voice latency is unmeasured** (expected one or two audio buffers).
- **"Remote devices" is a stub** ("Coming later"); its routes are kept but deliver nothing.
- **Charter gaps (not built):** no Phone / Device first screen, no phone instrument list, no full-screen phone instrument, no touch-played Handpan on the phone, no polyphonic built-in voice (the bell voice is monophonic), no haptics, no Network MIDI destination. See [ux-step-through.md](ux-step-through.md).

## 6. App Store carry-overs

- **iOS 0.8.0 build 4:** App Review rejection under guideline 2.1 (Information Needed). A screen
  recording is needed. macOS build 4 is still waiting for review.
- **ITMS-90725:** must be resolved before April 2027.

## 7. Branches kept on purpose

| Repository | Branch | Why it is kept |
|---|---|---|
| trillium | `ci/asc-testflight-status` | The App Store Connect / TestFlight status and beta-review route (push-only workflow). Kept read-only except while a change is needed |
| trillium | `ci/asc-url-update` | One-off workflow to set the privacy, support and marketing URLs in App Store Connect |
| trillium | `feat/appstore-screenshots` | App Store / TestFlight screenshot capture tooling, not on `main` (its PR #32 was closed during cleanup) |
| trillium | `site/trillium-stage` | Trillium web pages restyle, not on `main` (its PR #29 was closed during cleanup). Site copy needs an outline first; IT deploys the site |
| zpod | `test8` | The living ZPOD line; trillium-base pins its ZPOD crates to it |
| zpod | `spoken-app` | Spoken-word player on top of `test8`, not merged |

All other development branches were deleted after they were confirmed merged (or already
contained in `test8`). Their tip commits are listed below so they can be restored.

### Deleted branches (2026-12-07 cleanup)

To restore one: `git push origin <tip SHA>:refs/heads/<branch>`. GitHub keeps the commits of closed and merged pull requests at `refs/pull/<n>/head`.

| Repository | Branch | Tip SHA | Note |
|---|---|---|---|
| trillium | `feat/instrument-view` | `bc7f2f551c6ab335fd0f03eaf2d002c48649f4c1` | already merged |
| trillium | `feature/app-ux-fw-0.5` | `21add018f2fce9368da09d0c366120bc8865c45d` | already merged |
| trillium | `fix/handpan-coremidi` | `741f8a75e5f85d583d07fc0114da5d35b34baca0` | already merged |
| trillium | `fix/ios-background-midi` | `078124fbdc0e5bf63a51b5a2b4c61e413d385897` | already merged |
| trillium | `fix/ios-bg-midi-2` | `a4cf4ddb3559373725e88143edec13595d0c2060` | already merged |
| trillium | `fix/midi-reconnect` | `5269b69741c3da9c7a4cf52c4009947475283689` | already merged |
| trillium | `fix/testflight-xcode26` | `17f6bb6e8b1c2b0bbd2c9980624e280f249a288a` | already merged |
| trillium | `instrument/one-playable` | `2b828d17e7e2508a7fbf9bbf1c6ae64967b85a3a` | already merged |
| trillium | `license/dual-copyright-cleanup` | `02ee8685251e1fdf97a897b051bbfcb0aeb288f7` | already merged |
| trillium | `release/v0.6.0` | `bcf4ed091c337f337e49211df6aa2bfae6ce7da0` | already merged |
| trillium | `release/0.8.0` | `7c4c83d154ed7ca8581c2f753302a33e53bb1a67` | already merged |
| trillium | `testflight/instrument-view` | `c74014f460e756f118f28e5f793b64a18d7b6783` | old TestFlight build branch; merge commit only |
| trillium | `testflight/r9-bell` | `b77c3df80ddf917013097e9c9fc47c7fd5eb8c89` | old r9 build branch; merge commit only |
| trillium | `testflight/r10-bell` | `d094e28eb6388b2b79a7075791784497de3ba084` | old r10 build branch; merge commits only |
| trillium | `legal/copyright-m-of-n` | `6d3bd9e062d6b3b51a72335bbb83f5fc5a7ab47c` | rejected change (PR #34 closed unmerged); still reachable at `refs/pull/34/head` |
| trillium | `feature/router-local-bell-sensors` | `38633e04c37d79ab17e08ead3a4f00e44b8a29d1` | merged as PR #41 |
| trillium-base | `deps/zpod-license-pin` | `55c4da81f0b12d30c31099cb4615918fc3b44b15` | already merged into main |
| trillium-base | `feature/console-polish` | `eaa2611050c54b260d06a79cae0e4586a4fe3a6f` | already merged into main |
| trillium-base | `feature/devices-phase1` | `f7e8813a535d9442e19c224731c91ea11bfe54b8` | already merged into main |
| trillium-base | `feature/usb-midi-t0` | `883cc9cb64eed52205f884d177d839138c770f4d` | already merged into main |
| trillium-base | `image/v0.3.0-beta.1` | `5b70ff7e0b4c405c96ec18f71a65ea13cf6a5a4f` | already merged into main |
| trillium-base | `license/dual-copyright-cleanup` | `97f37a5ea93c98048759988d5ae3b614bc3b2de0` | already merged into main |
| trillium-base | `work/signals-inputs` | `1bcddb2103eb5873b209cbfff62da3ef6789f0c4` | already merged into main |
| zpod | `buildroot` | `fcb5d77965e5af2032346ea46912cbc959ed44ee` | draft PR #23 closed; content already in `test8` |
| zpod | `docs-spoken-airplay` | `1ea98ed8e473c346764c723c3f8681502bd39252` | docs already in `spoken-app` |
| zpod | `license/dual-copyright-cleanup` | `ca03e5f133a6c3a70737d1ce8a7138604251f6cc` | already merged (PR #34 on main / PR #35 on test8) |
| zpod | `license/dual-copyright-cleanup-test8` | `44392f84a5fcbbc4eac5de84f940f9837ba3e484` | already merged (PR #34 on main / PR #35 on test8) |
| zpod | `m6-ui-tools` | `b67eaf27d5383cd5a7e4e1d20fb249e615cfc08d` | PR #33 closed; already in `test8` |
| zpod | `pipit-seq` | `525bc8470ca63a6453eb678acb27826185804b6e` | already contained in `test8` |
| zpod | `test7-r1` | `dad60e360576cddf5052e57bf7c713a77d88b392` | already contained in `test8` |
| zpod | `tidepool-app` | `970b1ec321c1c7b0992c86ad7dc83787a255a18b` | already contained in `test8` |


## 8. Rules that still apply

- No merge, tag, release, force-push or flash without explicit approval.
- Never erase or change the bootloader or SoftDevice. No 1200-baud reset. No full `CURRENT.UF2` writes.
- No external messages or external changes without approval.
- UI copy says "instrument" or "configuration", not "sound". The website CSP allows no inline scripts or styles.
