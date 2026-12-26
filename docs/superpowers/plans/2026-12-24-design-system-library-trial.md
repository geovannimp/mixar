# Design system: trial Implementation Plan

> **For agentic workers:** Steps use checkbox (`- [ ]`) syntax for tracking. Geovanni asked for this to be built in the session, without helper agents.

**Goal:** Prove that one file can drive the app and the website from shared components.

**Architecture:** `docs/design/design.pen` holds themed variables, components and screens. This plan is step 1 of the spec. The rest gets its own plan after Geovanni accepts the result.

**Tech Stack:** pen.dev through the `pencil` MCP server, Python with Pillow to compare pictures.

**Spec:** `docs/superpowers/specs/2026-12-24-design-system-library-design.md`

## Global Constraints

- Edit `.pen` files only through the `pencil` MCP. Never edit the two old files.
- Keep the look. Colours come from `tokens/`; where a drawing and a token differ, keep the drawing and list the difference.
- Property names are `size`, `state` and `on`. Component names are grouped, such as `Deck / Play`.
- Scratch files go in `/tmp/opencode/ds/`.

## Review Focus

- A long button label: the button grows and the text is whole (Task 1).
- An empty pad is a variant, not a hidden layer (Task 1).
- A changed label or title survives a change to the component (Task 2).
- Light and dark, and different deck colours, side by side (Task 2).

### Task 1: Variables and first components

- [ ] Create the file and its pages. Theme axes: `mode` (`dark`, `light`) and `deck` (`a`, `b`, `c`, `d`). The variables of both old files under their current names, plus `deck`, `pad-line` and `on-primary`.
- [ ] `Deck / Play`, `Deck / Cue` (sizes `wide` 277.25 x 50, `lg` 68, `md` 64, `bar` 139 x 40), `Deck / Pad` and `Button` (44, 48, 56; main and other), copied from the approved drawings.
- [ ] Look at every variant in dark and light. No fixed colour is left, apart from hot cue colours.

### Task 2: One deck, and the proof

- [ ] Component `Deck` (671 x 410) from Deck A of `nh8rK`, made with the components above and coloured by the `deck` axis.
- [ ] Copy the main app screen `nh8rK` and use `Deck` for decks A and B. Copy one website section with a Download button and use `Button`.
- [ ] Compare both with the old drawings: only listed differences.
- [ ] Change the radius of `Deck / Play` and the `primary` colour. Both decks and the website follow, and texts stay. Undo, and compare again.
- [ ] Commit. Show Geovanni the pictures, the colour differences and anything that did not work, then stop.
