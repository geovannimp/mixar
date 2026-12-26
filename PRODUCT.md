# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

DJs at every level — bedroom practice through club and mobile live performance — who want professional mixing tools without vendor lock-in, subscription paywalls, or hardware gatekeeping. Secondary audience: developers who fork, extend, or embed the open-source Rust audio engine.

## Product Purpose

Mixar is open-source DJ software: two or four decks, a mixer, a track library, and performance tools (hot cues, loops, pads, stems, sampler, Beat FX, beat sync) on a low-latency Rust audio engine. Success means reliable live mixing, a complete booth workflow, and a codebase contributors can inspect and extend. The product is under active development: early builds are published as pre-releases, and there is no stable release yet.

## Positioning

A modular Rust audio engine with runtime-selectable backends (CPAL/PipeWire on Linux, null for tests), a headless producer-thread + lock-free ring-buffer architecture, and a Flutter desktop host — shipped as GPL-3.0 software with no features hidden behind a paywall. Cross-platform (desktop and mobile) is a first-class product goal, not a port of a desktop-only app.

## Operating Context

- **Primary dev platform:** Linux x86_64; desktop UI via Flutter (`apps/gui-flutter`), engine in Rust (`crates/`).
- **Typical session:** Load tracks from folder collections, analyze BPM/key offline, perform with two or four decks, mixer (gain/EQ/filter/crossfader/cue), hot cues, loops, and MIDI controllers.
- **Library storage:** `{applicationSupport}/library.db` (app id `top.mixar.app`).
- **Set history:** Session logging to XSPF under app support; external tools (e.g. OBS) can watch active session files.
- **Marketing site:** Static Astro site at `apps/website` — landing page, user guides, developer docs and the privacy page; not the mixing product itself.
- **First run:** a short setup asks for language, theme and accent, controllers to trust (when one is found), a music folder or library to import, and whether to share anonymous data. Setup can be skipped at any point. Sharing is off unless the user turns it on.

## Capabilities and Constraints

**Shipped or in progress (confirmed in repo):**

- Two or four decks: overview + scrolling waveforms, beat grid, play/pause, seek, tempo
- Mixer: gain, 3-band EQ, filter, volume, crossfader, cue/PFL, VU meters
- Hot cues, loops, performance pads (hot cue, roll, jump, sample, stems, keys, shift), beat sync
- Beat FX
- Stems: play NI Stems files, or generate them from a library track
- Library with folder collections, metadata, offline analysis (BPM, key, loudness, artwork)
- Import from Rekordbox and Mixxx; optional write-back of metadata tags and Serato markers to audio files, off by default
- Collection export to a CDJ USB drive (new; not yet tested on real players)
- Set history, with session files other tools can read
- MIDI controller mappings; the DDJ-400 mapping ships with the app, and users can make their own
- App telemetry is opt-in and anonymous; website analytics is cookieless and EU-hosted
- Default engine: 48 kHz, 512-frame buffers; latency tied to buffer size
- Engine/library/controller I/O via MessagePack buses; Flutter bridges via FRB transports

**Platform status:**

- **Linux:** primary development platform; pre-release AppImage
- **macOS, Windows:** pre-release builds, unsigned by default (macOS is not notarized; Windows SmartScreen warns)
- **iOS, Android:** on roadmap (not yet available)

**Explicit non-goals / deferred (MVP scope):**

- Recording/streaming
- ASIO — [#549](https://github.com/geovannimp/mixar/issues/549); WASAPI exclusive mode — [#550](https://github.com/geovannimp/mixar/issues/550)
- WASM browser mixing — [#59](https://github.com/geovannimp/mixar/issues/59)

**License:** GPL-3.0

**Terminology:** "Deck" = one loaded track's performance surface; "Collection" = folder or playlist in the library; engine hosts must not hold session locks while waiting on library I/O.

## Brand Commitments

- **Name:** Mixar
- **Repository:** https://github.com/geovannimp/mixar
- **Voice (marketing):** Direct, respectful of the DJ — professional tools without lock-in; "no paywall surprises"; software for how you mix today
- **Status:** say plainly that builds are pre-releases, next to every download, until a stable release ships
- **Open source:** GPL-3.0; contributions welcome at every skill level, including from people who don't write code
- **Privacy wording:** say why data is collected and that no personal information is. Check any such claim against what is really sent before publishing it

## Evidence on Hand

| Asset | Location |
|-------|----------|
| Product screenshot / hero | `docs/mixar-banner.png`, `apps/website/src/assets/mixar-banner.png` |
| Design system, app and website screens | `docs/design/design.pen` (rules in `DESIGN.md`) |
| Technical architecture | `docs/tech-spec.md` |
| Deck UI roadmap & data model | `docs/deck-spec.md` |
| Waveform & analyzer specs | `docs/dj-waveform-spec.md`, `docs/audio-analyzer-spec.md` |
| Set history docs | `apps/website/src/content/docs/developers/history/` |
| Sample audio | `samples/` |
| CI / build badge | GitHub Actions on `main` |

**Do not fabricate:** customer testimonials, download counts, benchmark claims, pricing tiers, licensing beyond GPL-3.0, or platform availability beyond what is shipped or explicitly on the roadmap.

## Product Principles

1. **No lock-in** — open source, inspectable code, MIDI for any controller, no paywalled "pro" features.
2. **Performance first** — low-latency engine, tight mixer feel; timing matters in live sets.
3. **Modular by design** — small Rust crates, pluggable backends and hosts; engine usable headless without the GUI.
4. **Cross-platform from the start** — one product shaped for every screen you mix on, not a desktop app awkwardly ported elsewhere.
5. **Honest shipping** — mark in-development status clearly; do not claim features or platforms that are not built yet.

## Accessibility & Inclusion

No product-specific standard established yet. Best-effort accessibility (semantic markup, keyboard focus, reduced-motion respect on web) until requirements are defined.
