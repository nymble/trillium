# Instructions for Claude (and other coding agents)

Start with [docs/STATUS.md](docs/STATUS.md) (current status, TestFlight builds, open decisions, gaps) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (architecture). [docs/CHARTER.md](docs/CHARTER.md) is the product charter (iPhone-first usable instrument; read it before changing app screens) and [docs/ux-step-through.md](docs/ux-step-through.md) the ordered UI plan. [docs/README.md](docs/README.md) indexes every document. [docs/CLAUDE_HANDOFF.md](docs/CLAUDE_HANDOFF.md) is an older 0.6.0 checkpoint with build/test commands, hardware evidence, flashing rules and an App Store checklist.

Naming: the app is **Trillium**; **Trill** is the Bela sensor (and the firmware, USB device, protocol, crates, `TrillKit` and the repo keep that name).

Hard rules:
- No firmware flashing, publishing, tags, releases, merges, App Store Connect submissions or Apple account changes without the user's explicit approval for that specific step.
- Never force-push or rewrite pushed history.
- Keep GPL-3.0-or-later + commercial licensing; no incompatible or ambiguous third-party code.
- No credentials, team IDs, device serials or firmware backups in the repository.
- Say exactly what was tested on hardware versus only in CI or simulation.

Before committing: `make ci` (Rust + firmware), `make apple-test` (TrillKit), and `make protocol-vectors` if the protocol changed.

## Brand
Anything visual (icons, UI colors, web, release notes, social) follows `brand/BRAND.md`.
Use files in `brand/` and tokens in `brand/tokens/`; never hand-type hex values or redraw the mark.
