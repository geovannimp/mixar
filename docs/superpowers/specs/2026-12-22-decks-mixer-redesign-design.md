# Decks and mixer redesign — Design

Items marked **(call)** were decided while writing this document, not by Geovanni. Everything else was chosen or approved in design review.

## Intent

Deck and mixer controls have uneven sizes and spacing, and several are too small on a phone or with four decks. Redesign their look and arrangement. Keep every function and every layout.

## Design file

`docs/design/design.op`, page "App · Decks and mixer" (`dDMqr`). Edit it in OP Studio through the `mixar-design` skill. Every frame on that page is approved. Each frame has a number, which is the start of its name, and an id.

| Frame | Id |
|---|---|
| 2 decks | 2.1 `zT61D` |
| 2 decks, empty | 2.2 `jvODX` |
| 4 decks | 2.3 `Zo2Ec` |
| 4 decks at 1024 | 2.4 `WHWuv` |
| Phone preset | 2.5 `DunVE` |
| Phone, deck options open | 2.6 `T4V0c9` |
| Vertical waveforms in the centre | 2.7 `r5QDQ` |
| Mixer hidden | 2.8 `FuYmK` |
| Mixer: no meters / no crossfader / stereo meters | 2.9 `D4ehk` / 2.10 `Eksy0` / 2.11 `zZfaP` |
| Pads: Roll / Jump / Sample / Keys / Shift | 2.12 `g89iTf` / 2.13 `ZDjft` / 2.14 `S8iJF` / 2.15 `bmt9o` / 2.16 `FclEp` |
| Jog, close view | 2.17 `AfxUI` |

The whole booth, with dividers between areas, is on the page "App · Whole app" (`D1oH8B`): 0.1 `D5gjc` for 2 decks, 0.2 `lsK7B` for 4 decks, 0.3 `nyWkV` for 4 decks at 1024.

Waveforms in all frames are rough sketches: do not change how waveforms are drawn. Where a frame and this document disagree, this document wins.

## Related specs

`2026-12-22-top-bar-redesign-design.md` removes the bottom FX bar. Do it first: the heights here assume the bar is gone.

## Goals

- One set of sizes for deck and mixer controls, taken from the tables below.
- Performance controls (pads, loop, grid, Cue, Play) are at least 48 in one direction, except pads on narrow four-deck screens, which keep the space that is left.
- Every option in the narrow deck layout can be reached without scrolling the title row sideways.
- All current layouts work: 2 and 4 decks; waveforms on top, at the bottom, in the centre (horizontal or vertical) or hidden; mixer shown or hidden; crossfader shown or hidden; meters none, mono or stereo.

## Non-goals

- Changes to audio, sync, loops, pads, the jog gesture or any engine command.
- Changes to waveform drawing or to the pad design. Pads keep today's `PadFace` and colours.
- New settings.

## Anti-goals

Tried and rejected in review:

- New pad designs.
- A "Master" label or button in the tempo rail. The crown in the deck options already shows it.
- Deck colours, title, time or BPM on the jog wheel.
- Knobs and faders mixed in one column per deck.
- Bracket-style alignment icons (`arrow-left-from-line`).
- A divider line between the mixer and the crossfader.
- Deck options on their own row under the title in the narrow layout.

## Current code

Paths are under `apps/gui-flutter/lib/widgets/mixer/`.

| What | Where |
|---|---|
| Deck layout: tempo rail, stacked or round transport | `deck_panel.dart` (`DeckPanel`, `_DeckTempoRail`, `_DeckCueControl`, `_DeckPlayButton`) |
| Cover, title, times, overview | `deck_track_info.dart`, `deck_cover.dart`, `waveform/overview_strip.dart` |
| Master, Q, S, ST, FX | `deck_toggles.dart` |
| Key and key lock | `deck_key_lock_button.dart` |
| BPM, pitch, sync, tempo fader, range | `deck_tempo_panel.dart` |
| Tool rail | `deck_performance_panel.dart` (uses `MTabs`) |
| Pads | `deck_pads_panel.dart`, `pads/` |
| Loop | `deck_loop_panel.dart`, `deck_loop_host.dart` |
| Beatgrid | `deck_grid_panel.dart`, `deck_grid_host.dart` |
| Shared loop and grid sizing | `deck_tool_panel.dart` |
| Jog | `jog_platter.dart`, `deck_jog_host.dart` |
| Mixer | `mixer_strip.dart`, `rotary_knob.dart`, `fader_slider.dart`, `level_meter.dart` |
| Crossfader | `crossfader_panel.dart` |
| Layout and sizes | `layout/` (`MixerPaneMetrics` in `mixer_slot.dart`, `mixer_plan.dart`, `mixer_panes.dart`, `mixer_layout_config.dart`) |

Rebuild boundaries in these files are deliberate: for example, Play must not rebuild the cover, and a tempo drag must rebuild only the tempo controls. Keep them.

## Design

Sizes are logical pixels.

### Colours

| Use | Token |
|---|---|
| Deck | `card` |
| Mixer, crossfader, dividers between areas | `secondary` |
| Overview, fader lanes, knob trails, jog plate | `background` |
| Control group, select, Cue, stopped Play, loop lengths | `secondary` fill, 1 px `border` |
| On or selected | `primaryTint` fill, `primary` text or icon |
| Cue text | `cueOn` |
| Master crown, headphone cue on | `cueTint` fill, `cueOn` icon |
| Fader grips, knob faces | `MixarZinc.s700` in dark; keep today's light values (`theme.rotaryFace` for knobs) |
| Deck letters, BPM, knob pointers | `deckInk` |

Slip keeps its blue. Meters keep today's colours, including the thresholds. Round and pill controls use `borderRadius.pill`; pads keep `4`.

### Which deck layout to use

Each deck decides from its own size.

- **Wide or narrow (call):** wide from 480; narrow below. Wide has a vertical tempo rail; narrow has a horizontal tempo bar.
- **Cue and Play:** a row under the tools when the space below the overview (and below the tempo bar, when there is one) is at least 150 plus the transport block. Otherwise, two round buttons beside the tools. This is today's rule with new sizes. The block is 64 when wide and 54 when narrow.
- If the round buttons would be under 48, use the row, as today.
- **Tall or short (call):** tall from 340 high; short below.

| Part | Wide, tall (2.1 `zT61D`) | Wide, short (2.3 `Zo2Ec`) | Narrow, tall (2.5 `DunVE`) | Narrow, short (2.4 `WHWuv`) |
|---|---|---|---|---|
| Title row and cover | 64 | 44 | 48 | 44 |
| Overview | 36 | 28 | 24 | 24 |
| Tempo | rail, 88 wide | rail, 80 wide | bar, 40 high | bar, 36 high |
| Tool rail | 48 wide | 40 wide | 40 wide | 34 wide |
| Tool buttons | 40 | 40 | 40 | 34 |
| Pad mode select | 36 high | 32 high | 32 high | 28 high |
| Cue and Play | row: 50 high, 10 sides, 7 above and below | 64 round, 6 apart | row: 40 high, 7 above and below | 68 round, 8 apart |

### Mirroring

Decks A and C are drawn as below. Decks B and D are the mirror image.

- Tool rail: the side away from the mixer.
- Tempo rail: the side next to the mixer, full deck height.
- Round Cue and Play: next to the tempo rail, or on the mixer side when there is no rail. Cue is above Play.
- Cue and Play in a row: Play is always the one nearer the mixer, as today.
- The title row and overview are not mirrored: cover on the left, options on the right.

### Title row

- Cover: square, full row height, flush to the corner. It is still the load surface. Eject is an 18 px button in its corner when a track is loaded; its press area is as large as the cover allows without covering the load area completely **(call: 32)**.
- Title 16 bold (`spaceGrotesk`), artist 14 muted, one line each. The title shrinks first, to 56 at least.
- Wide: joined deck options, then key lock, 8 apart, 10 from the edge.
- Times move from the title row to the overview.

**Joined deck options.** One pill, 200 × 32 (164 when short), 2 padding, five equal segments: crown, Q, S, ST, FX. Each keeps its current action, tooltip, disabled rule and on colour. The press height is the title row's height.

**Key lock.** 64 × 32 pill: sounding key and a lock icon. On: `primaryTint` and closed lock. Key colours from the "Key color mode" setting still apply to the key text.

**Narrow deck options.** One button, 28 high, as wide as its content, with a 48 press height.

- It shows the options that are on (crown, Q, S, ST, FX in that order; 12 px text, 14 px crown) and a chevron.
- With nothing on, it shows `slidersHorizontal` and the chevron **(call)**.
- The title keeps at least 56. If the button would take more, it shows the first options that fit, then "+n" **(call)**.
- Key and lock state are shown before the artist: a 12 px lock icon when locked, then the key.
- The menu is 290 wide, 12 radius, `secondary`, with six 48 px rows: Master, Quantize, Slip, Stem EQ, FX, Key lock. A row that is on has a check. It stays open while options are changed. Disabled rows follow the same rules as the buttons.

### Overview

- Left: time remaining (`notoSansMono` 14, 84 wide). Right: total time (muted, 48 wide). The overview waveform fills the middle.
- Narrow: remaining is 64 wide and total is hidden.
- Seeking, cue marks and the end-of-track blink stay as today.

### Tempo

**Rail**, top to bottom:

| Part | Size |
|---|---|
| BPM in the deck colour | 18 semibold, tabular |
| Pitch, muted | 12 |
| Sync button | 8 from the sides, 32 high |
| Tempo fader | fills; lane 6, grip 34 × 16, marks both sides |
| Range button | 56 × 30 |

**Bar**, from the mixer side outwards for deck A: BPM, fader, range, Sync. Deck B is the mirror. Range is 44 wide and Sync 56, both 32 high. Pitch is not shown in the bar; the BPM's tooltip and semantic label include it **(call)**.

**Sync**

- Off: outlined, "Sync". Tempo sync: `primaryTint`, "Tempo". Beat sync: `primaryTint`, "Beat". On the master deck: disabled and dimmed, "Sync". Nothing in the rail says "Master".
- Press toggles tempo sync; Shift+press uses beat sync, as today.
- Only this button toggles sync. Today the BPM text does too **(call)**.
- On touch, a long press uses beat sync, because there is no Shift key **(call)**.

### Tool rail and tools

Pads, Loop, Grid, Jog in that order; round buttons with 18 px icons, spaced evenly over the height. Hidden tools still must not subscribe to deck data.

**Pads.** Mode select over a 4 × 2 grid, 8 px gaps. The settings button (`settings2`) appears only for Sample, Keys and Shift, as `_showsConfig` does today, and otherwise the select takes the full width. Text inside the select stays as today, such as "Sample (Bank 1)".

**Loop.** One button per length in `kAutoLoopBeats`: 1, 2, 4, 8, 16, 32.

- Wide: six in one row, then Set in, Set out and Loop in a second row. Rows are 52 high with 8 px gaps, centred in the panel.
- Narrow: three per row, so three rows of 48 with 6 px gaps. Labels are "In", "Out", "Loop".
- The current length is highlighted. Pressing a length selects it and, if a loop is active, resizes that loop. It does not start a loop **(call)**. The Loop button starts and stops it. This is what `_setBeats` does today with the arrows.
- Keep Shift+Loop to delete a saved loop, recall of a saved loop under the playhead, and the pending look of Set in.
- `onHalveBeats` and `onDoubleBeats` on the panel become one "select length" callback. MIDI halve and double do not change.

**Grid.** Two captioned rows with the same shape: a 48 high pill with a 56 wide button at each end.

- Tempo: minus, BPM, plus. The BPM is still an editable field with scroll and Shift steps.
- Alignment: `arrowLeft`, "Set downbeat", `arrowRight`.
- When height is short the captions go before the rows shrink; below that the panel scrolls, as today **(call)**.

**Jog.** Cover, ring and marker only.

- Plate in `background`, as large as the panel allows.
- Ring of 48 equal ticks near the edge, 5° each with 2.5° gaps, as thick as 10% of its radius. Ticks for the elapsed part of the track are `foreground`; the rest are `MixarZinc.s700` (`MixarZinc.s300` in light).
- Cover: a circle of 78% of the diameter that turns with the platter. Without a cover, use the plain disc.
- A small `background` spindle in the centre, and a `foreground` marker that turns with the platter.
- While touched, the outline is `foreground`. No deck colour anywhere on the jog.
- Gestures, inertia and MIDI following do not change (`docs/platter-motion-design.md`).

### Cue and Play

- Cue: `secondary` fill, "Cue" in `cueOn`, 16 semibold.
- Play: 22 px icon. Playing: `primaryTint` fill, `primary` pause icon. Stopped: `secondary` fill, `foreground` play icon.
- The cue-hold session in `_DeckCueControl` and end-of-track behaviour do not change.
- 1 px `border` between this area and the tools: above the row, or beside the round buttons.

### Mixer

No "Mixer" title. Columns, left to right:

- 2 decks: EQ A, volume A, meters, volume B, EQ B.
- 4 decks: EQ A, EQ B, volume A, volume B, meters, volume C, volume D, EQ C, EQ D. This is today's order.

| | 2 decks | 4 decks | 4 decks, narrow |
|---|---|---|---|
| Mixer width | 300 (276 without meters, 310 stereo) | 500 | 424 |
| EQ column | 60 | 58 | 48 |
| Volume column | 56 | 48 | 40 |
| Crossfader area | 64 high | 56 high | 56 high |

- The narrow four-deck mixer is used when the content row is under 1280 **(call)**. With four decks the width does not change with the meter setting; the columns stay centred **(call)**.
- Update `widthFor`, `mixerColumnWidth` and `mixerBleed` to these totals. There is no separate gutter any more.
- **Knob:** 44 dial under a 12 px muted label; 62 high in all, one every 78. The trail is `background`, the value arc a dark step of the deck colour, the pointer `deckInk`. When the column is too short the knobs scale down together, as today.
- **EQ column:** HI, MID, LOW, FLT. With stem EQ active: VOC, B/O, DRM, FLT, as today.
- **Volume column:** GAIN, then the fader, then a 36 px headphone button. Fader lane 6, grip 34 × 16, marks both sides, level filled in a dark step of the deck colour.
- **Meters:** segments 5 high, one every 6; 8 wide and 3 apart in mono; two of 5 wide and 1 apart per deck in stereo. They line up with the faders. Four-deck stereo uses two of 4 wide per deck, 1 apart, with 3 between decks **(call)**.

### Crossfader

- `secondary` background, with no line between it and the mixer.
- Under centre waveforms, where there is no mixer, it keeps its 1 px line on top.
- With 2 decks its height equals the Cue and Play area, so both start at the same line.
- Deck assignment buttons A and B are 44 round, 8 from the edges. Fader lane 6, grip 16 × 30.
- Assignment menus do not change.

### Dividers between areas

- Deck and mixer, deck and waveforms, deck and deck side by side: 1 px `border`.
- Waveforms and decks, decks and library, upper and lower deck: a 5 px strip, which is 1 px `border`, 3 px `secondary`, 1 px `border`. Where the strip meets the mixer it has no line on the mixer's side, so the mixer and strip read as one surface (see 0.1 `D5gjc`).
- Resizing by dragging still works on the strips that can be dragged today.

### Heights

`contentPreferredTwo` 410 and `contentPreferredFour` 560 do not change. With four decks, the upper deck is 278, the strip 5 and the lower deck 277. Floors, the waveform band and library docking rules do not change.

### States

Empty, loading, stopped-engine, drop-target and focus states keep today's behaviour, restyled with the tokens above. See 2.2 `jvODX` for empty decks.

## Constraints

- Audio, engine and transport rules in `AGENTS.md` apply. No host or FRB change is needed.
- Colours come from tokens. Light and dark themes and all five accent palettes must work.
- Shared sizes belong in the shared metrics, not in each widget.

## Verification

- Update the existing tests only where size or structure changed on purpose: `deck_*_test.dart`, `mixer_*_test.dart`, `rotary_knob_test.dart`, `fader_slider_test.dart`, `level_meter_test.dart`, `jog_ticks_test.dart`, `pad_*_test.dart`.
- New widget tests:
  - each of the four deck layouts at its frame size (582, 490, 306 and 300 wide), plus just above and below 480 wide and 340 high: no overflow, at text scale 1.0 and 1.3;
  - mirroring of B and D;
  - narrow options button: content, "+n", menu actions, key lock;
  - Sync labels and actions, including the master deck and long press;
  - selecting a loop length with and without an active loop;
  - crossfader height equals the transport height with 2 decks.
- Keep the tests that count rebuilds and that check hidden tools do not subscribe.
- Run `mise exec -- flutter analyze --no-fatal-infos`, `mise exec -- flutter test` and `mise exec -- dart format lib test integration_test` in `apps/gui-flutter`.
- Run the app and compare: 1641 × 1016 with 2 and 4 decks, 1024 × 768 with 4 decks, 932 × 430 with the Mobile preset, then each waveform position, mixer hidden, and each meter mode.
- Update the user docs in `apps/website/src/content/docs/users/decks/` and `mixer/`, `docs/deck-spec.md` and `DESIGN.md` where they describe the old look.

## Left to the builder

Widget and file boundaries, how the shared sizes are stored, the animation of toggles, and the order of work. A good order is mixer, deck frame and title row, tempo, tools, jog, then dividers.
