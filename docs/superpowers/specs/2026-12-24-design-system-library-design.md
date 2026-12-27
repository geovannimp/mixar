# Mixar design system — Design

Items marked **(call)** were decided while writing this document, not by Geovanni.

## Intent

`docs/design/design.op` is Mixar's design system and the one design file from now on. It holds the colours, components, app screens and website. When a button, fader or deck changes, every screen that uses it changes too.

## Today

| | App (`mixar-redesign.pen`) | Website (`mixar-website.pen`) |
|---|---|---|
| Layers | about 13,600 | about 3,900 |
| Components | none | none |
| Themes | dark only | light and dark |
| Colours | 16 variables, plus many fixed values | 8 variables, plus some fixed values |

The copies are consistent, so they convert well. All 36 Play buttons have one structure, and so do the 36 Sync buttons, 36 tempo faders and 36 tool rails. The 192 pads have three, and the 140 knob dials have two. They mostly differ in size.

The website shows app screens as pictures. They came from a temporary light copy of the app file, which is not in the repository, so nobody else can export them again.

## Goals

- One source for each colour, text style, size and component.
- Editing a component updates every use, in the app and the website.
- Every component and screen works in light and dark.
- Someone new can find a component, see its states, and know which code it matches.
- The website's app pictures can be exported again from the app screens.

## Non-goals

- Changing the approved look. This changes how the files are built, not the design.
- Changing app or website code, or generating code from the design.
- New screens. The docs pages and the settings sections that are not drawn come later, built from the library.

## Anti-goals

- A library that is only a picture of components while the screens keep their own copies.
- Components so flexible that nobody can tell which version to use.

## Approaches

| | Trade-off |
|---|---|
| **One new file with everything (chosen by Geovanni)** | One place to look, no library to import. The file is larger |
| A library file, imported by separate app and website files | Smaller files, but only a person can import a library, and three files must stay together |
| Move to Penpot | More mature design system tools, but the design would live outside the repository and the approved screens would need redrawing |

## Files

`docs/design/design.op` is new and becomes the reference. `mixar-redesign.pen` and `mixar-website.pen` are the approved sources it is copied from. They were removed on 25 December 2026 and are in the git history.

Frame numbers and ids may change. The specs are updated later.

## Design system

### Variables

- Colours come from `tokens/primitives.json`, `tokens/semantic.json` and `tokens/web.json`, in light and dark. The variables keep the short names the design files use, such as `bg`, `card` and `deck-a` **(call)**. A table in the file gives the code name of each.
- The code decides the value. Where a drawing and a token differ, list the difference and ask. Do not silently change either.
- A fixed colour used for one purpose in several places becomes a variable, such as the pad outline (`#3F3F46`, about 2,360 uses). Hot cue and track colours are content, but also need a light and a dark value.
- Numbers: control heights 24, 32, 36, 44 and 48, matching `MixarSizes`; radii 4 for pads, 6 for website cards, 12 for panels, and full pills; the spacing steps already in use.
- Fonts: Outfit, Space Grotesk and Noto Sans Mono.

### Components

Four levels. Each may only use the levels above it.

1. **Basics:** button, icon button, switch, select, tag, menu row, tab, search field, card.
2. **Controls:** pad, knob, volume fader, tempo fader, crossfader, Play, Cue, Sync, deck options, key lock, tool rail, meters, waveform.
3. **Parts:** track header, pad grid, loop, grid and jog tools, mixer channel, top bar, source rail, track row in its layouts, session row, settings row, settings menu.
4. **Sections:** deck, mixer, library dock, library drawer; website header, footer, stem row, download card, contribute card.

Rules:

- **Sizes and states are variants**, with the same property names everywhere: `size`, `state`, `on` **(call)**. A state is drawn only if the app or website has it.
- **Deck colour** uses the variables `$deck-a` to `$deck-d` (and their `-dim` values) on each deck's layer or component **(call)**. Variants cover size, state and kind.
- **Text and pictures** are changed on each use. Everything else follows the component.
- **Make a component** when something appears at least three times, or is used by both the app and the website **(call)**. Spec pages, notes and one-off layouts stay plain.
- Names are plain and grouped, such as `Deck / Play`. A component that exists in code gives its widget or file name in its description.

### Pages

Start here, Colours, text and sizes, Basics, Controls, Parts, Sections, then the app pages (whole app, top bar, decks and mixer, library, settings) and the website pages. "Start here" explains how to use, change and add a component, in one screen of text.

## App screens

- Rebuild every approved screen from the components.
- Every screen works in both themes. Each screen has one frame; switching the file's `mode` setting shows dark and light.
- Website pictures come from those screen frames, exported in both modes by `docs/design/refresh-website-pictures.py`, and embedded in the website page frames (`--embed` updates those copies through OP Studio).
- Use the made-up tracks, artists and collections from the website, instead of the real library shown today. The repository is public.
- Replace the sketched waveforms with the ones computed from the demo track.

## Website

- Rebuild the header, footer, buttons, cards, stem rows and download cards from the components, in both themes.
- App screens stay as pictures, because no way was found to show a component smaller than its real size.
- A table on the "Start here" page lists each picture, the app screen it comes from, and its crop. This is what an implementer uses to export them.
- Remove scroll steps 2, 3 and 4 and their pictures. The motion reference already shows them. Update the website spec **(call)**.

## Order of work

1. **Trial.** The variables, Play, Cue, the pad, the website button and one deck, used on one app screen and one website section. Prove that one change reaches both, and that both themes and the deck colours work. **Stop and show the result before going on.** If it fails, return to this document.
2. All basics and controls.
3. Parts and sections.
4. App screens, one page at a time: whole app, top bar, decks and mixer, library, settings.
5. Website, then the new pictures.
6. "Start here", then update the specs, `DESIGN.md` and `AGENTS.md` to point to `design.op`, and remove the two old files.

Everything goes into PR #867, one commit per step.

## Verification

- Export every approved frame from the old files, and its rebuilt version, and compare the two. Only the tracks, waveforms and listed colour fixes may differ. Show Geovanni anything else.
- No fixed colour is left in the components or the screens, except content such as cover art.
- Change one component of each level and check that the app and website screens follow, then undo it.
- Look at every component in light and dark.
- No real artist, track or collection name is left in the file.
- The file opens again after saving, with no missing picture.

## Left to the builder

The exact list of components, how layers are arranged inside them, and the order inside each step.

## Sizes

Added 25 December 2026. App components no longer have their own numbers. The full list is in `design.op`, on the page "Colours, text and sizes".

- **Control height:** 24, 32, 36, 44 or 48. These are `MixarSizes` in the code. The round Cue and Play buttons on small decks are 64.
- **Row height:** 48, 56, 64, 72 or 80.
- **Side padding of a control:** 8, 10, 12, 14 or 16, one for each control height. This is `mixarFieldHorizontalInset` in the code.
- **Gaps and padding:** 2, 4, 6, 8, 12, 16, 24 or 32. The code has no names for these yet.
- **Text:** 10, 12, 14, 16, 18, 20 or 22.
- **Width:** a component fills the space it is given. Faders, meters, waveforms, pads and rows stretch.

OP Studio can use a variable for gaps, some padding and some text sizes, but not for width or height. So heights are plain numbers that must match the list.

What changed in the approved screens. Where an older app spec has another number, `design.op` is right:

| Part | Before | Now |
| --- | --- | --- |
| Cue and Play, two decks | 50 | 48 |
| Cue and Play, phone | 40 | 44 |
| Cue and Play, round | 68 | 64 |
| Tool rail buttons in two decks | 40 | 36 |
| Loop and Grid tool buttons | 52 | 48 |
| Overview in four decks | 28 | 32 |
| Library rail buttons | 40 | 44 |
| Library fields on a phone | 40 | 44 |
| Collection and drive rows in the drawer | 60 | 56 |
| Recent sessions row | 68 | 72 |
| Settings rows | 52 and 68 | 56 and 72 |
| Settings labels and notes | 15 and 13 text | 16 and 14 text |
| Settings page title | 24 text | 22 text |
| Unsaved changes bar | 60 | 64 |

The jog wheel is the one part that does not stretch. It has four drawn sizes (164, 196, 212 and 230).
