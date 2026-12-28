<p align="center">
  <img src="docs/mixar-banner.png" alt="Mixar" width="100%">
</p>

# Mixar

[![Build](https://github.com/geovannimp/mixar/actions/workflows/build.yml/badge.svg)](https://github.com/geovannimp/mixar/actions/workflows/build.yml)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](https://github.com/geovannimp/mixar)

Open-source DJ software: dual decks, a mixer, and a library on a Rust audio engine.

Linux is the primary development platform. The app is under active development and is not a released product yet.

## Features

- Dual decks with overview + scrolling waveforms, beat grid, play/pause, seek, and tempo
- Mixer: gain, 3-band EQ, filter, volume, crossfader, cue/PFL, and VU meters
- Hot cues, loops, performance pads, sampler, and beat sync
- Library with folder collections, track metadata, and offline analysis (BPM, key, loudness, artwork)
- MIDI controller mappings
- CPAL audio backend (PipeWire on Linux when available); `null` exists only for headless tests

The desktop UI is **Flutter** (`apps/gui-flutter`), bridged to Rust via flutter_rust_bridge (`crates/host-flutter`).

## Quick start

**Prerequisites:** [mise](https://mise.jdx.dev) (recommended), Rust stable with rustfmt/clippy, Flutter (pinned in `mise.toml`), and a working sound device. On Linux, install ALSA/PipeWire headers (`pkg-config`, `libasound2-dev`, `libpipewire-0.3-dev`, `clang` on Debian/Ubuntu) plus Flutter Linux desktop deps (GTK, etc.). Key lock uses the pure-Rust [`timestretch`](https://crates.io/crates/timestretch) engine.

```bash
git clone https://github.com/geovannimp/mixar.git
cd mixar
mise install
npm install
npm run app:linux
```

Sample tracks live in `samples/`. Headless tests can use `backend = "null"` so they do not need an audio device.

**Design changes (optional):** install [OP Studio](https://github.com/ZSeven-W/op-studio) manually from its install section or [releases](https://github.com/ZSeven-W/op-studio/releases) (we use 0.11.0), open `docs/design/design.op`, and point coding agents at its MCP server at `http://127.0.0.1:3100/mcp`.

Rust builds go through [kache](https://github.com/kunobi-ninja/kache) (`rustc-wrapper` in `.cargo/config.toml`, installed by `mise install`) so compiler artifacts are reused across target directories. `kache` must be on `PATH`, which means a mise-**activated** shell (`mise activate`) or `mise exec -- <cmd>`; mise's shims alone are not enough because `rustc` runs from the Cargo registry directory, outside this repo. Build without it with `RUSTC_WRAPPER='' cargo build`.

`mise install` runs `kache-setup` automatically (a no-op on Windows): it creates kache's compiler-name shims in `$KACHE_SHIMS_DIR` (`~/.local/lib/kache/shims`, set in `mise.toml`) and, outside CI, raises the local cache budget. Re-run it with `mise run kache-setup`. Cargokit puts that directory on `PATH` only for the cargo build, so C/C++ compiled inside build scripts (Opus, SQLCipher, OpenSSL) is cached too; on the ambient `PATH` it would make Flutter's build hooks resolve `clang` to the shim. A GUI/IDE build that does not inherit mise's environment falls back to that same directory when the variable is absent. Plain `kache init` is still not used, because it edits developer-global Cargo config and installs services.

`mise install` also materializes the CPAL 0.18.2 backport from `crates/patches/cpal+0.18.2.patch` into `crates/target/patch/cpal-0.18.2`. Cargo resolves `[patch.crates-io]` before build scripts, so this must exist before any `cargo` or Flutter build. Re-run it with `mise run rust-patch`; `cargo clean` deletes `crates/target/patch`, so rerun it after cleaning. Without mise, install `patch-crate` (`cargo install patch-crate --locked`) and run `bash scripts/patch-crates.sh`.

## Development

`npm install` at the repo root installs [lefthook](https://lefthook.dev) and [moon](https://moonrepo.dev). Pre-commit runs format and lint on staged Rust (`.rs`) and Dart (`.dart`) files.

```bash
npm run lint            # moon run :lint
npm run format:check    # moon run :format-check
npm run tokens:build    # moon run style-generator:generate — colours from tokens/*.json
npm run tokens:check    # moon run style-generator:check — CI gate: types + no drift
npm run test            # moon run :test (includes Flutter analyze/test when affected)
npm run build           # moon run :build
npx moon ci --base main # mimic affected CI locally
```

Skip a hook job with `LEFTHOOK_EXCLUDE=lint,format`. Disable hooks with `LEFTHOOK=0`. Emergency only: `git commit --no-verify`.

CI (GitHub Actions) runs affected lint, format, build, tests (including Flutter analyze), and a cargo audit. A secondary Rust beta/nightly job runs when Rust paths change.

## Architecture

A producer thread runs DSP and writes interleaved stereo into a lock-free ring buffer. The backend audio callback only consumes that buffer — no allocations on the audio thread.

```text
Library / AudioSource
        │ load → PCM
        ▼
   Engine → decks + mixer (engine-dsp)
        │
        ▼
Producer thread ──► ring buffer ──► audio callback (CPAL / null)
```

Hosts talk to the engine and library over one typed event bus (`event-bus` + `bus-api`), not by calling `Engine` from the UI thread. Flutter opens a single `BusTransport` stream and keeps typed transports (`EngineTransport`, `LibraryTransport`, `ControllerTransport`) for commands.

```text
mixar/
├─ apps/gui-flutter/   # Flutter desktop UI
├─ crates/             # Cargo workspace (engine, backends, library, host-flutter, …)
└─ samples/            # Local demo audio
```

Default engine config is 48 kHz, 512-frame buffers. Backends are compiled in and chosen at runtime (`auto` / `cpal` / `null`).

To embed the engine without a GUI:

```rust
use engine_core::{AudioSource, Engine, EngineConfig, FileAudioSource};

let mut engine = Engine::new(EngineConfig::default())?;
engine.start()?;
engine.load_track(0, AudioSource::File(FileAudioSource::from_path("track.wav")))?;
engine.play(0)?;
```

## Documentation

- [User guide — Performance pads](https://mixar.top/docs/users/performance-pads) — hot cues, loop roll, beat jump, sampler, stems, keyboard, key shift
- [Technical spec](docs/tech-spec.md) — runtime contracts, threading, library model
- [Deck spec](docs/deck-spec.md) — deck UI, mixer, pads, data model
- [Set history](https://mixar.top/docs/developers/history) — session logging, XSPF storage, export, OBS live output
- [Developer guide](DEVELOPER.md) — crate map, logging, codecs, backends, CI/performance notes
- [Waveforms](docs/dj-waveform-spec.md) and [analyzer](docs/audio-analyzer-spec.md)

For external tools (e.g. OBS text sources), watch the active session file under `{appSupport}/history/*.xspf` — see [Live output & export](https://mixar.top/docs/developers/history/live-and-export#live-output-obs).

## Cutting a release

**Manual (Actions UI):** run workflow **Create release tag**, choose **patch** / **minor** / **major**. It runs [`dart pub bump`](https://dart.dev/tools/pub/cmd/pub-bump) in `apps/gui-flutter`, commits with `RELEASE_TOKEN`, and pushes an annotated `v*` tag. That tag push starts **Release** once (use *dry_run* to preview, or *skip_tag* to bump without tagging/packaging).

Requires repository secret **`RELEASE_TOKEN`**: a PAT for a repo admin with `contents: write`. On personal repos GitHub Actions cannot be added to the ruleset bypass list, so the PAT owner (or **Repository role: Admin**) must be on **Main Protect → Bypass list → Always allow**, or the push will still fail required-PR / signed-commit rules.

**CLI:**

```bash
# bump pubspec first, then:
git tag -a v0.1.0 -m "Release v0.1.0" && git push origin v0.1.0
```

Either path: **Release** checks out the tag (already containing the bumped pubspec) and builds Linux AppImage, macOS DMG, and Windows EXE via [fastforge](https://pub.dev/packages/fastforge), then opens a **draft** GitHub Release. Review assets/notes on the draft, then publish.

App version is set once at tag creation (`dart pub bump` + commit). Artifacts ship unsigned by default. Optional macOS signing secrets (`MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PASSWORD`, `KEYCHAIN_PASSWORD`, optional `MACOS_SIGNING_IDENTITY`) import a keychain when set; notarization is not wired yet. Windows secrets (`WINDOWS_CERTIFICATE`, `WINDOWS_CERTIFICATE_PASSWORD`) only stage a PFX for a future Authenticode/Inno step — the EXE remains unsigned until that is implemented.

Local packaging smoke tests (matching host OS; install appimagetool / appdmg / Inno Setup as needed). Linux relies on `apps/gui-flutter/.appimageignore` so bundled `libasound`/`libpipewire` are not shipped (they break ALSA inside the AppImage):

```bash
npx moon run gui-flutter:package-linux
```

## Contributing

Open a pull request against `main`. Run `npm install` once so git hooks are installed, then keep `cargo fmt` / `cargo clippy` and Flutter analyze clean.

## License

[GPL-3.0](https://www.gnu.org/licenses/gpl-3.0.html)
