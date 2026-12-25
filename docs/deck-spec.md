# Tech Spec — DJ Deck (UI + Engine)

Reference: [`tech-spec.md`](tech-spec.md), [`dj-waveform-spec.md`](dj-waveform-spec.md), [`audio-analyzer-spec.md`](audio-analyzer-spec.md).

This document defines what a **professional DJ deck** should contain in Mixar: current state, information architecture, feature requirements, and engine/GUI boundaries. Unfinished work is tracked in GitHub issues.

---

## Table of Contents

- [1 — Summary](#1--summary)
- [3 — Current State (Mixar)](#3--current-state-mixar)
- [4 — Deck Information Architecture](#4--deck-information-architecture)
- [5 — Feature Specification](#5--feature-specification)
  - [5.1 Track metadata & status](#51-track-metadata--status)
  - [5.2 Waveforms & visual navigation](#52-waveforms--visual-navigation)
  - [5.3 Transport & playback controls](#53-transport--playback-controls)
  - [5.4 Tempo, pitch & sync](#54-tempo-pitch--sync)
  - [5.5 Controller pads](#55-controller-pads)
  - [5.6 Loops](#56-loops)
  - [5.7 Beat grid & quantize](#57-beat-grid--quantize)
  - [5.8 Mixer channel (per deck)](#58-mixer-channel-per-deck)
  - [5.9 Effects (FX)](#59-effects-fx)
- [5.10 Pad-mode follow-ups](#510-pad-mode-follow-ups)
  - [5.11 Jog / scratch / vinyl mode](#511-jog--scratch--vinyl-mode)
  - [5.12 Slip mode & advanced transport](#512-slip-mode--advanced-transport)
  - [5.13 Beat jump & navigation](#513-beat-jump--navigation)
  - [5.14 Library & load workflow](#514-library--load-workflow)
  - [5.15 Headphone cue / PFL](#515-headphone-cue--pfl)
  - [5.16 Hardware & MIDI](#516-hardware--midi)
- [6 — Data Model](#6--data-model)
- [7 — Engine vs GUI Responsibilities](#7--engine-vs-gui-responsibilities)
- [8 — API Surface](#8--api-surface)
- [9 — Engine Event System](#9--engine-event-system)
- [10 — Acceptance Criteria](#10--acceptance-criteria)
- [11 — References](#11--references)

---

## 1 — Summary

A DJ deck is a **performance surface** for one loaded track. It combines:

1. **Navigation** — waveforms, overview, beat grid, cues, loops.
2. **Playback control** — play/pause, cue, seek, jog/scratch.
3. **Tempo & harmony** — pitch fader, sync, key lock, key display/shift.
4. **Creative tools** — controller pads (default: hot cues), loops, FX, stems, sampler.
5. **Mixer integration** — volume, EQ, filter, cue/PFL, crossfader assignment.

Typical wide deck layout:

```text
┌──────────────────────────────────────────────────────────────┬──────────────┐
│ Cover │ Title / Artist                [crown Q S ST FX] [key] │ BPM          │
├──────────────────────────────────────────────────────────────┤ Pitch (muted)│
│ remaining time │ overview waveform │ total time              │ [Sync]       │
├──────────────────────────────────────────────────────────────┤ fader        │
│ tool rail │ performance surface (Pads / Loop / Grid / Jog)   │              │
│           │                                                  │ [range]      │
├───────────┴──────────────────────────────────────────────────┤              │
│ Cue / Play row (or round pair beside the tools)              │              │
└──────────────────────────────────────────────────────────────┴──────────────┘
```

A deck decides from its own size: wide from 480 px, narrow below; tall from 340 px, short below. A narrow deck swaps the vertical tempo rail for a horizontal tempo bar under the overview, the joined options pill for one options button that opens a menu, and shrinks the tool rail. The shared deck metrics drive the tool rail buttons (40/40/40/34, round with 18 px icons evenly spaced over the height) and the pad mode select height (36/32/32/28); the settings button (`settings2`) appears beside the select only for Sample, Keys and Shift, and the select takes the full width otherwise. The narrow options press target is 48 px on every narrow layout, including the 44 px short row (the press region spans the full 48 px from the title-row top into the overview while the 28 px pill stays centred), and wide fixed controls fit-scale down so the title keeps its 56 px floor. Decks B and D mirror the tempo rail/bar, tool rail and round transport to the opposite side; title row and overview never mirror.

§3 is the factual **current-state** snapshot (implemented / partial / not). Feature sections below are **product requirements**, not a second status board — unfinished work is tracked in GitHub issues.

---

## 3 — Current State (Mixar)

**Authority:** GitHub issues track unfinished work. This section is a factual snapshot only — do not maintain a parallel roadmap here.

### GUI (`gui-flutter`)

| Area | Status | Notes / tracking |
|------|--------|------------------|
| Deck panel | Partial | Load, play/pause, metadata, transport, pads, sync, sampler, slip, key lock; layout polish → [#310](https://github.com/geovannimp/mixar/issues/310) |
| Waveforms | Partial | Dual-lane scroll + overview, beat grid, cue/loop overlays, wheel zoom 2–120 s; richer zoom UI → [#210](https://github.com/geovannimp/mixar/issues/210) |
| Mixer strip | Implemented | Volume, 3-band EQ, filter, gain trim, crossfader, cue/PFL, VU |
| Jog / scratch | Implemented | Engine jog + GUI platter ([#43](https://github.com/geovannimp/mixar/issues/43)) |
| Engine start | Implemented | Auto-start on Decks via FRB `EngineTransport.start` |
| State sync | Partial | FRB `EngineTransport.subscribeEvents` → Riverpod; MIDI host → [#49](https://github.com/geovannimp/mixar/issues/49) |
| Library UI | Implemented | FRB `LibraryTransport` for tracks / artwork / waveform peaks |
| FX slots UI | Not implemented | [#40](https://github.com/geovannimp/mixar/issues/40), [#250](https://github.com/geovannimp/mixar/issues/250) |
| Stems pad mode | Implemented | Offline HTDemucs, opt-in live separation fallback for uncached tracks (offline stems prioritized), pad mute/isolate, stem EQ routed from the mixer knobs by the deck header **ST** toggle ([#46](https://github.com/geovannimp/mixar/issues/46), [#568](https://github.com/geovannimp/mixar/issues/568), [#567](https://github.com/geovannimp/mixar/issues/567)) |
| Memory cues | Not implemented | [#44](https://github.com/geovannimp/mixar/issues/44) |
| Slicer pad mode | Not implemented | [#60](https://github.com/geovannimp/mixar/issues/60) |
| Intelligent cues | Not implemented | [#62](https://github.com/geovannimp/mixar/issues/62) |
| 4-deck layout | Implemented | Select two/four decks in Settings; A/C and B/D stacks, distinct deck colors, grouped mixer channels, and crossfader endpoint assignment menus |

### Engine / DSP (`engine-dsp`, `engine-core`)

| Capability | Status |
|------------|--------|
| Play / pause / stop | Yes |
| Volume / EQ / filter / gain trim | Yes |
| Playback speed (`set_speed`) | Yes (GUI pitch control) |
| Seek | Yes (waveform / scrub) |
| Hot cues / loops / quantize | Yes |
| Sync / master deck | Yes |
| Sampler pads / banks | Yes |
| Key lock (`SetKeyLock`) | Yes |
| Slip mode | Yes |
| Jog / scratch | Yes |
| FX insert chain | No → [#250](https://github.com/geovannimp/mixar/issues/250) |
| Stems | Yes → four-stem mix, HTDemucs or SCNet offline cache, opt-in live CPU separation fallback for uncached tracks (pre-EQ; offline stems prioritized), non-blocking attach, pad mute/isolate, per-stem EQ behind `SetStemEqEnabled` (routing keys off `stems_audible`: attached buffers always are, live stems only while the producer's coverage covers the playhead, so starved live separation leaves the knobs on the channel EQ; the producer buffers up to 12 s ahead — or half the ring window, whichever is smaller — because the model runs at ~0.9–1.0x realtime) ([#46](https://github.com/geovannimp/mixar/issues/46), [#567](https://github.com/geovannimp/mixar/issues/567)) |

### Library metadata

Analysis + DB fields (`title`, `artist`, `bpm`, `key`, `duration_ms`, beat grid, loudness, artwork) feed deck status via host-enriched bus payloads and `LibraryTransport`.

### Runtime playback time (deck status / `EngineEvt`)

| Field | Source | Meaning |
|-------|--------|---------|
| `position_ms` / `positionMs` | High-rate `Event::DeckPosition` on the shared bus (FRB → Dart sealed event) | Current playhead (elapsed) |
| `duration_ms` / `durationMs` | Loaded track metadata on deck snapshot | Total track length |

`remaining_ms` is derived in the UI as `duration_ms - position_ms` when both are set.

## 4 — Deck Information Architecture

Each deck exposes a single **`DeckState`** snapshot to the UI (poll or event stream) and accepts **`DeckCommand`** mutations.

```text
DeckState
├── identity: deck_id (0..N-1)
├── loaded: Option<LoadedTrackView>
│   ├── track_id, path, title, artist, album, artwork_ref
│   ├── bpm, key, duration_ms
│   └── analysis: beat_grid_ref, cue_points[], loops[]
├── transport: playing, position_ms, remaining_ms
├── tempo: original_bpm, effective_bpm, pitch_percent, pitch_range
├── sync: { off | arm | tempo_sync | beat_sync }, master, key_sync_enabled
├── key: display_key, key_shift_semitones, key_lock
├── pages: keyboard_page 1..4, key_shift_page 1..5, keyboard_root_hot_cue   -- session-only per-mode Keyboard / Key Shift page state
├── loop: { inactive | active(in, out, length_beats, rolling) }
├── slip: enabled, shadow_position_ms
├── pads: { mode, slots[8] }          -- mode selects pad function; slots are mode-specific state
│   └── hot_cue mode → maps to persisted track_hot_cue rows
├── fx: filter, slots[3]
├── stems: { drums, bass, other, vocals } mute/isolate/eq_position[0..1]
├── stems_ready, stems_audible, stems_live        -- deck-level fan-out state
├── stem_eq: { low, mid, high }, stem_eq_enabled   -- mixer-knob routing
├── mixer: volume, eq{low,mid,high}, gain_trim_db, cue_enabled
└── waveform: scroll_window_ms, zoom_level
```

UI layout zones:

| Zone | Priority | Contents |
|------|----------|----------|
| **A — Waveform stack** | P0 | Overview strip inside the deck's track info (remaining time left, waveform middle, total time right; narrow hides total) + scrolling lane in the waveform pane + playhead + grid + markers |
| **B — Metadata bar** | P0 | Title, artist, key; times moved to the overview strip; cover artwork fills the title-row height |
| **C — Controller pads** | P1 | 8 performance pads (4 × 2, 8 px gaps); **mode select** (36/32/32/28 px high, 8/6 px wide+narrow insets) with `settings2` beside it only in Sample, Keys and Shift and full-width select otherwise; default **Hot Cue** mode; pads keep their 4 px corner, `PadFace` and colours |
| **D — Loop / jump** | P1 | Loop length buttons 1/2/4/8/16/32; wide: six in one row over Set in / Set out / Loop (52 px rows, 8 px gaps); narrow: 3 per row, 3 rows of 48 px with 6 px gaps (In / Out / Loop); current length highlighted; selecting a length resizes an active loop without starting one, Loop starts/stops, Shift+Loop deletes saved loop under playhead, saved loop recall and pending Set in preserved; beat jump (separate panel). **Grid**: two captioned pill rows 48 px high with 56 px end buttons — Tempo (−, editable BPM, +) and Alignment (arrowLeft, Set downbeat, arrowRight) — captions drop before rows shrink on short heights, then panel scrolls |
| **E — Transport row** | P0 | Cue and Play/Pause. A full-width row under the tools when the space below the overview (and below the narrow tempo bar) is at least 150 px plus the 64 px wide / 54 px narrow breakpoint budget; otherwise a round pair beside the performance panel on the mixer side, Cue above Play (64 px circles with a 6 px gap wide; 68 px with an 8 px gap narrow). Under 48 px the row returns. The row itself is 58 px high wide (44 px buttons + 7 px above/below) and 50 px narrow (36 px buttons + 7 px above/below), with 10 px sides; Play is always nearer the mixer. A 1 px border separates transport from tools; Cue uses `secondary` fill and `cueOn` 16 px semibold text; Play is a 22 px icon on `primaryTint` while playing or `secondary` stopped |
| **F — Tempo control** | P1 | Wide: full-height vertical rail on the mixer side, 88 px wide (80 short), with BPM 18 px semibold in the deck colour, muted 12 px pitch, Sync button (8 px from sides, 32 px high), fader (lane 6, grip 34 × 16, marks both sides) and 56 × 30 range chip. Narrow: 40 px (36 short) horizontal bar under the overview ordered from the mixer side outwards BPM, fader, range (44 × 32), Sync (56 × 32), mirrored for B/D. Sync reads Sync/Tempo/Beat, master is disabled dim Sync; only Sync toggles sync; BPM tooltip/semantic include pitch on the bar; no Master text in the rail |
| **G — FX / filter** | P2 | Filter knob, 1–3 FX slots |
| **H — Extended pad modes** | P2 | Reuse the controller grid for shipped modes; see the [user guide](https://mixar.top/docs/users/performance-pads). Slicer remains open. |
| **I — Jog area** | P2 | Neutral platter: plate on `background`; ring of 48 equal ticks near edge, 5° each with 2.5° gaps and 10% radius thickness, elapsed ticks `foreground`, rest `MixarZinc.s700` dark / `s300` light; cover circle at 78% diameter turning with the platter (plain disc without artwork); `background` spindle and turning `foreground` marker; touched outline `foreground`; no deck colour anywhere; gestures, inertia and MIDI following unchanged |

---

## 5 — Feature Specification

### 5.1 Track metadata & status

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| M1 | **Title & artist** | Primary and secondary line; truncate with tooltip | P0 |
| M2 | **Album art** | Square cover filling the title-row height and flush to the corner, with a disc icon placeholder; loaded decks also carry an 18 px eject button in its top-right corner with a press area up to 32 px | P1 |
| M3 | **Duration** | Total track length, shown muted on the right of the overview strip (hidden on narrow decks) | P0 |
| M4 | **Elapsed time** | Display `position_ms` as mm:ss.ms | P0 |
| M5 | **Remaining time** | `-mm:ss` from `duration_ms - position_ms`, shown on the left of the overview strip (`-m:ss.t` wide, `-m:ss` narrow) | P0 |
| M6 | **Original BPM** | From library analysis | P0 |
| M7 | **Effective BPM** | After pitch adjustment (`original × pitch_ratio`) | P1 |
| M8 | **Musical key** | e.g. `Gm`, `8A` (user preference); wide key lock pill shows sounding key + lock, narrow shows inline lock + key before artist | P0 |
| M9 | **Sync state indicator** | Off / armed / tempo synced / beat synced / master; the Sync button reads Sync, Tempo, Beat, or disabled dim Sync on the master deck; nothing in the tempo rail says Master | P1 |
| M10 | **Track rating / color** | Optional library field on deck | P3 |
| M11 | **Loading / analyzing state** | Spinner when decode or waveform job running | P0 |

**Data source:** `library` track row + live deck status from engine (`EngineEvt` / `EngineUiSnapshot`).

---

### 5.2 Waveforms & visual navigation

See [`dj-waveform-spec.md`](dj-waveform-spec.md) for rendering details.

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| W1 | **Scrolling main waveform** | Fixed center playhead; spectral RGB | P0 (partial) |
| W2 | **Overview waveform** | Full-track strip in the deck's track info under the title row (36 px wide tall, 28 px wide short, 24 px narrow) with remaining time on the left, total time on the right (hidden narrow); click to seek | P0 |
| W3 | **Beat grid overlay** | Vertical lines from `beat_grid`; downbeat emphasis | P0 |
| W4 | **Hot cue markers** | Colored flags on overview + scroll | P1 |
| W5 | **Loop region highlight** | Active loop bracket on waveform | P1 |
| W6 | **Zoom** | Adjust `visible_ms` (e.g. 4000–64000 ms); mouse wheel or buttons | P1 → [#210](https://github.com/geovannimp/mixar/issues/210) |
| W7 | **Stacked dual-deck view** | Deck A lane above Deck B (current) | P0 |
| W8 | **Phase / beat phase indicator** | Small bar showing position within beat/bar | P2 |
| W9 | **End-of-track warning** | Settings → Deck: a `track_end_warning` switch (default on, vinyl-brake style) plus the `track_end_warning_secs` window (5–60 s, default 30). While a track is playing inside that window, the waveform and the track-details card blink **once per half bar of the deck's sounding tempo** (`2 × 60000 / bpm`; pitch fader included), clamped to 0.5–10 s. Each blink is a dip of 150 ms down + 150 ms up, shrinking to 15 % of the period on very fast tracks, so it never fills the gap. Reduce-motion holds a steady dim instead. | P0 (shipped) |
| W10 | **Intro / outro markers** | From analysis phrases | P3 |

---

### 5.3 Transport & playback controls

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| T1 | **Play / Pause** | Toggle playback | P0 |
| T2 | **Cue (hold)** | Hold = temporary cue point audition; release = resume | P0 |
| T3 | **Cue (set)** | Set temporary cue at current position | P1 |
| T4 | **Previous cue / jump to start** | Jump to first hot cue or track start | P2 |
| T5 | **Unload / eject** | Clear deck from the 18 px eject button in the cover's top-right corner (press area up to 32 px); the cover remains the load surface | P1 |
| T6 | **Reverse** | Play backward while held or toggled | P3 |
| T7 | **Emergency brake** | Instant stop + cue (hardware pattern) | P3 |

**Keyboard shortcuts**: cue, play, sync, hot cues 1–8 — map in GUI layer.

---

### 5.4 Tempo, pitch & sync

| ID | Feature | Description | Engine notes | Priority |
|----|---------|-------------|--------------|----------|
| P1 | **Pitch fader** | Vertical fader in the wide tempo rail, horizontal fader in the narrow tempo bar; selectable range ±6 / ±10 / ±16 / ±25 % | Maps to `Deck::set_speed` | P1 |
| P2 | **Pitch bend buttons** | Momentary ± adjustment | Temporary speed offset | P2 |
| P3 | **Key lock / Master Tempo** | Change tempo without changing key | [`timestretch`](https://crates.io/crates/timestretch) WideKeylock via `SetKeyLock` | P2 |
| P4 | **Key shift** | ± semitones independent of tempo (**shipped**) | Pitch shift DSP — `stretch` pitch factor + `timestretch` `StreamingSincResampler` | P3 |
| P5 | **Sync (beat)** | Match phase and tempo to master deck | Compare beat grids + positions | P1 |
| P6 | **Sync (tempo only)** | Match BPM without phase lock | Adjust pitch fader target | P1 |
| P7 | **Sync (key)** | Harmonic match via key metadata | Key shift or reject incompatible | P2 |
| P8 | **Master deck** | One deck defines master BPM/phase | UI + engine flag | P1 |
| P9 | **BPM display (live)** | Updates during pitch fader move | Derived | P1 |
| P10 | **Snap pitch to BPM** | Optional: round effective BPM to 0.01 | UX nicety | P3 |

**Key lock:** Wide decks toggle it on the 64 × 32 sounding-key pill (`lock` / `lock-open`) next to the deck options; narrow decks show the lock and key inline before the artist and expose **Key lock** as a row in the options menu. Tempo fader + sync use the pure-Rust [`timestretch`](https://crates.io/crates/timestretch) WideKeylock profile (`SetKeyLock`). With key lock off, pitch fader changes **both** tempo and key (classic vinyl).

**Sync:** Only the Sync button toggles sync (clicking the BPM readout no longer does). Shift+click uses beat sync, and a touch long press uses beat sync. Its label reads `Sync` off (outlined), `Tempo` for tempo sync and `Beat` for beat sync (`primaryTint` fill, `primary` text), and a disabled dim `Sync` on the master deck. The no-text-`Master` rule applies to the tempo rail and bar: the crown in the deck options marks the master.

**Key shift (shipped):** Realtime semitone shift, clamped to `-16..=+16`, via the `stretch` pitch factor: keylock-stretch at `tempo/pitch` plus a `timestretch::core::resample::StreamingSincResampler` output stage. It is an additive **session-only** offset layered on top of key lock (never forces key lock on/off) and never mutates the analyzed key or writes to `library.db`. The Keyboard pads use four pitch-only pages and Key Shift five (page 5 is the reset / up / down / sync utility bank), both defaulting to page 2 (`[0..+7]`); the Keyboard root is the selected hot cue and each mode's page is session-only. See [keyboard-key-shift-pad-modes-design.md](keyboard-key-shift-pad-modes-design.md).

---

### 5.5 Controller pads

See the [user guide](https://mixar.top/docs/users/performance-pads) for current pad modes and their controls; this spec does not duplicate their interaction guide.

Controller pads are the primary abstraction: the eight deck buttons carry a selectable `pad_mode` (hot cue, loop roll, beat jump, sampler, stems, keyboard, key shift), each with its own labels and active state. The panel header is a mode select over the 4 × 2 grid (8 px gaps); the `settings2` button appears only for Sample, Keyboard and Key Shift, matching `_showsConfig`, and otherwise the select spans the full width. Keyboard and Key Shift shipped in [#298](https://github.com/geovannimp/mixar/issues/298) and are specified in [keyboard-key-shift-pad-modes-design.md](keyboard-key-shift-pad-modes-design.md).

---

### 5.6 Loops

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| L1 | **Auto loop** | Quantized loop of N beats (1, 2, 4, 8, 16, 32) | P1 |
| L2 | **Loop in / out** | Manual set in and out points; pending Set in look preserved (wide labels Set in/Set out, narrow In/Out) | P1 |
| L3 | **Loop length** | Six length buttons 1/2/4/8/16/32, current length highlighted; selecting a length resizes an active loop without starting one; MIDI halve/double unchanged | P1 |
| L4 | **Loop roll** | Temporary loop while held | P2 |
| L5 | **Saved loops** | Up to 10 loops remembered automatically per track, independent of length; imported loops preserved | P2 |
| L6 | **Active loop on waveform** | Visual bracket + beat count | P1 |
| L7 | **Reloop / exit loop** | Exit keeps the shaded band; press Loop inside it to reloop. Recall keeps the playhead when before the loop out, and seeks to in only when already past it; optional slip exit | P1 |

Loop engine must **wrap read position** within `[in, out)` while optionally advancing **shadow position** for slip mode.

---

### 5.7 Beat grid & quantize

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| G1 | **Beat grid display** | From library analysis | P0 |
| G2 | **Grid edit mode** | Two captioned pill rows, 48 px high with 56 px end buttons: Tempo (−, editable BPM, +) and Alignment (arrowLeft, Set downbeat, arrowRight); BPM remains editable with scroll/Shift steps; short panes drop captions before shrinking rows, then scroll | P3 |
| G3 | **Quantize toggle (Q)** | Snap cue/loop/hotcue to grid; quantized play matches the other playing deck's phase | P1 |
| G4 | **Quantize value** | 1/2 beat, 1 beat, 1 bar | P1 |
| G5 | **Phase nudge** | Micro-adjust phase vs master (± ms) | P2 |
| G6 | **Tap tempo** | Manual BPM override | P3 |

---

### 5.8 Mixer channel (per deck)

Currently in center `DeckMixer`; may stay centralized or duplicate mini-strips on wide layouts.

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| X1 | **Channel volume fader** | 0–100% | P0 |
| X2 | **3-band EQ** | Low / mid / high kill or ± dB | P0 |
| X3 | **Filter (HP/LP)** | Single knob wet/dry or crossfade | P1 |
| X4 | **Gain trim** | Pre-fader level; persisted per track | P2 |
| X5 | **VU / level meter** | Peak or RMS per deck | P2 |
| X6 | **Crossfader assign** | Crossfader A/B endpoint deck checklists; unchecked decks use thru | P2 |
| X7 | **Channel fader curve** | Configurable crossfader law | P3 |
| X8 | **Fader start** | Start/stop transport from the channel fader, per-edge actions | P2 |

#### Fader start

Off by default. One Settings → Deck toggle enables it; while it is on, two pickers decide what
each edge does, and "nothing" is a valid choice on either side.

| Edge | Options | Default |
| ---- | ------- | ------- |
| Fader leaves zero | Nothing / Play / Toggle play | Play |
| Fader returns to zero | Nothing / Pause / Pause + back to cue | Pause + back to cue |

- **Zero band.** The fader counts as closed at `volume <= threshold` and open again only above
  `threshold + 2` points, so a fader parked at the edge cannot alternate play/pause on CC jitter.
  The threshold defaults to 5% of fader travel and is adjustable from 1 to 20%.
- **One transition per crossing.** The zero/open state is latched per deck; the first fader value
  after a mapping attaches only seeds it, so a controller plugged in with its fader already up
  cannot start a phantom playback.
- **Back to cue** pauses and seeks the deck's main cue point. A freshly loaded track's cue sits at
  0, so fader-down returns to the track start. Choose plain **Pause** to park where it is.
- **Both fader and UI.** Detection reads the channel-fader level, so the on-screen fader and any
  mapped controller behave the same, with or without a controller attached.
- **Native controllers win.** A mapping that binds `fader_start` / `fader_stop` (the DDJ-400 binds
  its own fader-start notes) disables the software threshold for those decks — the controller says
  *when*, the settings say *what*. Never both, so hardware fader start cannot double-fire.
- **Soft takeover applies.** The first move of a fader that has not yet caught the app's value
  changes no level, so it triggers nothing.

A deck with no track loaded is a silent no-op. Enabling or changing fader start takes the same
engine-restart path as the vinyl-brake settings.

---

### 5.9 Effects (FX)

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| F1 | **Filter effect** | DJ-style one-knob HP/LP | P1 |
| F2 | **FX slot 1–3** | Insert or send; dropdown selection | P2 |
| F3 | **FX parameters** | 1–3 knobs per effect | P2 |
| F4 | **FX on/off & wet/dry** | Per slot | P2 |
| F5 | **Beat-synced FX** | LFO synced to deck BPM | P3 |
| F6 | **FX favorites / banks** | User presets | P3 |

**MVP FX list (industry common):** Filter, Echo/Delay, Reverb, Flanger, Phaser, Bit Crusher, Roll (loop + decay).

**Engine placement:** Per-deck pre-fader insert chain in `engine-dsp` before mixer bus.

**Tracking:** [#40](https://github.com/geovannimp/mixar/issues/40), [#250](https://github.com/geovannimp/mixar/issues/250).

---

### 5.10 Pad-mode follow-ups

Current pad-mode controls are documented in the [user guide](https://mixar.top/docs/users/performance-pads). Remaining pad-related work:

| Follow-up | Status |
|-----------|--------|
| Stem EQ | Shipped — [#567](https://github.com/geovannimp/mixar/issues/567) |
| Slicer pad mode | Not implemented — [#60](https://github.com/geovannimp/mixar/issues/60) |

Keyboard and Key Shift pad modes are shipped ([#298](https://github.com/geovannimp/mixar/issues/298)); their page tables, root selection, and session-only key shift are specified in [keyboard-key-shift-pad-modes-design.md](keyboard-key-shift-pad-modes-design.md) and described for users in the [user guide](https://mixar.top/docs/users/performance-pads).

---

### 5.11 Jog / scratch / vinyl mode

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| J1 | **Jog wheel (UI)** | Drag to seek/scratch; visual rotation | P2 |
| J2 | **Vinyl mode** | Touch top = stop platter; outer ring = scratch | P2 |
| J3 | **CDJ mode** | Constant-speed jog vs vinyl | P3 |
| J4 | **Scratch algorithm** | Interpolation + motor model; low latency | P2 |
| J5 | **Jog sensitivity** | Configurable | P3 |
| J6 | **Platter animation** | Sync rotation to effective BPM | P2 |

**Engine:** Jog updates via `jog_touch` / `jog_turn` / `set_jog_mode` (shared `JogMode`: vinyl | pitch_bend | ignore on top & outer). Motion is owned by first-party `PlatterMotion` (`docs/platter-motion-design.md`): fixed 1 ms vinyl filter, paused outer remaps to vinyl scrub, optional envelope rate for future Pad FX. Transient `jog_rate` layered on deck speed; GUI platter follows playhead (including during hardware touch). Core jog/scratch shipped ([#43](https://github.com/geovannimp/mixar/issues/43)).

---

### 5.12 Slip mode & advanced transport

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| A1 | **Slip mode** | Shadow playhead continues during loop/scratch/cue; catch up on exit — **shipped** ([#38](https://github.com/geovannimp/mixar/issues/38)) | P2 |
| A2 | **Censor / censor button** | Temporary reverse or mute | P3 → [#295](https://github.com/geovannimp/mixar/issues/295) |
| A3 | **Brake / spin down** | Vinyl stop effect on Pause (Settings → Deck → Vinyl brake pause; Play spin-up not implemented) | Pause shipped; Play spin-up P3 |

---

### 5.13 Beat jump & navigation

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| B1 | **Beat jump forward/back** | ±1, 2, 4, 8, 16, 32 beats | P2 |
| B2 | **Seek via overview click** | Jump to timestamp | P0 |
| B3 | **Seek via waveform drag** | Scrub playhead | P1 |
| B4 | **Bar / phrase jump** | Jump to next analyzed phrase boundary | P3 |

---

### 5.14 Library & load workflow

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| D1 | **Load from library** | Drag track or double-click | P0 |
| D2 | **Cover loads and unloads** | Empty cover opens the library; loaded cover grows an eject button that confirms while playing (file picker removed) | P0 |
| D3 | **Instant double** | Load same track on other deck | P2 |
| D4 | **Load to play from cue** | Start at hot cue 1 or first memory cue | P2 |
| D5 | **Analyze on first load** | BPM/key/grid if missing | P0 (partial) |
| D6 | **Prepare / pre-load** | Decode next track in background | P3 |

---

### 5.15 Headphone cue / PFL

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| H1 | **Cue button per deck** | Route pre-fader audio to preview bus | P2 |
| H2 | **Cue mix knob** | Master vs cue balance (mixer section) | P2 |
| H3 | **Split cue** | Mono split left=master right=cue | P3 |

**Engine / GUI:** Per-deck cue/PFL and cue-mix are shipped on the mixer strip; split-cue and advanced preview routing remain open if needed.

---

### 5.16 Hardware & MIDI

| ID | Feature | Description | Priority |
|----|---------|-------------|----------|
| HW1 | **MIDI map deck controls** | Learn mode; maps to `EngineCommand` → same events as UI (§9) | P3 → [#49](https://github.com/geovannimp/mixar/issues/49) |
| HW2 | **HID controller profiles** | Common HID DJ controllers | P4 |
| HW3 | **Motorized fader feedback** | — | P4 |
| HW4 | **Low-latency WASAPI/ASIO** | Windows pro audio | v2 (main spec) |

---

## 6 — Data Model

### 6.1 Persisted per track (`library.db`)

Deck-specific data lives in **dedicated tables** in the same `library.db` as waveforms — not as extra columns on `tracks` or `track_analysis`. Same pattern as `track_waveform` (see [`dj-waveform-spec.md`](dj-waveform-spec.md) §9.4).

```sql
-- Existing / planned
track_analysis (bpm, key, duration, ...)
track_beat_grid (beat timestamps, downbeats)
track_waveform (overview blob)          -- see dj-waveform-spec.md

-- Deck performance data (separate tables, CASCADE on track delete)
CREATE TABLE IF NOT EXISTS track_hot_cue (
    track_id            TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
    slot_index          INTEGER NOT NULL,   -- 0..7 (expand to 15)
    position_ms       INTEGER NOT NULL,
    loop_length_beats   INTEGER,            -- NULL = jump cue; set = hotcue loop
    color               TEXT,
    label               TEXT,
    updated_at          TEXT NOT NULL,
    PRIMARY KEY (track_id, slot_index)
);

CREATE TABLE IF NOT EXISTS track_loop (
    track_id            TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
    slot_index          INTEGER NOT NULL,
    in_ms               INTEGER NOT NULL,
    out_ms              INTEGER NOT NULL,
    auto_saved          INTEGER NOT NULL DEFAULT 0, -- 1 = deck memory; 0 = imported/explicit
    label               TEXT,
    color               TEXT,
    updated_at          TEXT NOT NULL,
    PRIMARY KEY (track_id, slot_index)
);

-- Optional later
track_deck_prefs (
  track_id, gain_trim_db, last_pitch_percent, last_key_shift,
  PRIMARY KEY (track_id)
);
```

| Table | Rows per track | Written by |
|-------|----------------|------------|
| `track_waveform` | 1 | `analyze_track` |
| `track_hot_cue` | 0–8+ (one per slot) | `save_hot_cue` (Hot Cue **pad mode** only) |
| `track_loop` | 0–10 auto + imported (one per slot) | `auto_save_loop` / `save_loop` |

Load path: when a track is loaded to a deck, read all `track_hot_cue` / `track_loop` rows for that `track_id` into engine memory. No separate bulk `load_*` command required unless we add lazy fetch later.

### 6.2 Runtime per deck (engine)

Extend `Deck` in `engine-dsp` with:

- `transport`: cue point, reverse, slip shadow position
- `loop`: active region, roll state; automatic memory via **`auto_save_loop`** → `track_loop.auto_saved` (max 10 per track; imported rows untouched)
- `sync`: master reference, tempo target
- `pads`: `{ mode, slots[8] }` — mode-specific runtime state; **hot_cue** mode loads from **`track_hot_cue`**
- `fx_chain`: ordered effects
- `scratch/jog`: transient speed override

### 6.3 GUI view model

**Today** (Flutter host view model: `EngineUiSnapshot` / per-deck fields in `apps/gui-flutter/lib/core/models/engine_ui.dart`, fed by FRB `EngineEvt` in `lib/src/rust/api/engine.dart`):

| Field | Type | Notes |
|-------|------|-------|
| `positionMs` | high-rate via playhead map | Live playhead; absent when no track loaded |
| `durationMs` | `int?` per deck | From loaded track; null when unknown |
| `playing`, volume / EQ channel, `track` / title, `trackId` | — | Already wired |

**Target:** extend the host snapshot / `EngineEvt` surface to expose everything in §4 for 60 fps-safe updates (waveform peaks stay on `LibraryTransport`). `remaining_ms` stays a UI-derived field unless we add it to the API for convenience.

---

## 7 — Engine vs GUI Responsibilities

| Concern | Engine (Rust) | GUI (Flutter) |
|---------|---------------|-------------|
| Audio playback, EQ, FX | Yes | Controls only |
| Beat grid math, sync, quantize | Yes | Display grid lines |
| Waveform peaks | Library builds overview / window peaks ([dj-waveform-spec.md](dj-waveform-spec.md)) | Flutter paints lanes |
| Hot cue / loop persistence | Via `library` commands (hot cues = pad mode data) | Pad UI + mode selector |
| Keyboard shortcuts | — | Yes |
| Jog/scratch gesture | Receives delta commands | Pointer events |
| State sync to UI | **Emit engine events** (§9) | Subscribe; render only |
| Toast / errors | Returns structured errors | Flutter host UI (`showMixarToast` / MixarTheme) |

**Rule:** Any action that affects audio within **<10 ms** must be engine-side; UI sends commands, never computes audio.

**Rule:** The UI must **not** assume it is the only writer of engine state. All consumers (Flutter host, future MIDI mapper, future OSC) observe the same **event stream** from the backend (§9).

---

## 8 — API Surface

### 8.1 Current (implemented)

There is **no** `get_deck_state` command. Authoritative deck/engine state for the UI is the **evt bus** (typed `Event` in `engine-core`); Flutter receives it as a freezed sealed class and mirrors it in Riverpod (`engine_ui`).

```text
EngineStatus (hydrate + status events)
├── running, backend, sample_rate, crossfader, cue_mix, master_cue, master_deck?
└── decks: per-deck snapshot     // one entry per deck (0 = A, 1 = B)
        ├── id, track, track_id, title, artist, bpm, key, playing, volume, eq, …
        ├── position_ms, duration_ms, hot_cues, loops, sampler bank, …
        └── levels (from high-rate levels events)
```

| Path | Role |
|------|------|
| FRB `EngineTransport` methods (play, seek, setVolume, …) | All engine cmds (transport, mixer, load, pads, sampler, **start**, …) |
| FRB `EngineTransport.subscribeEvents` | Status / updated / position / levels / notice / error → host UI state |
| Settings / devices / FS | Non-engine host APIs (settings FRB, device list, …) |
| FRB `LibraryTransport` | Tracks, artwork, waveform peaks; **analyze** via library bus publish/subscribe |

Deck mutations do **not** return a full deck snapshot for the UI to merge. The host updates from bus/FRB events. There is no `get_status` hydrate — status arrives after engine start emits on the evt bus.

**Not planned:** a separate `get_deck_state`. Prefer richer `DeckSnapshot` / `EngineStatus` on the bus.

### 8.2 Engine cmds (via host / omnibus)

Host-handled (library + `AppState` in the Flutter host bridge, then emit on bus): load path / library track, sampler bank assign/clear/select, related bank CRUD.

Engine-native (forwarded to cmd omnibus): play/pause, seek, volume/EQ/speed, crossfader, cue mix, pads, sync, sampler trigger, etc.

### 8.3 Library persistence

One row per cue/loop slot, same DB as waveforms:

```text
save_hot_cue(track_id, slot_index, position_ms, loop_length_beats?, color?, label?)
delete_hot_cue(track_id, slot_index)

save_loop(track_id, slot_index, in_ms, out_ms, label?, color?)
delete_loop(track_id, slot_index)
auto_save_loop(track_id, in_ms, out_ms)
```

`auto_save_loop` writes one `track_loop` row with `auto_saved = 1`. It reuses an overlapping auto row, otherwise takes the oldest auto row once the 10-auto-loop cap is reached. Rows with `auto_saved = 0` (imports or explicit saves) are never matched or evicted.

No bulk `save_hot_cues` / `save_loops` — each user action upserts or deletes one row. `delete_*` clears the slot; engine reload picks up changes on next track load (or immediately if we add a refresh hook).

---

## 9 — Engine Event System

**Current implementation:** [`event-bus-design.md`](event-bus-design.md) — one process-wide **cmd/evt pair**: commands move to the single owning worker, events fan out to every observer. The two directions are separate closed enums (`Command` / `Event`) on unbounded queues, so a wrong-direction publication does not compile and a burst is queued rather than dropped.

Library metadata / decode / waveform peaks / artwork stay on **`LibraryTransport`** (separate from the engine bus). Hosts prepare playback via `LibraryManager` → `PreparedTrackPlayback` → `Engine::load_prepared_track`, without holding `AppState` across decode.

**Library bus:** the same [`event-bus-design.md`](event-bus-design.md) bus — the library worker drains its commands and publishes its events on the shared pair; Flutter gets them on the one stream.

### 9.1 Problem

UI-only request/response breaks when:

- A **MIDI controller** adjusts volume, pitch, or transport on a background thread.
- **Sync logic** changes deck tempo without a matching UI action.
- **End-of-track** or **loop wrap** updates transport state from the audio thread.
- Two UI surfaces must stay in sync without duplicate invokes.

The UI must subscribe to **engine-originated changes**, not only refresh after its own commands.

### 9.2 Design goals

| Goal | Approach |
|------|----------|
| Single source of truth | Engine state lives in Rust; UI is a read-only mirror |
| Any input path | UI, MIDI, keyboard shortcuts, automation → same cmd bus |
| Push, not poll | Typed evt bus → one Flutter stream for discrete + high-rate kinds |
| Efficient | Coalesce noisy sources (MIDI CC); don’t emit full status at audio rate |
| Testable | Headless omnibus + `MemoryEngineTransport` without a window |

### 9.3 Architecture

```text
UI / MIDI / host
      │
      ▼
EngineTransport (FRB)  →  cmd bus (typed Event)
                              │
                     control thread
                              │
                              ▼
                         evt bus (typed Event)
                              │
                     BusTransport (one stream, sealed Event)
                              │
                              ▼
              EngineTransport.subscribeEvents → applyEngineEvt → Riverpod
```

Host-only cmds (load path/library track, sampler bank persistence) are handled in the Flutter host bridge (library + `AppState`), then emit rich `status` / `updated` payloads on the evt omnibus. Engine-native cmds forward to the omnibus.

### 9.4 Event kinds (wire)

Event groups on the evt bus (each one a variant of the single `Event` enum):

| Kind | Role |
|------|------|
| `status` | Full snapshot (start/stop, crossfader, multi-deck) |
| `updated` | Single-deck patch (preferred for transport/mixer tweaks) |
| `position` | High-rate playhead |
| `levels` | High-rate VU |
| `notice` / `error` | Non-fatal / session-fatal |

Increment **`revision`** on every emit so the UI can ignore out-of-order duplicates.

**Coalescing:** MIDI CC floods may be coalesced to **≤60 Hz** per `(deck_id, control)` before emit.

### 9.5 When to emit

| Source | Kind |
|--------|------|
| `start_engine` / `stop_engine` | `status` |
| load, play/pause, seek, cue, pads, sampler | `updated` or `status` |
| volume / EQ / pitch / FX | `updated` |
| crossfader / cue mix / master cue | `status` |
| MIDI mapping (future) | Same as equivalent cmd |
| Track ended / loop wrap | `updated` |
| Engine error | `error` |

### 9.6 Position updates vs full status

`position_ms` changes continuously during playback. **Current:** high-rate `position` (and `levels`) on the evt omnibus → FRB `EngineEvt`; waveform widgets extrapolate between updates. Do not resurrect a separate `engine://position` channel unless the bus path is insufficient.

### 9.7 UI integration

```text
Mount / enter decks
  └─ host ensure engine running
       ├─ EngineTransport.subscribeEvents → applyEngineEvt (Riverpod)
       └─ EngineTransport.start(...)   // host emits status on evt bus

User action (e.g. play)
  ├─ EngineTransport.play(...)         // fire-and-forget OK
  └─ UI updates from events, not command return values
```

Library hooks use FRB `LibraryTransport` for tracks, artwork, waveform peaks.

### 9.8 MIDI (future consumer)

```text
MIDI IN → map to cmd → publish on cmd omnibus → evt omnibus → UI
```

Same events the UI sees from mouse clicks.

### 9.9 Implementation notes (Rust)

- Audio callback must **not** emit to the host UI — control thread / FRB forwarder only.
- Host load path: prepare (`prepare_*_for_playback` / `ensure_track_waveform` on `&Mutex<LibraryManager>`) **outside** `AppState` and without holding `library` across decode/waveform generation; emit bus payload **after** unlock; sampler bank select after first deck emit.
- Never hold `AppState` while waiting on `library` (starves every other host command).
- Unit tests: headless session + `MemoryEngineTransport` / `MemoryLibraryTransport`.

---

## 10 — Acceptance Criteria

Capability checks (not phase gates). GitHub issues own remaining work.

### Shipped baseline

1. Both decks: load (picker + drag-drop), play, pause work reliably with no silent failures.
2. Deck UI shows **title, artist, BPM, key**, **elapsed** (`position_ms`), **remaining**, and **total** (`duration_ms`).
3. Layout reads as a **DJ app**: waveform stack → deck panels → center mixer; transport and platter visible per deck.
4. **Volume, EQ, crossfader** reflect engine state; changes apply without glitching audio.
5. Scrolling **waveforms track the playhead** during playback without visible drift vs. audio.
6. **Hot cues, loops, quantize, sync, sampler, slip, key lock, jog/scratch, cue/PFL, VU** work from the Flutter host.
7. Engine errors use **Flutter host UI** toasts only (`showMixarToast` / MixarTheme).
8. Evt omnibus delivered to UI: headless / simulated publish updates Flutter host state without a matching UI command return value.
9. Overview, beat grid, pads in Hot Cue mode, and **`save_hot_cue`** / **`save_loop`** persistence; high-rate position on the bus (§9.6).

### Open (tracked)

| Capability | Issue(s) |
|------------|----------|
| Deck layout polish | [#310](https://github.com/geovannimp/mixar/issues/310) |
| Waveform zoom | [#210](https://github.com/geovannimp/mixar/issues/210) |
| FX slots / insert chain | [#40](https://github.com/geovannimp/mixar/issues/40), [#250](https://github.com/geovannimp/mixar/issues/250) |
| Memory cues | [#44](https://github.com/geovannimp/mixar/issues/44) |
| Slicer pad mode | [#60](https://github.com/geovannimp/mixar/issues/60) |
| Intelligent cues | [#62](https://github.com/geovannimp/mixar/issues/62) |
| MIDI mapping | [#49](https://github.com/geovannimp/mixar/issues/49) |
| 4-deck layout / crossfader model | [#63](https://github.com/geovannimp/mixar/issues/63), [#252](https://github.com/geovannimp/mixar/issues/252) — **shipped** |
| Filter/EQ waveform tint (optional) | [#35](https://github.com/geovannimp/mixar/issues/35) |
| Persist per-track gain corrections | [#39](https://github.com/geovannimp/mixar/issues/39) |
| Momentary reverse-roll / censor | [#295](https://github.com/geovannimp/mixar/issues/295) |
| Keyboard / Key Shift pad modes | [#298](https://github.com/geovannimp/mixar/issues/298) — **shipped** ([design](keyboard-key-shift-pad-modes-design.md)) |

## 11 — References

| Resource | Path |
|----------|------|
| Engine deck DSP | `crates/engine-dsp/src/deck.rs` |
| GUI deck panel | `apps/gui-flutter/lib/widgets/mixer/deck_panel.dart` |
| GUI deck grid | `apps/gui-flutter/lib/widgets/mixer/deck_grid.dart` |
| GUI mixer page | `apps/gui-flutter/lib/screens/mixer_page.dart` |
| Waveform section | `apps/gui-flutter/lib/widgets/mixer/waveform_section.dart` |
| Waveform spec | `docs/dj-waveform-spec.md` |
| Analyzer / beat grid | `docs/audio-analyzer-spec.md` |

---

## Decision log (initial)

| # | Topic | Decision |
|---|--------|----------|
| DK1 | Pad count | **8 slots** (2×4 grid); schema allows **16** for Hot Cue mode expansion |
| DK12a | Pad abstraction | **8 controller pads** with **mode selector**; **Hot Cue = default mode**; `track_hot_cue` stores Hot Cue mode data only |
| DK2 | Key lock | Tempo fader + sync use [`timestretch`](https://crates.io/crates/timestretch) WideKeylock (`SetKeyLock`); vinyl jog stays fractional |
| DK3 | Waveform EQ link | Lane bars scale with deck EQ + channel gain at render time (mapped gains, no re-analysis); the overview stays a static track map (dj-waveform-spec §8.6) |
| DK4 | Stems | Separate analysis/spec when chosen; tracked in [#46](https://github.com/geovannimp/mixar/issues/46) |
| DK5 | Deck layout | **Stacked waveforms + side mixer** (current); optional single-deck expanded view later |
| DK6 | Cue persistence | **`track_hot_cue`** table; **`save_hot_cue`** per slot (shipped) |
| DK7 | Loop persistence | **`track_loop`** table; **`save_loop`** per slot (shipped) |
| DK8 | Deck state API | Bus `status` / `updated` snapshots — no `get_deck_state`; no `get_status` hydrate |
| DK9 | Error UX | **Flutter host UI** toasts (`showMixarToast` / MixarTheme); engine start surfaces start failures in host error UX |
| DK10 | Status authority | **GitHub issues** track unfinished work; §3 is a factual snapshot only (no parallel roadmap in this doc) |
| DK11 | Position stream | High-rate `Event::DeckPosition` on the shared bus (FRB → Dart sealed event) |
| DK12 | State sync | **Event bus** — Flutter subscribes once; engine, library and controller publish on the same pair |
