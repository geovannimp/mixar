# Settings redesign — Design

Items marked **(call)** were decided while writing this document, not by Geovanni. Everything else was chosen or approved in design review.

## Intent

The settings page has a 60 px header that now holds little more than a search button, a plain list of 13 sections, and labels stacked over controls. Move the search to the title bar, group the menu and let it collapse, and put each setting on one line. Every setting stays.

## Design file

`docs/design/design.op`, page "App · Settings" (`LlczA`). Edit it in OP Studio through the `mixar-design` skill. Every frame on that page is approved. Each frame has a number, which is the start of its name, and an id.

| Frame | Id |
|---|---|
| UI, menu open | 4.1 `WvdkY` |
| Layout, menu collapsed, unsaved changes | 4.2 `k5Uq0` |
| Audio | 4.3 `vwrh7` |
| Controllers | 4.4 `YNrTo` |
| Search results | 4.5 `IV6gs` |
| Phone landscape, menu collapsed / open | 4.6 `F2ITTc` / 4.7 `cmMqP` |
| Phone, list / section | 4.8 `g2EzPY` / 4.9 `b6ZzOl` |

Audio and Controllers were drawn after the last review, in the approved style. The other nine sections are not drawn; "Sections" below says how to build them. Texts and values in the frames are samples: use the app's strings unless this document gives a new one. Where a frame and this document disagree, this document wins.

## Related specs

`2026-12-22-top-bar-redesign-design.md` changes the same title bar (48 high on phones and tablets) and renames "FX bar" to "Beat FX".

## Goals

- Settings starts right under the title bar; the 60 px header is gone.
- Each setting's name and control are on one line when the page is wide enough.
- Search shows matching settings from all sections on one page.
- Unsaved changes are always visible, with Save and Discard beside them.
- The page works at 390 wide.

## Non-goals

- New settings, removed settings, or changes to what is stored.
- Saving without a Save button.
- Showing the hidden Curves section.
- Changing the setup wizard. It uses the same rows with `decorated: false` and must look as it does today.

## Anti-goals

Tried and rejected in review:

- Current values shown in the menu.
- Panels that run the full width of the page.
- Rounded panels.
- Pictures for layout presets.
- Indented sub-options.
- Headings above panels, except in search results.

## Current code

Paths are under `apps/gui-flutter/lib/`.

| What | Where |
|---|---|
| Page, search, draft, save, leave guard, deep link | `screens/settings_page.dart` |
| Menu | `widgets/settings/settings_sidebar.dart`, `widgets/shell/nav_list_item.dart` |
| Sections and search terms | `core/models/settings_section.dart` |
| Text folding and fuzzy match | `core/utils/settings_search.dart` |
| Card and its opening animation | `widgets/settings/settings_section_card.dart` |
| Section title that sticks | `widgets/settings/settings_section_sticky_header.dart` |
| Page body, filtering cards | `settings_section_body.dart`, `settings_search_scope.dart`, `settings_searchable_card.dart` |
| Controls | `settings_field.dart`, `settings_select.dart`, `settings_segmented_choice.dart`, `settings_visual_choice.dart`, `settings_checkbox.dart`, `settings_header_switch.dart`, `settings_numeric_stepper.dart` |
| Panels | `settings_<section>_panel.dart` |
| Changed-settings check | `core/utils/settings_defaults.dart` (`appSettingsDirty`) |
| Save, and whether it restarts the engine | `providers/settings/settings_providers.dart` (`saveAppSettings`, `viewOnly`) |
| Layout presets | `core/utils/ui_layout.dart` |
| Title bar | `widgets/shell/app_header.dart`, `app_back_button.dart` |

`NavListItem` is also used by the pages menu. Do not change how that menu looks.

## Design

Sizes are logical pixels.

### Page

The page uses its own width.

| Width | Layout |
|---|---|
| 640 and wider **(call)** | Menu beside content |
| Under 640 | Two pages: list, then section |

Page background is `background`; menu is `secondary`; panels are `card`.

### Title bar

- Search field at the right, 12 before the window controls, or 8 from the edge without them. 220 wide; 32 high in a 40 bar, 36 in a 48 bar. Pill, 1 px `border`, `search` icon, text "Search settings".
- Its fill is lighter than the bar: `#232328` in dark. In light use `background`. Add this as a token **(call)**.
- Desktop shows the hint "Ctrl F" ("⌘F" on macOS) while empty. Ctrl/⌘+F focuses the field. Esc clears it, and a second Esc leaves it.
- With text: `primary` outline and a clear button.
- The field exists only on Settings and only at 640 and wider. It must not overlap the centred pages menu: it shrinks to 140 first **(call)**.
- The title bar and the page are different widgets, so the search text and focus live in a provider that is cleared when Settings closes **(call)**.
- Remove `kSettingsHeaderHeight` and the page header.

### Menu

| Group | Sections, in order |
|---|---|
| General | UI, Layout, Privacy |
| Playing | Deck, Mixer, Waveform |
| Sound and devices | Audio, Controllers |
| Music | Library, Analysis, Session, Storage, Integrations |

- Open: 232 wide, 1 px line on the right. Group names are 12 semibold, muted. Rows are pills, 8 from the sides, icon 16, text 14 medium; 36 high on desktop windows, 44 on touch.
- Selected row: `primaryTint` fill, `primary` icon and text.
- Keep today's icons. The menu scrolls on its own.
- **Collapse, menu open:** a round 28 button centred on the menu's right line, 10 below the top, `chevronLeft`, 1 px outline. Its press area is 44.
- **Collapse, menu closed:** the menu is 56 wide with a 40 button (`panelLeftOpen`) at its top, inside. Rows become round icon buttons, 36 on desktop and 44 on touch, with a short line between groups. Tooltips and semantic labels give the section name.
- The menu starts open, but collapsed when the page is under 900 wide or under 480 high **(call)**. The user's choice is kept until the app closes **(call)**.
- Collapsing animates in 200 ms, or not at all when the system asks for less motion.

### Content

- One centred column, at most 760 wide, at least 24 from the sides (16 under 640).
- Section title 24 bold (`spaceGrotesk`), 28 from the top, with the section description below in 14 muted. They scroll with the page; the sticky header is removed. First panel 24 below the description.
- **Panel:** `card`, 1 px `border`, square corners, 12 apart. Dividers between rows run from edge to edge.
- **One panel per topic.** Its first row is the topic, with the topic's own control at the right: switch, select, choice or button. Its options are the rows below, not indented. When the topic's switch is off, its options are hidden, using today's opening animation and scroll-into-view.
- **Row:** 16 side padding. Topic rows are at least 64 high with a description, 56 without; option rows are at least 52. Topic name 15 semibold; option name 14 medium; description 13 muted. Text left, control right, centred vertically.
- Descriptions may wrap; the row then grows. Text never goes under the control.
- When the column is under 560, a control wider than half the row goes on its own line below the text, full width **(call)**. Switches always stay on the right.
- Description texts: keep today's, shortened to one line where a frame shows a shorter one.

### Controls

| Control | Look |
|---|---|
| Select | 36 high pill, `secondary`, 1 px `border`; 220 wide, 300 for device names |
| Switch | 42 × 24; on: `primary` track, dark thumb |
| Choice of 2 to 4 | Joined pill, 36 high, 2 padding; selected part `primaryTint` with `primary` text |
| Slider | 240 wide, 6 px track, 20 thumb, value at the right |
| Stepper | 36 high pill with minus, value, plus |
| Accent colours | 26 circles in 36 targets; the selected one has a 2 px `foreground` ring |
| Buttons | 36 high pills: outlined, or `primary` for the main action |

- On touch every control is 44 high.
- All `SettingsCheckbox` options become switches at the right of their row. The visible-fields list is the exception (see Library).
- Change shared widgets when the new look fits everywhere they are used. Otherwise give the settings widget its own style.

### Unsaved changes bar

- Shown while the draft differs from the saved settings. It floats 20 above the bottom, centred, as wide as the column; 60 high, pill, `MixarZinc.s800` in dark and `card` in light, 1 px outline.
- Left: "1 unsaved change" or "{count} unsaved changes". Right: Discard (outlined) and Save (`primary`).
- When saving will restart the engine, a second line says "Saving restarts the audio engine." in `cueOn`, and the button says "Save and restart".
- To get the count, turn `appSettingsDirty` into a function that counts changed settings; dirty means more than zero. To know about the restart, move the `viewOnly` test out of `saveAppSettings` into a function used by both. Do not write a second list of settings.
- The content has 100 of extra space at its end while the bar is shown, so it never hides the last setting.
- While saving, both buttons are disabled and Save shows "Saving…".
- Under 560 the bar has two lines: text, then two equal buttons **(call)**.
- It slides in and out in 200 ms and is announced to screen readers when it appears.
- These stay as they are: the question before leaving a section or the page with unsaved edits, the confirmation when the number of decks changes, toasts, and taking in settings saved elsewhere (`_adoptSavedSettings`).

### Search results

- While the search has text, the content shows results instead of a section: title "{count} results", then "From {n} sections, for “{query}”."
- Each section with matches has a heading and its matching rows in a panel. The controls work there and change the same draft.
- The matching part of a name is highlighted: `primary` on a light `primary` wash.
- The menu lists only sections with matches, with the number of matches at the right. Collapsed, it lists only their icons.
- A match on a section's own name shows the whole section. Otherwise match row names, then descriptions and other terms. If nothing matches, use the existing fuzzy search. This keeps the present order of preference.
- The count is the number of rows shown and equals the sum of the numbers in the menu. Use one list of settings (section, name, description, terms) for the menu, the count and the filtering, in place of `searchTerms`.
- A matching topic also shows its options, and they are counted **(call)**.
- A matching option also shows its topic row, so its context is clear, but only the match is counted **(call)**. An option hidden by its topic's switch is found through the topic row **(call)**.
- Choosing a section in the menu opens it and clears the search **(call)**. Clearing the search returns to the section that was open before. Neither asks about unsaved edits, because the draft is kept.
- No matches: "No matching settings" and the existing message with the query.

### Narrow: two pages

- **List:** search field (44 high, 12 margins) at the top, then the grouped menu with 48 rows. No section is shown as selected.
- **Section:** full width, 16 margins. The title bar's back button says "Settings" and returns to the list. On the list it says "Booth".
- System back does the same as the back button. Leaving a section with unsaved edits asks first, as today.
- While searching, results replace the list under the field.
- A deep link opens its section; back goes to the list.

### Sections

Keep every condition, option, limit and format in the current panels. "→" means option rows below the topic.

| Section | Panels |
|---|---|
| UI | Language, Show tooltips. Theme, Accent color. First-run setup |
| Layout | See below |
| Privacy | Analytics: switch |
| Deck | Jog wheel → Top jog mode, Outer jog mode. Auto cue: switch. Track end warning: switch → Warn before the end. Vinyl brake pause: switch → Stop time. Fader start: switch → Fader threshold, When fader opens, When fader closes. Tempo and Key → Default tempo range, Default key lock (switch). Sampler → Sampler play mode, one default bank row per deck |
| Mixer | Crossfader: switch → Default curve, Invert (switch). Meters: choice. Volume normalizer: switch → Target LUFS. Sampler routing: select. Realtime Stems: switch or benchmark button, with its status and warning texts |
| Waveform | Display mode: choice with its small pictures. EQ & gain shaping: switch |
| Audio | See 4.3 `vwrh7` and below |
| Controllers | See 4.4 `YNrTo` and below |
| Library | File tags: switch. Musical key → Key display mode, Key color mode. Library list → Dim played tracks, Track row layout. Visible fields. Stems → Stem model, SCNet overlap (only for that model), Stem format |
| Analysis | Analysis quality: select. Cue detection → Silence threshold |
| Session | Performance history: switch → Session idle timeout, Minimum play duration, Minimum effective deck volume |
| Storage | Mixar storage with total → usage bar, then one row per cache with size, Sync and Clear |
| Integrations | Mixxx, Rekordbox and curve import/export, each in one panel with its current content and progress |

- **Default curve** can have many custom entries: use the joined choice for up to four, and a select with the small curve pictures above that **(call)**.
- **Visible fields** stays a grid of checkboxes, because it is one list of twelve items **(call)**: 3 columns, 2 under 560, inside one panel.

**Layout** (4.2 `k5Uq0`)

- Preset: choice of Desktop, Tablet, Mobile. When the options match no preset, none is selected and the description says so.
- Decks: 2 or 4.
- Waveforms: switch → Position, four small pictures with tooltips.
- Mixer: switch → Crossfader (switch). The crossfader row also stays when the mixer is off and the waveforms are in the centre, as today (`hasCrossfader`).
- Beat FX: switch.
- Library: choice of "Docked" or "In a drawer" (`libraryDrawerEnabled`) → with a drawer, Drawer position: Left, Right, Top, Bottom. This row is not drawn.
- Menu style (today "Select style"): Auto, Desktop, Mobile.

**Audio** (4.3 `vwrh7`)

- First panel: Resampler quality, Buffer size (slider, steps of 64, value at the right).
- Master bus → Device, Sample rate, Channel mode, Channels. The "Overridden by … mapping" badge is at the right of the topic row.
- Preview bus: switch → the same rows. Its badge goes before the switch.
- Channels holds two steppers, "Left" and "Right". Right is disabled in mono, as today.
- Loading texts and the low-quality device note stay.
- The deep link from the Levels panel still scrolls to Preview bus and flashes it (`SettingsGlowFlash`).

**Controllers** (4.4 `YNrTo`)

- Mappings: topic row with "Update all". Then one 68 row per mapping: name; "Version x · Attached" or "Version x · Update available"; joined toggles Attach, Trust and, when the mapping has audio routes, Audio; then a "…" menu.
- "Update" is shown only when an update is available. The "…" menu always has "Restore shipped version", which calls the same `updateMapping`, and shows the mapping id and device id, which are no longer on the row **(call)**.
- Attach acts at once, as today. Trust and Audio change the draft and need Save, as today.
- Under 560 the toggles go below the name.
- MIDI ports: one 52 row per port with IN or OUT, port name, and the matching mapping or "No mapping".

## Text

New or changed strings go in `lib/l10n/app_en.arb`, `app_pt.arb` and, where it differs, `app_pt_BR.arb`: "Search settings", the four group names, the bar's texts with plurals, the result texts with plurals, "Collapse menu", "Expand menu", "Restore shipped version", "Docked", "In a drawer", "Menu style", "Beat FX". Portuguese group names: "Geral", "Tocando", "Som e dispositivos", "Música" **(call)**. Remove strings that are no longer used.

## Constraints

- Settings go through `SettingsTransport` and Riverpod, as today.
- Colours come from `context.theme`. Light and dark themes and all five accent palettes must work.
- Full keyboard use: menu, rows, choices and the bar, with visible focus.

## Verification

- Update the existing `settings_*_test.dart` files and the settings parts of `widget_test.dart` where structure changed on purpose. Keep the coverage for: saving, leaving with unsaved edits, settings saved elsewhere, the deck-count confirmation, the deep link, search and accents, the card opening animation, and Portuguese.
- New tests:
  - the title bar field: Ctrl/⌘+F, Esc, clear, no overlap at 640, 932 and 1280;
  - menu collapse, both buttons, starting state by size;
  - results: rows from several sections, counts that agree, highlighting, editing in results, returning to the earlier section;
  - the bar: count, restart text only when `saveAppSettings` would restart, Discard, no covered content;
  - two pages at 390, with system back and the deep link;
  - every section at 390, 640, 932 and 1280 wide and at text scale 1.0 and 1.3, in English and Portuguese: no overflow;
  - every setting that could be changed before can still be changed.
- Run `mise exec -- flutter analyze --no-fatal-infos`, `mise exec -- flutter test` and `mise exec -- dart format lib test integration_test` in `apps/gui-flutter`.
- Run the app and compare with the frames at 1280 × 900, 932 × 430 and 390 × 844. Check the setup wizard too.
- Update the user docs in `apps/website/src/content/docs/users/settings/` and `DESIGN.md`.

## Left to the builder

Widget and file boundaries, provider names, the shape of the settings list used by search, and the order of work. A good order is panels and rows, menu, title bar search with results, the bar, then the narrow layout.
