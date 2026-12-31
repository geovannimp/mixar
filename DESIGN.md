---
name: Mixar
description: Open-source DJ software — honest performance tools on warm bone and zinc neutrals with a teal live signal
colors:
  accent: "#0f766e"
  accent-hover: "#115e59"
  accent-tint: "#ccfbf1"
  on-accent: "#ffffff"
  destructive: "#dc2626"
  teal-50: "#f0fdfa"
  teal-100: "#ccfbf1"
  teal-400: "#2dd4bf"
  teal-600: "#0d9488"
  teal-950: "#042f2e"
  deck-a: "#0284c7"
  deck-b: "#e11d48"
  stem-drums: "#009e73"
  stem-bass: "#d55e00"
  stem-other: "#cc79a7"
  stem-vocals: "#56b4e9"
  bg: "#efeee9"
  bg-elevated: "#e6e3dc"
  bg-card: "#faf9f6"
  fg: "#1c1917"
  muted: "#57534e"
  border: "#d6d2c9"
  border-hover: "#b8b3a7"
  ghost: "#e3e0d8"
  ghost-strong: "#d9d5cb"
typography:
  display:
    fontFamily: '"Space Grotesk Variable", ui-serif, Georgia, serif'
    fontSize: "clamp(3rem, 6.1vw, 5.5rem)"
    fontWeight: 700
    lineHeight: 0.96
    letterSpacing: "-0.04em"
    fontFeature: '"ss01", "ss04", "case", "tnum", "zero"'
  headline:
    fontFamily: '"Space Grotesk Variable", ui-serif, Georgia, serif'
    fontSize: "clamp(2.75rem, 5vw, 4.5rem)"
    fontWeight: 700
    lineHeight: 0.96
    letterSpacing: "-0.04em"
    fontFeature: '"ss01", "ss04", "case", "tnum", "zero"'
  title:
    fontFamily: '"Space Grotesk Variable", ui-serif, Georgia, serif'
    fontSize: "1.375rem"
    fontWeight: 700
    lineHeight: 1.2
    fontFeature: '"ss01", "ss04", "case", "tnum", "zero"'
  body:
    fontFamily: '"Outfit Variable", ui-sans-serif, system-ui, sans-serif'
    fontSize: "1rem"
    fontWeight: 400
    lineHeight: 1.625
    fontFeature: '"ss01", "case", "tnum", "zero"'
  label:
    fontFamily: '"Outfit Variable", ui-sans-serif, system-ui, sans-serif'
    fontSize: "0.9375rem"
    fontWeight: 600
    lineHeight: 1.4
    fontFeature: '"ss01", "case", "tnum", "zero"'
  mono:
    fontFamily: '"Noto Sans Mono Variable", ui-monospace, monospace'
    fontSize: "0.875rem"
    fontWeight: 400
    lineHeight: 1.5
    fontFeature: '"tnum", "zero"'
rounded:
  none: "0"
  pad: "4px"
  card: "6px"
  panel: "12px"
  full: "9999px"
spacing:
  xs2: "2px"
  xs: "4px"
  sm: "6px"
  md: "8px"
  lg: "12px"
  xl: "16px"
  xl2: "24px"
  xl3: "32px"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-accent}"
    rounded: "{rounded.full}"
    height: "56px"
    padding: "0 28px"
    typography: "{typography.label}"
  button-primary-hover:
    backgroundColor: "{colors.accent-hover}"
    textColor: "{colors.on-accent}"
    rounded: "{rounded.full}"
  button-secondary:
    backgroundColor: "{colors.bg-card}"
    textColor: "{colors.fg}"
    rounded: "{rounded.full}"
    height: "56px"
    padding: "0 28px"
    typography: "{typography.label}"
  card:
    backgroundColor: "{colors.bg-card}"
    textColor: "{colors.fg}"
    rounded: "{rounded.card}"
    padding: "{spacing.xl2}"
  selected:
    backgroundColor: "{colors.accent-tint}"
    textColor: "{colors.accent}"
---

# Design System: Mixar

`docs/design/design.op` is the design file: every colour, component, app screen and website page, in dark and light mode. Edit it in OP Studio through the `mixar-design` skill. This document holds the rules behind it. **If the two disagree, the file wins**, and this document gets fixed.

**What is built.** In the app: the colours, the top bar, decks and mixer, library, the settings menu and settings page content, first-run setup, dialogs, the track editor and toasts. Not yet: the whole website, which still shows the earlier look (square buttons, the tablet hero, the ticker). For those, build to this document, not to what is on screen today.

## Overview

**Creative North Star: "The Open Deck"**

Mixar looks like what it is: open, performance-ready DJ software with nothing hidden behind a paywall. Neutrals are quiet: warm bone in light, zinc in dark. One accent marks what is on and what to do next. Deck colours say which deck you are touching. The app is dense but calm, with controls big enough to hit during a set. The website uses the same colours, buttons and real app screens, at poster size.

- **App** (`apps/gui-flutter`): `MixarTheme` tokens, with a `ShadTheme` bridge. The user picks light, dark or system, and one of five accents.
- **Website** (`apps/website`): generated CSS variables. Dark is the default; a stored choice always wins.

**Key characteristics:**

- Tonal layers and 1px lines separate areas. Shadows are rare.
- One accent. A filled accent button is the main action; a tint fill means "on" or "picked".
- Buttons, fields and selects are full pills. Panels and rows in the app are square.
- Every control height comes from five steps. Every gap comes from eight.
- Space Grotesk for titles, Outfit for everything else, tabular figures for numbers that change.
- Real app screens on the website, and plain block pictures inside the app. No stock art.

## Colors

The names in `design.op` are short. This is where each one lives in the code:

| Design                  | Dark             | Light            | App                                      | Website                     |
| ----------------------- | ---------------- | ---------------- | ---------------------------------------- | --------------------------- |
| `bg`                    | #09090B          | #EFEEE9          | `background`, `waveformBackground`       | `--bg`, `--wave-bg`         |
| `secondary`             | #121216          | #E6E3DC          | `secondary`, `muted`                     | `--bg-elevated`             |
| `card`                  | #18181C          | #FAF9F6          | `card`                                   | `--bg-card`                 |
| `border`                | #27272A          | #D6D2C9          | `border`                                 | `--border`                  |
| `line-hover`            | #6A6A70          | #B8B3A7          |                                          | `--border-hover`            |
| `field-raised`          | #232328          | #FAF9F6          | `fieldRaised`                            |                             |
| `fg`                    | #F4F4F5          | #1C1917          | `foreground`                             | `--text`                    |
| `muted`                 | #A1A1AA          | #57534E          | `mutedForeground`                        | `--text-muted`              |
| `primary`               | #2DD4BF          | #0F766E          | `primary`, `accent`                      | `--accent`                  |
| `primary-hover`         | #5EEAD4          | #115E59          | `primaryHover`                           | `--accent-hover`            |
| `on-primary`            | #042F2E          | #FFFFFF          | `primaryForeground`                      |                             |
| `tint`                  | #042F2E          | #CCFBF1          | `primaryTint`, `accentTint`, `selection` | `--accent-tint`             |
| `cue`, `cue-tint`       | #FCD34D, #451A03 | #B45309, #FEF3C7 | `cueOn`, `cueTint`                       |                             |
| `destructive`           | #FF6467          | #DC2626          | `destructive`                            |                             |
| `ghost`, `ghost-strong` | #1B1B20, #222228 | #E3E0D8, #D9D5CB |                                          | `--ghost`, `--ghost-strong` |

Watch two names. `muted` is **text** in the design file but a **surface** in the app. `line-strong` (strong lines, fader grips and knob faces), `faint` (disabled) and `slip` have no role of their own; they are palette steps.

### Surfaces

Three layers, in the same order in both themes: page (`bg`), chrome (`secondary`), panel (`card`). In the app, decks, panels and the title bar are `card`; the mixer, crossfader and dividers are `secondary`; waveforms, fader lanes, knob trails and the jog plate are `bg`, so they read as cut into the surface. Light never reaches pure white.

### Accent

- **Primary** is for the main action, links, focus and the text or icon of something that is on. Teal-700 is the lightest step that passes AA on bone (4.71:1).
- **Tint** is the solid fill behind anything on or picked.
- **On primary** is white in light and the accent's darkest step in dark, so a blue accent gets dark blue text.
- The user's accent (Teal, Blue, Violet, Orange, Pink) replaces every one of these in the app. Never assume teal there. The website is always teal.
- **Glow** (`glow`, `glow-end`) is the soft light behind a setup headline. In the app it is mixed from the current accent.

### Decks

| Deck      | Dark    | Light   |
| --------- | ------- | ------- |
| A, sky    | #38BDF8 | #0284C7 |
| B, rose   | #FB7185 | #E11D48 |
| C, amber  | #FBBF24 | #D97706 |
| D, violet | #A78BFA | #7C3AED |

They colour deck letters, BPM, knob pointers and value arcs, fader levels, waveform labels and history badges, through `faderAccentForDeck`. Filled levels use a darker step of the same colour. Fader grips and knob faces are neutral.

### Stems

Fixed slot colors for the four NI Stems, written into the `.stem.mp4` STEM atom by `crates/codec` (`stem_atom.rs::default_ni`) and mirrored as `--stem-*` tokens on the website. They are metadata, not themed accents: keep the hex values stable so generated Stems match the NI/stemgen defaults. Stem colors are semantic identifiers (like deck-a / deck-b), never page-level accents.

- **Drums** (#009e73): NI slot 1
- **Bass** (#d55e00): NI slot 2
- **Other** (#cc79a7): NI slot 3
- **Vocals** (#56b4e9): NI slot 4

### States

- **Cue** (amber): headphone cue, master crown and Cue text. **Slip** is blue. **Live** is green, for a running session only.
- **Destructive** (red): delete and errors.
- **Meters:** teal, then amber, then red.
- **Hot cues** have their own colour per pad: solid for the marker, a 20% wash for the fill, a readable step for the text.

### Token pipeline

Every colour in this document is authored once, in `tokens/` (DTCG JSON), and generated from there:

| Authored                                               | Generated                                            | Read by                                                                         |
| ------------------------------------------------------ | ---------------------------------------------------- | ------------------------------------------------------------------------------- |
| `tokens/primitives.json` — ten ladders, every step     | `apps/gui-flutter/lib/core/theme/mixar_palette.dart` | app widgets, `MixarAccentPalette` (Teal / Blue / Violet / Orange / Pink picker) |
| `tokens/semantic.json` — light + dark roles            | `apps/gui-flutter/lib/core/theme/mixar_colors.dart`  | `context.theme.colors`                                                          |
| `tokens/web.json` — website aliases and web-only roles | `apps/website/src/styles/tokens.css`                 | `global.css`, imported at the top                                               |

`npm run tokens:build` writes the three files; `npm run tokens:check` rebuilds and fails CI when the committed output and the tokens disagree. Edit the JSON, never the generated files — their headers say so.

A role that follows the accent the user picks must also be listed in `withAccentScale` in `packages/style-generator/dart.mjs`: `primary`, `primaryForeground`, `primaryHover`, `primaryTint`, `primaryDim`, `accent`, `accentTint` and `selection`.

What stays authored by hand: `MixarColors.hover()` / `disable()` / `withAccentScale` behaviour, the website's `@theme inline` Tailwind bridge, `.band-teal`'s variable remap, gradients, `color-mix()` values, shadows, and the `--stem-*` hexes (owned by `crates/codec` so generated Stems match NI defaults). DTCG cannot express most of those, and duplicating them would recreate the drift this pipeline removes.

### Named Rules

**The Solid Palette Rule.** Fills, icons and lines come from named steps. Don't blend a brand colour over a surface to invent a new one. See-through colours are only for scrims, meters, the playhead, hot-cue washes, press areas and search matches, and they come from the design file. There is no emerald or green brand scale.

**The One Signal Rule.** One filled accent button per view or section. Deck colours are labels, never page accents.

**The Honest Status Rule.** Planned things look planned: a "Planned" tag and no download button. Pre-release builds say so next to the download.

## Typography

**Titles:** Space Grotesk. **Everything else:** Outfit. **Mono:** Noto Sans Mono, for times, technical values and code.

### Website

| Role                       | Computer                 | Phone                    |
| -------------------------- | ------------------------ | ------------------------ |
| Section title, home        | 88                       | 48                       |
| Page title, other pages    | 112                      | 60                       |
| Article title              | 72                       | 52                       |
| Section title, other pages | 72 (developer guides 56) | 44 (developer guides 40) |
| Heading in an article      | 34                       | 28                       |
| Article text               | 18, line height 1.65     | 17                       |
| Body on the home page      | 16 to 20                 | 15 to 18                 |

Titles are weight 700, line height 0.96, letter spacing -0.04em. Titles shrink between 1440 and 1024; body text does not.

### App

Seven sizes, and no others: 10, 12, 14, 16, 18, 20, 22 (`text-xs2` to `text-xl2`). **14 is the normal size**; 12 is for small labels and 10 only for the tightest ones. The setup headline (44) is the one exception. Use `theme.typography` (`MixarFonts`, `lib/core/theme/app_typography.dart`), not typed sizes.

### Named Rules

**The Stable Numbers Rule.** Any value that changes during a set uses tabular figures: `font-mono` on the web, `FontFeature.tabularFigures()` in Flutter.

## Sizes

App components take their height from a step and stretch to the width they are given. Don't type a new number; pick the nearest step.

| `MixarSizes` | Height | Side padding | Used for                         | Icon |
| ------------ | ------ | ------------ | -------------------------------- | ---- |
| `xs`         | 24     | 8            | Small tags                       | 14   |
| `sm`         | 32     | 10           | Deck toggles, key lock, Sync     | 16   |
| `md`         | 36     | 12           | Fields, selects, desktop buttons | 18   |
| `lg`         | 44     | 14           | Phone fields, library rail       | 18   |
| `xl`         | 48     | 16           | Cue, Play, loop buttons          | 20   |

Play and Pause icons are 24.

- **Rows:** 48 compact tracks, 56 track details and settings, 64 cards and settings with a note, 72 phone tracks and sessions, 80 large sessions. Every row in one list has the same height.
- **Gaps and padding:** 2, 4, 6, 8, 12, 16, 24, 32.
- **Press area:** a control may look smaller than it presses. On touch, 48 high; on the website, at least 44. Areas in one row meet in the middle of the gap and never overlap.

In `design.op`, colours, fonts, some text sizes, gaps, radius and some padding use variables. Heights, icon sizes and most side paddings are plain numbers: OP Studio does not keep variables for them.

## Layout

### App

- Minimum window 1024 × 768, default 1280 × 800.
- **Title bar:** 40 high in a desktop window, 48 on a phone or tablet. Its buttons look 32 or 36 and press the full height.
- **Booth:** waveforms, then decks around the mixer, then the library. Two decks: A, mixer, B. Four: A over C, mixer, B over D.
- **Mirroring:** decks B and D mirror A and C. The tempo rail is next to the mixer, the tool rail on the far side, and Play is always nearer the mixer than Cue. Title rows are not mirrored.
- **A deck decides from its own size**, not from the window: 480 wide or more gets a vertical tempo rail, less gets a horizontal bar.
- **Mixer order with four decks:** EQ A, EQ B, volume A, volume B, meters, volume C, volume D, EQ C, EQ D.
- **Dividers:** one 1px line between neighbours; a 5px strip where an area can be resized.
- **Library:** a source rail, a source pane and the tracks from 1024 wide; two pages, list then content, below it.
- **Settings:** a menu beside one centred column, at most 760 wide. Below 640, two pages.
- **Setup:** centred. Headline, one line of text, picture cards, then Back, progress and Continue at the bottom.

### Website

- Content is up to 1360 wide, centred, with 40 at the sides. Phone layout below 1024: up to 560 wide, 20 at the sides. Section backgrounds fill the window. Header and footer keep the same width on every page.
- **Home:** the hero shows the app in one window, which comes apart into four numbered parts while you scroll. Then the pad modes, two or four decks, stems, library, small screens, price, download and ways to help.
- **Docs:** menu 260, text 720, "On this page" 220 from 1280 wide. Below that "On this page" is a button, and below 1024 the menu is too. Articles stay calm: no stars, no large pictures.
- **Page not found:** "Silence", over a full-width waveform with nothing on it.

## Elevation & Depth

Depth comes from the three surface layers and 1px lines. Shadows appear only under the app's floating parts and the decks on the home page, and under menus, dialogs and toasts that float over the app. Cards and panels never have one.

## Shapes

| Radius    | Where                                                                                                         |
| --------- | ------------------------------------------------------------------------------------------------------------- |
| Full pill | Buttons, fields, selects, switches, joined choices, deck toggles, Cue and Play, fader tracks, tags            |
| 12        | Dialogs, toasts, pop-up menus, setup cards, the top corners of an undecorated Linux window (0 when maximized) |
| 6         | Website cards and pictures                                                                                    |
| 4         | Performance pads, fader grips, waveform deck labels                                                           |
| 0         | Everything else in the app: decks, panels, settings groups, library rows and cards, covers, tooltips          |

Lines are 1px. In the app the radii come from `MixarBorderRadius` in `lib/core/theme/mixar_style.dart`. Icons are Lucide on both surfaces.

## Components

### Icons

Use an instance from the Icons page in `design.op`; it uses one `Icon / <name>` component for every icon. To swap one, point it at another `Icon / <name>` component. To add a new icon, draw its outline with `docs/design/lucide-path.py` and add it to the Icons page first.

### Buttons

| Kind         | Rest                                     | Pointed at           |
| ------------ | ---------------------------------------- | -------------------- |
| Main         | `primary` fill, `on-primary` text        | `primary-hover` fill |
| Other        | 1px `border`; `card` fill on the website | `line-hover` line    |
| On or picked | `tint` fill, `primary` text or icon      |                      |
| Disabled     | `faint` text, no fill change             |                      |

Website buttons are 56 high in sections, 44 or 48 in tight places. Focus is a 3px `primary` outline, 3px away. Icon buttons are round and always have a tooltip and an accessible name.

### Deck and mixer

- **Tools:** Pads, Loop, Grid, Jog, in that order, on a rail of round buttons.
- **Deck options:** crown, Q, S, ST and FX in one joined pill. A narrow deck shows one button with the options that are on.
- **Sync:** outlined when off; `tint` with "Tempo" or "Beat" when on; dimmed on the master deck.
- **Pads:** four by two, 8 apart, 1px line, 4 radius. The pad's own colour appears only when something is saved or on.
- **Knob:** 44 dial under a 12px `muted` label. **Fader:** lane 6 wide, grip 34 × 16, marks on both sides.

### Library

Compact rows (48), Comfortable rows (56, or 72 on a phone) and Cards (64). BPM and key keep fixed places at the right, so they line up between tracks. When space is short, details go first, then the artist is cut.

### Settings

- **Settings:** Page background `background`, panels `card`, menu `secondary`; the 60px page header is gone and the 24px Space Grotesk section title (28 from top) and 14px muted description scroll in a centred column at most 760 wide, 24 from the sides (16 under 640), 24 above the first panel. Panels are square, 1px `border`, 12 apart, one topic each with the topic's control at the right and its options as rows below (not indented; hidden while the topic switch is off with the opening animation). Rows have 16 side padding: topic rows 64 with description / 56 without, option rows 52; text left, control right, and a control wider than half the row moves below the text under 560 (switches stay trailing). Controls use 36-high pills (44 on touch): select 220/300 wide, switch 42×24 with `primary` track, joined 2–4 choice pill with `primaryTint` selection, 240 slider with right value, stepper, 26 accent circles in 36 targets with a 2px `foreground` ring, outlined/primary buttons; visible fields stays a checkbox grid (3 columns, 2 under 560). The menu is 232 open with a 1px right line, 56 collapsed to a round icon rail, grouped General / Playing / Sound and devices / Music with pill rows 36 desktop / 44 touch, `primaryTint` selected, edge collapse button (44 press area) or rail expand button, session-only choice, 200ms or reduced-motion animation, starting collapsed under 900 wide or 480 high. Under 640 Settings is two pages: a list with the 44-high full-width search field (12 margins) over the grouped 48-high menu rows with no selected section, and a full-width section; the title-bar back says `Settings` (back to the list) or `Booth`, ellipsizing to stay clear of the centred pages menu at narrow widths, and system back matches; a deep link opens its section and back goes to the list. The title-bar search field (only ≥640) is a pill 220×32 in the 40 bar / 36 in the 48 bar, `fieldRaised` fill, `border`/`primary` outline, `search` icon, “Search settings”, desktop Ctrl F / ⌘F hint, clear button, Esc clears then leaves; it shrinks to 140 before shifting the centred pages menu. With text, results replace the section: “{count} results”, “From {n} sections, for “{query}””, section headings with matching rows in panels, highlight `primary` on a `primaryTint` wash, menu limited to matching sections with right-aligned counts (icons only collapsed), section-name matches show whole sections, row-name matches outrank descriptions/terms and fuzzy fallback, topic matches open and count options, option matches show the topic only as context, no matches shows “No matching settings” and the query; controls edit the same draft, choosing a menu section opens it and clears search, clearing returns to the prior section. Unsaved changes float in a 60-high pill 20 above the bottom, as wide as the content column, `MixarZinc.s800` dark / `card` light with a 1px outline; left shows “1 unsaved change” / “{count} unsaved changes”, right **Discard** outlined and **Save** `primary` (both disabled with **Saving…** while saving); when saving restarts the engine a second line reads “Saving restarts the audio engine.” in `cueOn` and the action reads **Save and restart**; under 560 text stacks above two equal buttons; 200ms slide or reduced motion, live-region announcement, 100 extra bottom content space (growing to the measured bar height plus a gap when stacked) so the last setting stays clear, and existing leave/deck-count dialogs, toasts and external-save adoption stay. **Curves** stays hidden

### Setup

- **Choice card:** a picture over a name and one line. Picked: `primary` outline, `tint` fill and a check mark. In a narrow window each card becomes a row with a small picture.
- **Pictures** are plain blocks, never screenshots. Waveforms are a few gray bars. Only buttons, faders and the selected track use the accent. A controller is three gray icons, `disc-3`, `sliders-vertical`, `disc-3`, for every model.
- **Main choice first.** When libraries are found, they are the two large cards and the music folder is a smaller button below.
- **Progress** is dots only: 8 wide, the current one 32. No names, no numbers, not clickable. Screen readers hear "Step 3 of 5".
- **Language** is a named, accent-coloured button in the title bar on every step.
- **Tips are not cards.** Text you can't click has no card, outline or hover.

### Shipped measurements

How the built booth and library measure today. Where `design.op` now uses a step from Sizes instead (tool buttons 36, Loop and Grid buttons 48), move to that step when you next change the part.

- **Layout:** Two-deck layout: Deck A | Mixer | Deck B; four-deck layout stacks A/C at left and B/D at right (`deck_grid.dart`). The mixer is a `secondary` surface with no title: 300px wide with two decks (276 without meters, 310 stereo), 500px with four decks, and 424px with four decks on a content row under 1280. Column order for two decks is EQ A | volume A | meters | volume B | EQ B; four decks run EQ/filter A+B | gain/volumes A+B | meters | gain/volumes C+D | EQ/filter C+D. EQ columns are 60/58/48px and volume columns 56/48/40px; gain knobs sit above volume faders without deck-letter labels. A 1px border on each deck card separates decks from the mixer; 5px strips (1px border, 3px secondary, 1px border) separate the waveform band, deck row and library, omitting the line on the mixer side, and stacked deck pairs split 278/5/277 inside the 560px four-deck row. The crossfader sits on the same `secondary` surface with no dividing rule; under a centre waveform it keeps a 1px top line. Crossfader endpoint A/B labels open deck-assignment checklists; unchecked decks use Thru. Narrow decks show the active deck options in one content-sized 28px button (a sliders icon when none are on) that never scrolls the title row sideways; when space runs out it shows the options that fit and then +n, opening a 290px options menu. Custom 40px header; undecorated Linux desktop windows keep a 12px top-corner clip (`kDesktopWindowRadius`) so the compositor shadow matches — maximized drops to 0.
- **Header:** 40px on desktop windows and 48px on touch, card token with the hairline underside; the pages title is centred — wordmark plus the open page's name (`Mixar Booth`) — and pressing it opens a dropdown of every page; the leading corner holds the **Levels** pill (volume icon + 47×13 stereo master meter) on the booth and any page but the booth keeps `← Booth` there (a narrow Settings section shows `← Settings` to return to the Settings list), which leaves with a 180ms slide-left fade when the page changes; the trailing side, 8 apart, holds the **Beat FX** pill group (FX on/off and the effect/beat/level-ring settings opener), the **Library** toggle on the mixer, and the window controls where they exist; on the booth the pills are 32px tall on desktop and 36px on touch while their press target spans the whole bar; macOS keeps its traffic lights in the leading corner, left of the Levels slot. Narrow space never lets buttons touch the centred title: the level percentage, beat length, Library text (icon and semantic label stay), and Levels meter drop in that order, and an impossible width hides Beat FX before anything overlaps. **Levels** and **Beat FX** open non-modal 360px panels (12px radius, 1px border, 6px below the bar, inside the window, scrolling when short) — Levels under its button, Beat FX 8px from the trailing edge — with one open at a time, outside press or Escape to close, keyboard-open focus moved into the panel and restored to its trigger, and library/pages opening closing both
- **Deck chrome:** Deck cards use the `card` surface edge to edge, with a title row whose cover fills the row height (64/44 wide tall/short, 48/44 narrow tall/short) and an 18px eject icon in a press area up to 32px. Wide decks join the five deck options (crown, Q, S, ST, FX) into one 200 × 32 pill (164 × 32 when short) with a 64 × 32 key lock pill beside it; when a wide deck is squeezed the controls fit-scale down so the title keeps its 56px floor. Narrow decks collapse them into a content-sized 28px options button with a 48px press target on every narrow layout (the hit region spans the full 48px, extending 4px into the overview on the 44px short title row while the pill stays centred in the row) showing active options plus a chevron (or `slidersHorizontal`) that opens the 290px, dialog-radius (12px) menu. The overview strip uses `background` with remaining time (Noto Sans Mono 14px, 84/64px) on the left and muted total time (48px, hidden narrow) on the right. Wide decks carry a full-height tempo rail on the mixer side (88/80px wide), narrow decks a 40/36px horizontal bar under the overview; the Sync button reads Sync/Tempo/Beat and is disabled dim Sync on the master deck, with no `Master` text in the tempo chrome. Cue uses the `secondary` fill and `cueOn` 16px semibold text; Play uses a 22px icon on `primaryTint` while playing or `secondary` stopped, both as pills in a row or round tiles beside the performance panel. Decks B and D mirror tempo, tool rail and round transport; title row and overview never mirror
- **Panels:** The deck card is the panel; performance controls sit on the `card` surface without a second plate. Grouped controls (joined options, mode select, Cue, stopped Play, loop lengths) use the `secondary` fill with a 1px `border`; outlined loop actions (Set in / Set out / Loop) take a transparent fill with the same border, while selected controls (the current length or active Loop) take `primaryTint` with `primary` ink and no stroke
- **Deck tool rail and tools:** four round buttons — Pads, Loop, Grid, Jog — carry 18px icons and are evenly spaced over the panel height (40/40/40/34px buttons in 48/40/40/34px rails); selected is `primaryTint` with a `primary` icon, unselected is transparent with a muted icon. The Loop tool lays its six 1/2/4/8/16/32 length buttons over Set in / Set out / Loop on wide decks (52px rows, 8px gaps) and in three 48px rows with 6px gaps on narrow decks (In / Out / Loop), with the current length highlighted and Set in keeping its pending lit fill. The Grid tool draws two captioned pill rows (12px muted captions) 48px high with 56px end buttons — Tempo (minus, editable BPM field with scroll/Shift steps, plus) and Alignment (arrowLeft, Set downbeat, arrowRight, with 1px inner rules) — capped at 420px wide; short panes drop captions before shrinking rows, and below the 24px row floor the panel scrolls. The Jog is neutral: plate on `background`, 48 near-edge ticks (5° each, 2.5° gaps, 10% radius thick) with elapsed `foreground` and rest `MixarZinc.s700` dark / `s300` light, a turning cover at 78% diameter (plain disc without artwork), a `background` spindle and turning `foreground` marker, and a touched `foreground` outline; no deck colour appears anywhere on it
- **Performance pads:** the eight-pad grid expands to fill its pane — four columns by two rows, non-square, with 8px gaps. The grid shares the mode select's inset on the sides and below the grid (8px on wide decks, 6px on narrow decks), with the same inset below the select; short panes keep 24px rows and scroll, and an ultra-narrow pane shrinks the horizontal gaps so four columns always fit. The mode select uses the deck layout height (36/32/32/28px) with 14px horizontal padding; the `settings2` button (18px muted icon, transparent circle) sits beside it only for Sample, Keys and Shift, and otherwise the select spans the full width. Each pad paints its own 1px hairline outline with a 4px corner, and the grid paints no shared seams. Cue/stem colour lives in the dot, the pressed fill, and the lit stem fill.
- **Library panel:** A fixed source rail (Collections, Drive, History) sits outside the split — 56 px wide with 40 px round buttons in the dock, 64 px with 48 px buttons in a narrow list. Source panes use `secondary`; content panes, toolbars, rows and cards use `card`; the rail and filter field use `background`; dividers use `border`; selected rows, cards, rail sources and layout segments use the primary tint. Dock headers are 48 px, narrow content headers 64 px plus a 56 px filter band, and 36/40 px controls keep a 48 px press area. Row layouts are Compact (48 px), Comfortable (56 px dock / 72 px narrow) and Cards (64 px grid, 8 px gap, 320 px minimum column); manual-order handles are 48 px wide and cards cannot be reordered.
- **Control faces:** Dark theme uses `MixarZinc.s700` for the rotary and fader grip faces; light theme uses the warm `theme.rotaryFace` blend for rotary knobs and zinc-400 for the fader grip plate
- **Deck options menu:** The narrow deck options menu is its own 290px panel with dialog-token corners (`theme.style.borderRadius.dialog`, 12px), a `secondary` fill and six 48px rows (Master, Quantize, Slip, Stem EQ, FX, Key lock) with check marks; it stays open while options change, moves keyboard focus into its first row, supports arrow/Tab navigation and Enter/Space activation, and closes on Escape returning focus to the options button

### Dialogs

Four shapes. The question, small dialog and large dialog are drawn by `MixarDialog` and its shell; the side drawer is its own route and panel that shares the surface, chrome and behaviour rules below:

| Shape | For | Computer | Phone (window under 768, `mixarDialogBreakpoint`) |
| --- | --- | --- | --- |
| Question | Yes or no, delete, unsaved changes | 400 wide | Bottom sheet |
| Small dialog | One to five fields or choices | 480 wide | Bottom sheet |
| Large dialog | Smart playlist | 880 wide, at most 80% of the window's height; under 928 it keeps 24 at the sides | Full-height sheet that stops 48 under the top |
| Side drawer | Track editor | 400 wide on the right, from the top bar to the bottom | The same full-height sheet, coming from the bottom |

- **Surface:** `card`, 1px `border`, radius 12 and the soft shadow that floats over the app. A sheet rounds only its top corners. The drawer has square corners and one line on its left.
- **Scrim:** dialogs dim the app behind them with 50% black in both modes, not over the top bar (`dialog-scrim` in `design.op`, `kMixarDialogScrimColor` in the app; no token because only the app uses it). Behind the drawer there is nothing: the library stays usable.
- **Chrome:** title Space Grotesk 20, an optional muted 14 line under it, and a 36 close button at the right. Side padding is 24, or 16 on a phone; fields are 16 apart with their label above. The middle scrolls; top and bottom stay in place, and a line appears above the buttons only when there is more to scroll.
- **Buttons:** 36 high, right-aligned, 8 apart; on a phone 48 high and sharing the full width. The main button is a verb and its object, never "OK", "Yes" or "Submit". Only a button that deletes or replaces is `destructive`.
- **Behaviour:** focus starts in the first field, or on Cancel in a question that deletes; Tab stays inside, Enter presses the main button, Esc closes and focus returns. The track editor and a dialog with changes ask "Discard changes?" with "Keep editing" and "Discard"; small dialogs just close. Nothing in a dialog stops the decks, and controller input keeps working. With reduced motion, dialogs, sheets and the drawer only fade.

### Menus and messages

- **Menus:** anchored dropdowns, the mobile dialog and select menus share one row height, 44 (`kMixarMenuRowHeight`), with lines between choices. A dropdown never grows past 80% of the window; it scrolls instead.
- **Select menus:** Closed controls wear the full pill. Opening joins the trigger and list into one card — the trigger keeps the closed pill on its outer end and squares off at the join, the menu's side strokes align with the trigger's, and the menu rounds only its outer end on the 12px dialog token (`selectTheme` / `popoverTheme`, flush anchor, no stroke at the join; the trigger's join-side border draws the divider). Choices are the shared 44px menu band with hairlines and a dark-grey hover; the active choice keeps the card and takes accent ink on its label and trailing check, not a filled row. The list reveals by clipping from the join edge with a short fade — a downward menu reveals downward, an upward menu reveals upward (`selectTheme.effects` in `shadThemeFromMixar`)
- **Tooltips:** `AppTooltip`, square, `card` fill, 1px `border`.
- **Toasts:** `showMixarToast`: `card` cards in the bottom-right corner, 1px `border`, 12 radius and the dialog shadow, 300 to 420 wide (full width with 16 at the sides on a phone). A round icon in the kind's colour (message, success, warning, error), the title, an optional line under it and a close button; only the icon has colour, with no wash. A question is the same card with its buttons at the bottom right and **Remember** on its own line above them, and a warning is plain text with an icon. They close after 5 seconds, wait while the pointer is on them, and a question stays until it is answered; new ones appear nearest the corner and push the others up. With the track editor open they move left of the drawer, and on a phone above a sheet's buttons. Errors stay in an open dialog or drawer; a toast is for work with no open dialog.

### Website cards

`card` or `secondary` fill, 1px `border`, 6 radius, 24 padding. When a whole card is a link, its line brightens on hover. Very large quiet numbers (`ghost`) may sit behind a section; they are decoration and hidden from screen readers.

### Motion

Motion explains a change or follows the user's hand. Nothing in the booth moves for decoration.

**Reference:** `docs/design/design.op` in OP Studio is the only motion reference. Every website section moves there, except docs articles, the docs menu and docs search, which stay still. The two boards on "Website · Moving parts" play on demand: "2.1 to 2.5 · The app comes apart" (`n207`, clip `scroll`, 2100 ms; 1 ms is 1 px of scroll) and "2.6 to 2.7 · Two decks become four" (`n180`, clips `to-four` and `to-two`). The home page scroll (the app tilts and comes apart with the scrollbar, both ways) never plays by itself. Only `transform` and `opacity` move. Exact per-section timings are in `docs/superpowers/specs/2026-12-27-website-motion-design.md`.

| Website motion    |                                                                                                                                                                                                                         |
| ----------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Beat              | Every loop counts in beats of 600 ms (100 BPM)                                                                                                                                                                          |
| Entrance          | Once per visit, when a quarter of the section is visible. 600 ms, `cubic-bezier(.3, .9, .3, 1)`                                                                                                                         |
| Distance          | 24 px, or 12 px on a phone. Pictures from the side: 80 px, or 24 px on a phone                                                                                                                                          |
| One after another | 80 ms between items, and at most 6 steps                                                                                                                                                                                |
| Loops             | Start after the entrance, except stars and floating icons, which move from the start. Stop when the section leaves the screen or the browser tab is hidden. Exact starts and exceptions: see the motion spec, Home page |
| What may change   | Only `transform` and `opacity`. A colour change is a second layer that fades in. Nothing changes the page's height                                                                                                      |
| Flashing          | Nothing lights up more than twice a second                                                                                                                                                                              |
| Visitor first     | When a visitor uses a section's control, its demo stops and does not start again until the page is reloaded. Choosing another pad mode is not using the control: that mode starts its own round                         |

- **Pause button:** in the header, next to the theme button, shows Lucide `pause` with the label "Pause motion", and `play` with "Play motion" while paused. On a phone it is before the menu button. It stops every loop at once, with the stems demo, the stars and the icons, and entrances no longer play. The choice is remembered. Two things carry on, because the visitor controls them: the app coming apart with the scroll, and the stem track once they press Play. With reduced motion the button is hidden.
- **Two or four decks:** 0.6 s, `cubic-bezier(.3, .9, .3, 1)`; C and D fade over 0.35 s.
- **Page navigation (view transitions):** The Astro `ClientRouter` swaps pages without a reload. The header (`site-header`) and the docs menu (`docs-menu`) are named layers that hold still while the page body changes; the body exits with a 220ms fade and an 8px lift and enters on a 300ms expo curve with the site's 16px reveal distance, so the two layers overlap and the page never dips through the background. Forward navigation rises into place; back navigation settles down from above (Astro's `data-astro-transition` on `<html>`). Under `prefers-reduced-motion` the swap is a 120/160ms crossfade with no translation or scale. Styles live in `apps/website/src/styles/view-transitions.css`.
- **App:** menus and bars open in 160 to 200 ms. Setup dots grow and shrink as you move on; the words on Welcome drift slowly.
- **Page not found:** the empty waveform scrolls slowly and never makes a sound.
- **Reduced motion:** everything above is instant or stands still, except the page crossfade. On the website nothing enters, loops or drifts; the page looks like the still frames. Without JavaScript the same, and all content is visible: content is hidden for an entrance only after the script has started. The page must make sense without JavaScript.

## Do's and Don'ts

### Do:

- **Do** start from a component in `design.op`, and check dark and light mode. In the app, also check an accent that isn't teal.
- **Do** use tokens: `context.theme` in Flutter, CSS variables on the website.
- **Do** read colors from `context.theme` in Flutter. Shared themed colours are generated (see Token pipeline); the `stem-*` hexes in the front matter are codec metadata and stay hand-authored. Deck identity comes from `deckTone(accent)` (`core/theme/deck_accent.dart`), which returns the whole 11-step tone; pick the rung at the call site — `textColorStep(tone, brightness)` for text, badges and knob arcs (400 dark / 800 light — the 600 rungs of sky and amber fail AA on bone), `primaryHover` for primary button hover. A fader picks its own rungs from the same tone — grip line `s400` dark / `s300` light, lane tint and level fill `s900` dark / `s300` light — and keeps that pair private to `fader_slider.dart`, so a control can tune its steps without moving the labels. Grip plates are `MixarZinc.s700` in dark and zinc-400 in light; rotary faces use `theme.rotaryFace`.
- **Do** keep one main button per view.
- **Do** say in one line what a choice does, in plain words.
- **Do** say why data is collected wherever you ask for it.
- **Do** use real app screens on the website, with made-up tracks and artists.

### Don't:

- **Don't** type a height, gap or text size that isn't a step in Sizes or Typography.
- **Don't** add a radius that isn't in the Shapes table.
- **Don't** make something look clickable when it isn't.
- **Don't** put shadows on cards, or deck colours on page accents.
- **Don't** use color alone to show a state; add text, an icon or a shape.
- **Don't** fabricate social proof, star counts or platforms that can't be downloaded.
- **Don't** number the website's sections or add tickers.
