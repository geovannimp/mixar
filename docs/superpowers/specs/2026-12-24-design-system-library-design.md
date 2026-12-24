# Mixar design system in pen.dev — Design

Items marked **(call)** were decided while writing this document, not by Geovanni.

## Intent

The design files should be Mixar's design system and the reference for future work, not finished drawings. When a button, fader or deck changes, every screen that uses it changes too, in the app and website files.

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
- Editing a component updates every use in both files.
- Every component and screen works in light and dark.
- Someone new can find a component, see its states, and know which code it matches.
- The website's app pictures can be exported again from the app file.

## Non-goals

- Changing the approved look. This changes how the files are built, not the design.
- Changing app or website code, or generating code from the design.
- New screens. The docs pages and the settings sections that are not drawn come later, built from the library.

## Anti-goals

- A library that is only a picture of components while the screens keep their own copies.
- Components so flexible that nobody can tell which version to use.
- Losing frame numbers or ids that the approved specs point to.

## Approaches

| | Trade-off |
|---|---|
| **One library, imported by both files (chosen)** | One place to look. The library file is larger |
| Three libraries: basics, app, website | Smaller files, but imports don't pass through, so each file imports two |
| Components inside each file | Quickest, but the app and website can drift apart |
| Move to Penpot | More mature design system tools, but the design would live outside the repository and the approved screens would need redrawing |

## Files

| File | Holds |
|---|---|
| `docs/design/mixar.lib.pen` (new) | Variables, themes, components |
| `docs/design/mixar-redesign.pen` | App screens and specs. Imports the library |
| `docs/design/mixar-website.pen` | Website pages and specs. Imports the library |

All three stay in the same folder, because imports are relative. pen.dev's MCP cannot import a library. Geovanni does it in the Libraries panel, once per file, and turns the new file into a library if pen.dev asks for it.

## Library

### Variables

- Colours come from `tokens/primitives.json`, `tokens/semantic.json` and `tokens/web.json`, in light and dark. The variables keep the short names the design files use, such as `bg`, `card` and `deck-a` **(call)**. A table in the library gives the code name of each.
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
- **Deck colour** is a theme axis with A, B, C and D, so one deck component serves all four **(call)**. If pen.dev cannot combine it with light and dark, use variants.
- **Text and pictures** are changed on each use. Everything else follows the component.
- **Make a component** when something appears at least three times, or is used in both files **(call)**. Spec pages, notes and one-off layouts stay plain.
- Names are plain and grouped, such as `Deck / Play`. A component that exists in code gives its widget or file name in its description.

### Pages in the library

Start here, Colours and text, Basics, Controls, Parts, Sections. "Start here" explains how to use, change and add a component, in one screen of text.

## App file

- Rebuild every screen from the library. Keep each frame's name, number and id, because the approved specs use them.
- Every screen works in both themes. The approved dark frames stay as they are on the page; light is one theme switch away.
- Add one light and one dark frame of each screen the website uses, so the website pictures come from there.
- Use the made-up tracks, artists and collections from the website, instead of the real library shown today. The repository is public.
- Replace the sketched waveforms with the ones computed from the demo track.

## Website file

- Rebuild the header, footer, buttons, cards, stem rows and download cards from the library, in both themes.
- App screens stay as pictures, because no way was found to show a component smaller than its real size.
- A table on the "Start here" page lists each picture, the app frame it comes from, and its crop. This is what an implementer uses to export them.
- Remove scroll steps 2, 3 and 4 and their pictures (`H8Jfp` and `gwgCB` stay). The motion reference already shows them. Update the website spec **(call)**.

## Order of work

1. **Trial.** Library with the variables, Play, Cue, the pad and one deck. Geovanni imports it. Prove that a change in the library reaches both files, that both themes and the deck colours work, and that a rebuilt screen keeps its id. **Stop and show the result before going on.** If it fails, return to this document.
2. Library: all variables, then basics and controls.
3. Parts and sections.
4. App screens, one page at a time: whole app, top bar, decks and mixer, library, settings.
5. Website, then the new pictures.
6. "Start here" pages, then update the specs, `DESIGN.md` and `AGENTS.md` to point to the library.

Everything goes into PR #867, one commit per step. The approved files stay in git, so any step can be undone.

## Verification

- Export every approved frame before starting. Export it again after rebuilding and compare the two. Only the tracks, waveforms and listed colour fixes may differ. Show Geovanni anything else.
- No fixed colour is left in the library or the screens, except content such as cover art.
- Every frame id named in the five approved specs still exists.
- Change one component of each level and check that both files follow, then undo it.
- Look at every component in light and dark.
- No real artist, track or collection name is left in any file.
- Each file opens again after saving, with no missing library or picture.

## Left to the builder

The exact list of components, how layers are arranged inside them, and the order inside each step.
