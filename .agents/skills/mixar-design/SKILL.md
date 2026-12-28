---
name: mixar-design
description: Use when any Mixar UI changes, in the app or the website, however small - a badge, button size, colour, spacing, icon, label, menu, screen, empty state or animation - or when asked to design, redesign, explore layout ideas, edit design.op, or work with OP Studio comments. Use before writing Flutter widget, Astro or CSS code.
---

# Mixar design

**Change the design first, then the code.** `docs/design/design.op` shows every colour, component, app screen and website page. This skill is the only way it gets edited. Read the rules in `DESIGN.md` first; don't repeat them here.

OP Studio is a manually installed app, not open-pencil/open-pencil. Its window is called OpenPencil. This project uses 0.11.0. It serves MCP at `http://127.0.0.1:3100/mcp` (in OpenCode it is the `openpencil` server). If the app or its MCP server is missing, ask the user to install it (see Quick start in `README.md`) or to open this checkout's `docs/design/design.op` in it. Don't work around it with a second app or direct file edits.

## Confirm the right document

No OP Studio MCP tool returns the open file path. Check what they return:

- `list_pages {}` gives the page ids, names and active page index.
- `get_document_info {}` gives page count, active page index and total node count.
- `get_editor_state {}` gives the active page, selection, top-level nodes and component names.
- To compare with this checkout, use `batch_get {"filePath": "<repo>/docs/design/design.op", "pageId": "<page-id>", "readDepth": 0}`. A `filePath` read leaves the open document unchanged. Compare pages and a known frame or node with the calls above. If anything differs or you are unsure, ask the user which file their window has open.

**Save the live document, not a copy:** `save_document {"filePath": "<repo>/docs/design/design.op"}` writes the open document's current state (including unsaved edits) to that absolute path. The window stays open. Never save unless the open document is this checkout's `design.op`. Check `git diff` after saving.

## Which path

| Situation                                                          | Do                                            |
| ------------------------------------------------------------------ | --------------------------------------------- |
| `design.op` already shows what is asked                            | Build it from the design. Don't edit the file |
| The code differs from the design by mistake                        | Fix the code. Don't edit the file             |
| Anything that will look or be arranged differently, even one badge | Steps 1 to 6                                  |
| New screen, redesign, or "give me ideas"                           | Steps 1 to 6, with options in step 3          |

"Quick" or "just do it" makes step 4 shorter. It never removes step 3.

## Steps

1. **Name the exact part.** Find it in `design.op` and in the code. Many components carry a note such as "In the code: MixarSwitch". Similar names are different parts: the headphone cue in the mixer is not the deck's Cue button. If two parts fit, ask.
2. **Read the rules and the spec.** `DESIGN.md`, `PRODUCT.md` for facts and wording, and the matching spec in `docs/superpowers/specs/`. For a new pattern, see how other DJ apps solve it.
3. **Draw it in `design.op`.**
   - Small change: edit the component on its own page. Every screen that uses it follows.
   - Options: put 2 or 3 clearly different ones on a page named `App · <Topic> ideas` or `Website · <Topic> ideas`. Number them and draw each in place, not alone on an empty canvas. Say which you recommend.
   - Check a screenshot of every screen that uses the part: dark and light, desktop and phone, all its states.
4. **Show it and wait.** Send the screenshots and say in one or two sentences what changed. Write code after the user approves. If they said not to wait, continue and include the screenshots in your final message.
5. **Clean up the design.** Move the chosen option into the components and approved screens. Delete the ideas page once the user agrees. Save with `save_document`.
6. **Make everything agree**, then build:
   - New or changed colour: `tokens/*.json`, then `npm run tokens:build`. Never edit generated files.
   - New rule, size or pattern: `DESIGN.md`. Update its "What is built" line when a redesigned part ships.
   - Behaviour, states or decisions: the spec, with frame numbers and ids.
   - Visible app change: `docs/design/refresh-website-pictures.py --embed`. It uses the OP Studio MCP connection to export the screens in both modes, updates the website pictures, updates their embedded copies in `design.op`, and saves. Close other OP Studio windows on this file first.
   - User docs that describe the part: `apps/website/src/content/docs/users/`.

## Values

Every value comes from a step or a name. If you are about to type one that isn't, pick the nearest step.

|                | In `design.op`                                                                          | In the app             |
| -------------- | --------------------------------------------------------------------------------------- | ---------------------- |
| Colour         | `$primary`, `$tint`, `$muted`...                                                        | `context.theme.colors` |
| Control height | 24, 32, 36, 44, 48 in the app; website buttons 56 in sections, 44 or 48 in tight places | `MixarSizes`           |
| Gap, padding   | `$space-*`, `$inset-*`                                                                  | the same numbers       |
| Text           | `$text-*`                                                                               | `theme.typography`     |
| Radius         | `$radius-*`                                                                             | `MixarBorderRadius`    |

"A bit bigger" means the next step up: a 36 button becomes 44, with the icon size that belongs to it.

Example: a "New" badge on a library track is a pill, `xs` (24 high, 8 at the sides), `$text-xs`, `$tint` fill, `$primary` text. Put it in `Library / Track row` on Parts, in every row layout. Not 18 high, 11 px text or `#CCFBF1`.

## Working in OP Studio

Use the MCP tools for every change. **Never write the file by hand**: OP Studio's saved JSON is its own format and a second writer can overwrite or corrupt it. Reading it with a script is fine for finding ids and names.

Tool calls below are written as `tool_name {argument JSON}`. Tools with `filePath` read or write that file for this call only and leave the open window alone; without `filePath` they use the open document. Pass `pageId` on page-scoped tools instead of switching pages.

- **Read:**
  - `list_pages {}` lists pages; `get_editor_state {}` gives active page, selection, top-level nodes and components.
  - `batch_get {"pageId": "<page-id>", "nodeIds": ["<node-id>"], "readDepth": 2}` returns nodes. It also takes `patterns`, `parentId`, `searchDepth`, and `filePath` for a scratch file.
  - `get_node {"node_id": "<node-id>"}` returns a summary; for a ref it can report width/height 0, so use `batch_get` for the real fields.
- **Edit:** `update_node`, `batch_design` and `insert_node` take `pageId` (and optional `filePath` for a scratch copy). `data` is a shallow patch:

  ```json
  update_node {"node_id": "<id>", "pageId": "<page>", "data": {"fill": [{"type": "solid", "color": "$tint"}]}}
  update_node {"node_id": "<id>", "pageId": "<page>", "data": {"fontSize": "$text-sm"}}
  update_node {"node_id": "<id>", "pageId": "<page>", "data": {"padding": "$space-8"}}
  ```

  Padding, `gap` and `cornerRadius` take the same `$name` string. `batch_design {"pageId": "<page>", "operations": "U(\"<id>\", {\"name\": \"New name\"})"}` runs edit operations such as `U`, `D`, `M`, `R`, or `G`. `insert_node {"pageId": "<page>", "parent": "", "kind": "text", "name": "New", "data": {...}}` adds a leaf.

- **Refs and overrides:** An instance's root overrides sit under `descendants[<target-id>]`, and a component's child overrides sit under its child id. `update_node data={"descendants": ...}` **replaces the whole map**: include every existing key. `descendants` keys do not move when a variant changes; use the child id of the chosen variant. A ref instance's size and colour live in `descendants`, not in the ref's own width/height.
- **Mode and screenshots:** `get_active_theme {}` returns `{"active": {"mode": "light"}, ...}`. `set_active_axis_value {"axis": "mode", "value": "dark"}` changes every frame; there is no frame theme setting. Read `export_item {"itemId": "<frame-id>", "format": "png", "scale": 1}` (or `get_screenshot {"pageId": "<page-id>", "scale": 1}`) for dark and light. Save the previous mode first and restore it in `finally`; pass `pageId`/`itemId` so you never need to change the user's active page. Tall frames such as `DwHaD` and `zr1Lc` export at 1x; 3x exceeds OP Studio's raster size limit.
- **Variables:** values are per mode. Create or update one with both values using `set_variables` (merge; `replace: true` replaces the whole map); `create_variable` only sets one default value:

  ```json
  set_variables {"filePath": "<scratch.op>", "variables": {"tint-strong": {"type": "color", "value": [{"value": "#112233", "theme": {"mode": "dark"}}, {"value": "#AABBCC", "theme": {"mode": "light"}}]}}}
  ```

  To change a value in the open document, pin the mode first with `set_active_axis_value {"axis": "mode", "value": "dark"}`, call `set_variable_color {"name": "tint", "hex": "<value>"}`, then repeat for `light`. Without a pinned mode, a themed variable gets an unthemed entry and neither mode changes. Write hex into a node only when the value is meant to be fixed.

- **Icons:** The Icons page has one 24×24 reusable component per icon, named `Icon / <lucide-name>`, with the outline path fill `$fg`. Use an instance from the Icons page. To swap an instance, point it at another component and carry its size and colour to the new component's path:

  ```json
  update_node {"node_id": "<icon-ref-id>", "pageId": "<page-id>", "data": {"ref": "<new Icon component id>", "descendants": {"<new Icon component id>": {"width": 16, "height": 16}, "<new icon path id>": {"width": 16, "height": 16, "fill": [{"type": "solid", "color": "$fg"}]}}}}
  ```

  Read the component and its path ids on the Icons page with `batch_get`. A nested icon in a component instance is an entry inside the parent ref's `descendants`: swap its `ref` and descendants the same way, keeping every other key in the parent map. Add a new icon to the Icons page first: get its outline path with `uv run docs/design/lucide-path.py <name>`, add the component and cell, then use instances.

- **Forced-theme pictures:** In the App Setup frames, the 24 "App picture" refs keep fixed dark or light colours through literal fills, independent of file mode. Do not replace those fills with mode variables. `D895Vy`, `GKIQc` and `c7cQu` follow their frame.
- **Deck and pad colours:** use `$deck-a` to `$deck-d` and `$stem-*` on the layer or component. Size, state and kind are separate reusable components; a ref points to one variant. Edit the master to change every instance, or add a ref override for one instance.
- **Pictures are embedded:** OP Studio stores pictures inside `design.op` (image table or inline data), never as links to local files. Refresh app pictures with `docs/design/refresh-website-pictures.py --embed`; it connects to the running app's MCP server, restores the mode and page, and saves `design.op`.
- **Motion:** the Motion timeline (`M`) plays the active page. Frames use trigger `inView`; the two website boards use `manual` with a named `id`. `set_node_animation` adds an animation, or replaces the one at `index`, on a layer or a whole instance. Add each kind with one call:
  - **Entrance** (rise 24 px, phone 12; from the side `translateX: 80`, phone 24):
    ```json
    set_node_animation {"nodeId": "<id>", "animation": {"trigger": "inView", "keyframes": [{"offset": 0, "values": {"opacity": 0, "translateY": 24}}, {"offset": 1, "values": {"opacity": 1, "translateY": 0}}], "durationMs": 600, "delayMs": 0, "easing": {"cubicBezier": [0.3, 0.9, 0.3, 1]}}}
    ```
    Add 80 ms steps with `delayMs` (at most 6 items). Leave the layer's static opacity alone, so the still frame shows everything.
  - **Loop** (closes on itself, first and last keyframes match the rest state):
    ```json
    set_node_animation {"nodeId": "<id>", "animation": {"trigger": "inView", "keyframes": [{"offset": 0, "values": {"translateX": 0}}, {"offset": 0.5, "values": {"translateX": 40}}, {"offset": 1, "values": {"translateX": 0}}], "durationMs": 60000, "delayMs": 1000, "easing": "ease_in_out", "iterations": "infinite"}}
    ```
    On a motion-only layer (static `opacity: 0`, name `Motion / ...`) add `"fillMode": "none"`, so reduced motion returns to hidden.
  - **Lit layer:** put a copy of the part in its lit colours above it with static `opacity: 0`, then pulse opacity (80 ms in, 240 ms out) on the 600 ms beat grid, with `"fillMode": "none"`:
    ```json
    set_node_animation {"nodeId": "<lit-id>", "animation": {"trigger": "inView", "keyframes": [{"offset": 0, "values": {"opacity": 0}}, {"offset": 0.0167, "values": {"opacity": 1}}, {"offset": 0.0667, "values": {"opacity": 0}}, {"offset": 1, "values": {"opacity": 0}}], "durationMs": 4800, "delayMs": 1000, "easing": "linear", "iterations": "infinite", "fillMode": "none"}}
    ```
  - **Manual clip:** `manual` requires `"id"`; the same `id` on several layers plays them together:
    ```json
    set_node_animation {"nodeId": "<id>", "animation": {"trigger": "manual", "id": "scroll", "keyframes": [{"offset": 0, "values": {"opacity": 0}}, {"offset": 0.5, "values": {"opacity": 1}}, {"offset": 1, "values": {"opacity": 1}}], "durationMs": 2100, "easing": "linear"}}
    ```

  **Traps:** one animation per property and layer — an entrance and a loop of the same property overwrite each other, so put the entrance on an outer wrapper and the loop on the inner layer. Manual clips with different `id`s may share a layer and property (as on board `n180`). A piece inside a component instance cannot move: animate the whole instance or a `Motion / ` layer on top, never a shared component; where parts inside must move, use the component's direct parts in that frame. `maskType` drops later layers once an entrance reaches opacity 1. Scaling a clipped frame does not scale an instance inside it: use image leaves or scale the contents too. Generated paths sit by their own top edge, and their node width must match the drawn path bbox. Use `fillMode: "none"` for loops on motion-only layers. `batch_design` arms a 45 s auto-finalize that rewrites the whole file: set `OPENPENCIL_MCP_AUTO_FINALIZE=0` for a private instance, or avoid `batch_design`. A render can save a different active page: restore it with `set_active_page` before the final save. Text with `fill_container` in a row does not wrap; give it an explicit width. Never shift a loop's phase to suit a check. OP Studio's picture search fills solid frames and rectangles whose names end in `cover`, `image`, `photo`, `artwork` and similar, or contain image words such as picture, hero, art or media; add `wipe` or `mask` to a patch layer's name and avoid those words on solid layers (for example `Motion / Drums wipe mask`).

  **Check:** call `set_active_page` for the page holding the root. `get_motion_frames {"rootId": "<frame-or-layer-id>", "trigger": "inView", "timesMs": [0, 150, 300, 600, 4800]}` returns one contact sheet (8 times at most; more than 2 cells are laid out in 2 columns with an 8 px gap; lower `scale` for tall frames). Sample the start, inside and the seam of a loop: at `delayMs + period` the frame must match the start. For a board use `"trigger": "manual", "clipId": "<id>"`. Check both modes and look at every cell. `get_motion_frames` ignores reduced motion while `export_motion` follows it (or pass `reducedMotion: true`); use `"format": "png-seq"` to compare reduced frames with the still. `get_motion {"nodeId": "<root>", "deep": true}` lists animations; a static root returns "no animation matches".

- **Undo:** `get_history_depth {}` reports undo/redo stack sizes. `undo {}` pops the last recorded history snapshot. In 0.11.0 MCP writes did not record an undo step in testing (`undo` returned `host rejected command: Undo`), so test on a scratch copy (`filePath`) or edit back; don't rely on `undo` for MCP edits.
- **Finish:** `save_document {"filePath": "<repo>/docs/design/design.op"}`. Reopen or export the changed frame in dark and light. `git diff --stat` should show only the expected lines; commit often.

**Comments** live in the `.op` file. `list_comments {"filePath": "<optional scratch.op>"}` lists pending threads (archived are hidden; pass `status: "all"` or `include_archived: true` to include them). Read one with `get_comment {"comment_id": "<id>"}`. For each: fix it, look at the result, reply in one sentence with `reply_comment {"comment_id": "<id>", "text": "..."}`, then `set_comment_status {"comment_id": "<id>", "status": "addressed"}`. A comment that asks a question gets an answer. If its node is gone, use `git show HEAD:docs/design/design.op` to work out what it was. Open a new thread with `add_comment {"node_id": "<id>", "text": "..."}`.

## What we settled on

- Text or tips that can't be clicked must not look like cards or buttons.
- When one choice is the likely one, make it large and the others smaller.
- Pictures inside the app are plain gray blocks and Lucide icons. They must work in both themes and all five accents.
- Two components that look the same should be one.
- Turning something on must not move what is next to it.
- Say what a choice does, and why data is asked for, in one plain line.
