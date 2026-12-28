# Website Motion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Draw the approved motion for every section of the redesigned website in `docs/design/design.op`, and make OP Studio the only motion reference.

**Architecture:** Motion is authored as OP Studio animations on layers in the website frames. A piece inside a component instance can't move, so lit and moving parts are extra layers named `Motion / ...` that are invisible at rest. Two new boards play on demand: the app coming apart, and two decks becoming four.

**Tech Stack:** OP Studio 0.11.0 over MCP, Python 3 with Pillow, Google Chrome for the tilted picture.

**Spec:** `docs/superpowers/specs/2026-12-27-website-motion-design.md`

## Global Constraints

- The spec wins over this plan. Its tables hold the exact order, times and distances for each section.
- A beat is 600 ms. Entrance: 600 ms, `cubic-bezier(.3, .9, .3, 1)`, 24 px (phone 12), 80 ms between items, at most 6 steps. Pictures from the side: 80 px (phone 24).
- Entrances and loops on the frames use the trigger `inView`. The two boards use `manual` with a named clip.
- Only opacity, translate, scale and rotation move. Colour changes are a second layer that fades in.
- Never put motion on a shared component. Where a part inside an instance must move and a layer on top is not enough, use the component's direct parts in that frame; those parts stay instances.
- Every added colour is a variable, and every part is an existing component where one exists.
- A still picture of each frame looks as it did before, except for the pause button and the new boards.
- Change `design.op` only through OP Studio's MCP tools (skill `mixar-design`), on a scratch copy in a private OP Studio instance. Never use port 3100. Before writing the file back, check that the repo's `design.op` still has the hash the task started from.
- **No commits or pushes.** The user wants the work uncommitted. Each task starts by copying the changed files to `/tmp/opencode/motion/snap/task-N/`, and its review compares with that copy.
- Documents are in simple English.

## Review Focus

- A visitor with reduced motion: every section is complete and still. Checked in every task by step "reduced".
- A loop that jumps when it repeats: the first and last moment of a round must match. Checked in every task by step "loop".
- Something invisible at rest, because an entrance starts at opacity 0: the still frame must show everything. Checked in every task by step "still".
- Light theme: lit layers must be readable on light too. Every check runs in both modes.
- Extra layers that shift other layers in frames with automatic layout: positions of the existing layers must not change. Checked by `still`.

---

### Task 1: Checks and the pause button

**Files:**
- Create: `/tmp/opencode/motion/check.py` (a work tool, not for the repo)
- Modify: `docs/design/design.op`

**Interfaces:**
- Produces: `check.py still FRAME...`, `check.py reduced FRAME...`, `check.py loop FRAME PERIOD_MS START_MS`, `check.py sheet FRAME OUT.png MS...`. The first three print `PASS` or the frames and pixel share that differ, and exit 1 on a difference. All run in dark and light. `still` compares with baseline pictures in `/tmp/opencode/motion/base/`.

- [ ] **Step 1:** Export baseline pictures of all website frames and of the frames on Website parts, dark and light, to `/tmp/opencode/motion/base/`.
- [ ] **Step 2:** Write `check.py`. `reduced` uses `set_motion_preference` and restores it. `loop` compares the frames at `START_MS` and `START_MS + PERIOD_MS`.
- [ ] **Step 3:** Prove that the checks catch mistakes: on a throwaway copy, move one layer by 5 px (`still` fails), and make a loop whose ends differ (`loop` fails).
- [ ] **Step 4:** Add the pause button to `Website / Header` (`hKhQf`), computer and phone: same component, size and gap as the theme button, icon `Icon / pause`, placed directly after it. Show the paused state (`Icon / play`) in frame 2.17 "Button states" (`SE147`) with the labels "Pause motion" and "Play motion".
- [ ] **Step 5:** Look at the header at 1440 and 390 in both modes: nothing overlaps or wraps. Export the baseline again; from here it includes the button.

### Task 2: Pictures and script

**Files:**
- Create: `docs/design/tilted-picture/` (moved from `docs/design/website-motion/`)
- Modify: `docs/design/refresh-website-pictures.py`, `docs/design/design.op`
- Create: `docs/design/images/website/app-dark-tablet.png`, `app-light-tablet.png`
- Delete: `docs/design/images/website/app-{dark,light}-scroll-{1..5}.jpg`

**Interfaces:**
- Produces: the picture `app-<mode>-tablet`, made from frame `nyWkV` (screen `0.3`), whole frame.

- [ ] **Step 1:** Save the current `app-*-parts.jpg` output of the script as the reference for step 4.
- [ ] **Step 2:** Move the folder. Reduce `index.html` to the tilted picture: keep the query `t` and the still state, remove the scroll, the hero text, the light/dark button and the two-or-four-decks part, and delete pictures it no longer loads.
- [ ] **Step 3:** In the script, point to the new folder, add the tablet, and remove the scroll pictures and the deck pictures for motion if nothing loads them.
- [ ] **Step 4:** Run the script against a private OP Studio (`OP_STUDIO_MCP_URL`). Expected: `app-*-parts.jpg` matches step 1 except for JPEG noise. Keep only the new tablet pictures and the deletions; restore the other pictures with git.

### Task 3: Home page, computer: entrances and simple loops

**Files:** Modify: `docs/design/design.op`, frame `DwHaD`

**Interfaces:**
- Consumes: `check.py`, the tablet picture.

- [ ] **Step 1:** Hero, "One window", Library, Small screens, Price, Download and Contribute, exactly as the spec's home page table says. Entrances only for the titles of the other sections; tasks 4 and 5 do the rest of them.
- [ ] **Step 2:** The Download instance is replaced by its direct parts so its cards can land one by one.
- [ ] **Step 3:** Stars are larger than their frame before they drift, so no edge shows.
- [ ] **Step 4:** Run `still`, `reduced` and, for each loop, `loop`: stars 60 s, icons 7 s, library highlight 3600 ms, small screens 9600 ms. Expected: PASS.
- [ ] **Step 5:** Make sheets at 0, 150, 300, 600 and 1200 ms and through one round of each loop, and look at them in both modes.

### Task 4: Performance panels, computer

**Files:** Modify: `docs/design/design.op`, frames `DwHaD` (section `C7QyF8`) and `Q4vvq8`

- [ ] **Step 1:** Entrance as in the spec.
- [ ] **Step 2:** Cue round on the home page: lit layers over pads 1 to 5, 4800 ms.
- [ ] **Step 3:** Loop panel (4, 8, 16, 8; two beats each), Grid panel ("Set downbeat" on every fourth beat), Jog panel (marker turns once in 1800 ms around the wheel's centre; the wheel's own marker is hidden on this frame only).
- [ ] **Step 4:** The other six modes on their cards in frame 2.10, with the pad order from the spec's table.
- [ ] **Step 5:** Run `still`, `reduced`, and `loop` with 4800 ms and 1800 ms. Make sheets at every beat and check each mode against the table.

### Task 5: Stems and decks, computer

**Files:** Modify: `docs/design/design.op`, frames `DwHaD` (sections `o1ORu0`, `mWKit`) and page `JxWeh`

- [ ] **Step 1:** Stems entrance and the 16-beat round (9600 ms). Muted rows are copies of the row in its muted state that fade in on top. The still frame keeps Other muted, as drawn.
- [ ] **Step 2:** Decks: entrance, then the change every 8 beats, one round 9600 ms. The right panel is drawn 940 wide and slides 440 px over the left one; the frame hides what sticks out.
- [ ] **Step 3:** Board "2.6 to 2.7 · Two decks become four" with the manual clips `to-four` and `to-two`, 600 ms each. Its first and last pictures match 2.6 (`CTNIs`) and 2.7 (`ydPwS`).
- [ ] **Step 4:** Run `still`, `reduced` and `loop` (9600 ms each). Make sheets of the stems at beats 0, 2, 6, 10, 14 and 15.5, and compare the board's ends with 2.6 and 2.7.

### Task 6: The app comes apart

**Files:** Modify: `docs/design/design.op`, page `JxWeh`

- [ ] **Step 1:** Board "2.1 to 2.5 · The app comes apart", 1440 × 900, manual clip `scroll`, 2100 ms. Use the timing table in the home page spec, with 1 ms as 1 px of scroll. The five pieces are cut from the booth picture with the rectangles in the old `index.html` (`P`).
- [ ] **Step 2:** From 1260 to 1680 ms, fade into `app-*-parts.jpg` at 71%, aligned with the pieces. Title, numbers and labels are separate layers over it.
- [ ] **Step 3:** Add a note to the board: the website really tilts the app; the angles are in the home page spec.
- [ ] **Step 4:** Compare the board at 0, 420, 840, 1260, 1680 and 2100 ms with the old scroll pictures from git (`-scroll-1` to `-5`, at 0, 20, 40, 60 and 100%). Hero text, app position, title and labels match; the missing tilt between is the only difference.

### Task 7: Home page, phone

**Files:** Modify: `docs/design/design.op`, frame `zr1Lc`

- [ ] **Step 1:** The spec's home page table with the phone distances. Each numbered part of the app rises as it is reached. Decks have an entrance and no change by themselves. Contribute has stars only.
- [ ] **Step 2:** Run `still`, `reduced` and `loop` with the same periods as on the computer. Make and look at sheets.

### Task 8: Other pages

**Files:** Modify: `docs/design/design.op`, frames `KQ7B0`, `V3Uw26`, `i65hnw`, `nJ7hg`, `K1vKLe`, `T3Av95`, `AHgbQ`, `YVueJ`

- [ ] **Step 1:** Entrances from the spec's "Other pages" table. Setup commands appear 300 ms apart, once.
- [ ] **Step 2:** Loops: the dot in the Developers diagram (4800 ms), the highlight on the docs home picture (2400 ms per part), the lines on Page not found (one bar in 2400 ms, moving exactly one bar so the round repeats).
- [ ] **Step 3:** The article, docs menu and docs search frames have no motion. Check that no layer in them has an animation.
- [ ] **Step 4:** Run `still`, `reduced` and `loop`. Make and look at sheets.

### Task 9: Documents and the whole file

**Files:** Modify: `DESIGN.md`, `.agents/skills/mixar-design/SKILL.md`, `docs/superpowers/specs/2026-12-24-website-home-redesign-design.md`, `docs/superpowers/specs/2026-12-25-website-other-pages-redesign-design.md`, `docs/design/design.op` ("Start here")

- [ ] **Step 1:** `DESIGN.md`, Motion: the rules table, the pause button, OP Studio as the reference. Keep page navigation and app motion as they are.
- [ ] **Step 2:** Home page spec: frames 2.1 to 2.5 are the new board; the stars are decided; sections link to the motion spec. Other pages spec: link to it, and "With reduced motion nothing slides or fades" stays.
- [ ] **Step 3:** "Start here": how to play a section, and the rules in short. Remove the scroll pictures from its table and add the tablet.
- [ ] **Step 4:** Skill: how to add an entrance, a loop and a lit layer, the traps found in tasks 1 to 8, and how to check them with `get_motion_frames`. Test each call that it names.
- [ ] **Step 5:** Search the repo: `website-motion`, `scroll-1` and `index.html` references are gone or correct.
- [ ] **Step 6:** Run `still` and `reduced` on all website frames and all app frames. Open, save and save again: same bytes. `design.op` is under 14 MB. Run `npm run format:check` and `npm run tokens:check`. Expected: all pass.
