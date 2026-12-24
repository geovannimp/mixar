# Design system library: trial Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prove that one pen.dev library can drive both design files, using Play, Cue, the pad, the website button and one deck.

**Architecture:** `docs/design/mixar.lib.pen` holds themed variables and components. `mixar-redesign.pen` and `mixar-website.pen` import it, and their copies become instances. This plan is step 1 of the spec only. The rest gets its own plan after Geovanni accepts the result.

**Tech Stack:** pen.dev through the `pencil` MCP server (inside `execute`), Python with Pillow for picture comparison.

**Spec:** `docs/superpowers/specs/2026-12-24-design-system-library-design.md`

## Global Constraints

- Edit `.pen` files only through the `pencil` MCP. Read `guide/components.md` with `read_skill` first.
- Keep the look: no visible change in an approved frame.
- Keep every frame's name, number and id.
- Colour values come from `tokens/`. Where a drawing and a token differ, keep the drawing's value, add it to the list of differences, and do not choose.
- Property names are `size`, `state` and `on`. Component names are plain and grouped, such as `Deck / Play`.
- Scratch files go in `/tmp/opencode/ds/`, never in the repository.
- Commit after each task on `geovannimp/website-redesign`. Do not push.

## Review Focus

- A long label in a button instance: the button grows and the text is not cut (Task 2).
- A pad with no cue: the empty state is a variant, not a hidden layer (Task 2).
- The library file is missing or moved: both files say so, and keep working once it is back (Task 4).
- An instance with its own label: the label survives a change to the component (Task 4).
- A dark frame and a light frame side by side: each keeps its own colours (Task 4).

---

### Task 1: Baseline and comparison

**Files:**
- Create: `/tmp/opencode/ds/baseline/{app,web}/<frame id>.png`, `/tmp/opencode/ds/compare.py`

**Interfaces:**
- Produces: `compare.py <before dir> <after dir>` prints one line per frame, `<id> <percent of pixels that differ by more than 8 of 255 in any channel> <bounding box>`, writes a picture of the difference for each frame over 0, and exits 1 if a size differs or a frame is missing.

- [ ] **Step 1:** Export at scale 1 every frame whose name starts with a number (`0.1`, `2.12`) from both `.pen` files.
- [ ] **Step 2:** Write `compare.py`. Compare the baseline with itself: every line says `0`, exit 0.
- [ ] **Step 3:** Export the app frames a second time and compare. Record the result: this is the noise level. Every later "no change" means at or below it.

### Task 2: Library with the first components

**Files:**
- Create: `docs/design/mixar.lib.pen`

**Interfaces:**
- Produces: theme axes `mode` (`dark`, `light`) and `deck` (`a`, `b`, `c`, `d`); the 16 colour variables of the app file under their current names, plus `deck` (the colour of the chosen deck), `pad-line` and `on-primary`; components `Button`, `Deck / Play`, `Deck / Cue`, `Deck / Pad`. Later tasks look components up by these names.

- [ ] **Step 1:** Create the file with the pages Start here, Colours and text, Basics, Controls, Parts, Sections. Set the variables: dark values from the app file, light values from the website file, and `tokens/` for any that the website file lacks. Write every difference from `tokens/` into a table on "Colours and text", with the code name of each variable.
- [ ] **Step 2:** `Deck / Play` and `Deck / Cue`: `size` is `wide` (277.25 × 50), `lg` (68), `md` (64) and `bar` (139 × 40), taken from the approved buttons. Copy fill, line, radius, text and icon from them.
- [ ] **Step 3:** `Deck / Pad`: the structures now used by the 192 pads, as variants, including the empty one. The width and height come from the instance; the head and label stretch with it.
- [ ] **Step 4:** `Button`: the website's button, with `size` 44, 48 and 56 and the kinds main and other. Its width follows its label.
- [ ] **Step 5:** Draw a row of every variant on "Controls" and "Basics", once in dark and once in light. Export and look at them. Add one button with the label "Download for Windows 11 on Arm": the text is whole. Then remove it.
- [ ] **Step 6:** Check that no fill or stroke in the library is a fixed colour, apart from the hot cue colours. Save, reopen and commit.

### Task 3: Geovanni imports the library

- [ ] **Step 1:** Ask Geovanni to open `mixar.lib.pen` and, if Libraries offers it, choose "Turn this file into a library". Then, in `mixar-redesign.pen` and `mixar-website.pen`: Libraries → + → `mixar.lib.pen`, and save.
- [ ] **Step 2:** Read the import's prefix in both files. Insert an instance of `Deck / Play` in each, check that it draws, and delete it.

### Task 4: One deck, and the proof

**Files:**
- Modify: `docs/design/mixar.lib.pen`, `docs/design/mixar-redesign.pen`, `docs/design/mixar-website.pen`

**Interfaces:**
- Consumes: the components and theme axes of Task 2, the prefix of Task 3, `compare.py` of Task 1.
- Produces: component `Deck` on "Sections", the 671 × 410 deck, made with instances of the Task 2 components.

- [ ] **Step 1:** Build `Deck` from Deck A of frame 0.1 (`nh8rK`). Its colour comes from the `deck` axis. Title, artist, BPM, times, key, cover and waveform can be changed on each use.
- [ ] **Step 2:** Replace Deck A and Deck B of frame 0.1 with instances, in the same place and layer order, with their current texts and pictures.
- [ ] **Step 3:** Replace every `Button · Download` in the website file with an instance of `Button`.
- [ ] **Step 4:** Export and run `compare.py` for both files. Expected: no change. Fix the component, not the instance, until it is so. List anything that cannot match, with a picture.
- [ ] **Step 5: Proof.** In the library, change the radius of `Deck / Play` to 8 and `primary` to pink. Save, reopen both files, export frame 0.1 and the home page. Expected: Play is square-cornered in both decks, `primary` is pink in both files, and all titles and button labels are unchanged. Undo both changes and compare again: no change.
- [ ] **Step 6:** Show a copy of `Deck` with `mode` light and `deck` c next to a dark one with `deck` a, in the library. Each has its own colours.
- [ ] **Step 7:** Move the library file away, open the app file, note what pen.dev shows, put it back and reopen. Nothing is lost.
- [ ] **Step 8:** Check that every frame id named in the approved specs still exists. Commit.
- [ ] **Step 9: Stop.** Show Geovanni the before and after pictures, the proof, the colour differences and anything that did not work. Write the plan for the remaining steps only after they accept.
