# Library redesign — Design

Items marked **(call)** were decided while writing this document, not by Geovanni. Everything else was chosen or approved in design review.

## Intent

The library does not look like the rest of Mixar, its sizes and spacing are uneven, and parts of it are too small to use on a phone. Redesign its layout and controls and keep every current feature.

## Design file

`docs/design/design.op`, page "App · Library" (`NQh8a`). Edit it in OP Studio through the `mixar-design` skill. Every frame on that page is approved. Each frame has a number, which is the start of its name, and an id.

| Frame | Id |
|---|---|
| Dock | 3.1 `Bg9MQ` |
| Dock, history | 3.4 `iB6e5` |
| Dock, cards | 3.2 `FJhSe` |
| Dock, manual playlist, compact | 3.3 `mOuiW` |
| Dock at 1280 | 3.5 `vHb2n` |
| Drawer: collections / drive / history (first page) | 3.6 `tVGms` / 3.7 `G0KLUK` / 3.8 `P6p2o` |
| Drawer: tracks / session (second page) | 3.9 `a1NBn` / 3.10 `DO5bu` |
| Phone: history / tracks | 3.11 `hdRXu` / 3.12 `cBe7B` |
| Press areas | 3.13 `ArNR8` |

The library inside the booth is on the page "App · Whole app" (`D1oH8B`). Where a frame and this document disagree, this document wins.

## Related specs

- `2026-12-22-top-bar-redesign-design.md`: the Library button that opens the drawer uses the rail's Collections icon.
- `2026-12-22-decks-mixer-redesign-design.md`: the divider strip above the dock.
- `2026-12-22-settings-redesign-design.md`: the page where "Track row layout" and "Visible fields" are set.

## Goals

- One source rail (Collections, Drive, History), with the same icons, order and colours in the dock, the drawer and on phones.
- Every control can be pressed on a 48 px high area, even when it looks smaller.
- Library colours, type and radii come from existing `context.theme` tokens.
- A third track layout, Cards, next to Compact and Comfortable.
- History sessions can be recognised at a glance: covers, play count and BPM range.

## Non-goals

- Changes to filtering, sorting, analysis, stems, export or history recording.
- Translating library text. It stays in English, as today. The new Cards option in Settings is the exception: Settings is localised, so it needs English and Brazilian Portuguese strings.
- Changes to the booth, footer, drawer size or drawer opening gesture.

## Anti-goals

Each of these was tried and rejected in review:

- Large header buttons or pane headings.
- A second rail or row of action buttons.
- Charts or a timeline in History.
- Tempo and key stacked together in the dock's list rows.

## Constraints

- All current features stay: collection create, rename, delete, analyze, CDJ export and Browse in Drive; drop onto a playlist; drive volumes and folders; session new, resume, rename, export, delete and create collection; filter; sort and manual order; drag to deck; row menu; analysis and stem progress; played-track dimming; visible-field settings; keyboard and MIDI focus.
- Below `kLibraryWideMinWidth` (1024, unchanged) the library stays two pages: source list, then content. The library's own width decides, not the window's.
- The list must work at the 330 px dock height that remains with four decks.
- Widgets use `LibraryTransport` and Riverpod. FRB files are regenerated with `moon run gui-flutter:generate`, never edited.

## Current code

Paths are under `apps/gui-flutter/lib/`.

| What | Where |
|---|---|
| Library surface, wide or narrow, tabs | `widgets/mixer/library_panel.dart`, `widgets/library/library_layout_scope.dart` |
| Drawer | `widgets/mixer/library_drawer.dart`, `providers/library/drawer_providers.dart` |
| Source panes | `widgets/library/collections_pane.dart`, `drive_pane.dart`, `history_pane.dart` |
| Source rows, pane heading, back button | `library_nav_row.dart`, `library_pane_label.dart`, `library_pane_back_button.dart` |
| Toolbar, sort, layout button | `library_pane_toolbar.dart`, `track_list_sort_menu.dart`, `library_row_density_button.dart` |
| Track list and rows | `track_list_pane.dart`, `track_list_view.dart`, `track_list_row.dart`, `track_list_comfortable_row.dart` |
| Metadata, energy, status | `trailing_meta.dart`, `meta_pill.dart`, `key_pill.dart`, `track_energy_cell.dart`, `track_status_pills.dart` |
| Reorder handle and drag card | `track_reorder_handle.dart`, `library_drag_card.dart` |
| Menus | `collection_actions_menu.dart`, `history_session_actions_menu.dart`, `track_list_menu_button.dart` |
| Session page | `history_detail_pane.dart`, `history_comfortable_entry_row.dart`, `history_deck_badge.dart`, `history_index_badge.dart` |
| Widths, heights, width budget | `core/utils/library_list_layout.dart` |
| Row layouts | `core/utils/settings_defaults.dart` (`LibraryRowDensity`: Compact 36, Comfortable 60 today) |
| Saved layout | `LibraryRowDensitySetting` in `crates/host-flutter/src/api/settings.rs`; select in `widgets/settings/settings_library_panel.dart` |
| Session summary cache | `crates/library/src/history/store.rs` (`SessionSummary`, `load_session_summary`) |

Files without a folder are in `widgets/library/`.

## Approaches

**Narrow source navigation**

1. **Rail (picked).** The dock's rail also stands on the left of the narrow list page. It is the same everywhere and costs 64 px of width.
2. Switcher. One header row with a named pill for the open source. It gives the list full width but works differently from the dock.

**Track fields in the dock's Comfortable rows** (changed on 2026-12-25)

Two fields per column was built first. It left large gaps when tags were missing, and values such as "7" or "2012" had no context.

1. **Details line (picked).** Icon and value, right after the artist. No gaps, the same row height, and the same line as Cards and narrow rows. Album, genre and year do not line up between rows.
2. Columns with headings. Best for comparing tracks, but missing tags still leave gaps and the headings take 28 px of a 330 px dock.
3. Chips. Closest to the old design, but busier, and fewer fields fit.

**Session covers and BPM range (call).** Sessions are XSPF files; the database only holds title, dates and entry count.

1. **Extend the cached session summary in `crates/library/src/history/store.rs` (picked).** It already parses each file once and caches by path, size and modified time. No migration, and old sessions work immediately.
2. Add database columns. Listing is faster, but it needs a migration and a backfill.
3. Have Flutter load all entries for each visible session. No Rust work, but it repeats parsing and sends far more data than four covers need.

## Design

Sizes are logical pixels.

### Colours

| Surface | Token |
|---|---|
| Rail, filter field | `background` |
| Source pane | `secondary` |
| Content pane, toolbar, rows, cards | `card` |
| Selected row, card, source, layout segment | the app's primary tint |
| Dividers | `border` |

A selected rail icon is `primary`; the others are `mutedForeground`. Cards have the panel's colour, so spacing separates them. The existing quieter cursor colour for a list without focus stays.

### Dock (1024 and wider)

- **Rail:** 56 wide, buttons 40 round, icons 18, gap 12. Fixed width, outside the resizable split. Tooltips and semantic labels name each source.
- **Source pane:** starts at 264, minimum 240, still resizable. Header 48 with a 14 px title, count and a 36 "+" button where the source has one. Collection and folder rows are 44; session rows are 68.
- **Toolbar:** 48. In order: collection, folder or session title with count; filter field 220 × 36; sort pill, 36; layout switch with three 44 × 36 segments; menu, 36. History has no sort pill.
- When space is short, the title truncates first, then the filter shrinks to 140 **(call)**.
- Collection, folder and session actions stay in the same menus. A menu that sits elsewhere today moves to the toolbar.

### Narrow (below 1024)

- **List page:** rail 64 wide with 48 buttons and 20 icons. Beside it, a 64 header with a 16 px title, count and 48 "+" button. Collection and folder rows are 60; session rows are 80. The Drive volume select is 44 inside a 60 band.
- **Content page:** full width, no rail. The 64 header has back, title over a count line, layout button and menu. Below it, a 56 band holds the 40 filter and sort pill. Header buttons look 40 and press at 48.
- Selecting a source on the rail stays on the list page. Opening a row goes to the content page. Back returns to the list with its selection kept.
- The same layout is used at 326 px of list width (a 390 phone): text truncates, session covers shrink from 56 to 44, and the live pill becomes a dot. These two changes apply when the page beside the rail is under 360 **(call)**.

### Track layouts

| Layout | Dock | Narrow |
|---|---|---|
| Compact | 48 row, 32 cover, one line | 48 row, same content |
| Comfortable | 56 row, 40 cover, two lines, fields after the artist | 72 row, 48 cover, tempo over key |
| Cards | 64 cards, full-height cover, tempo over key | not offered |

- Tempo and key are separate columns in dock lists: 72 and 44 wide, right-aligned, 16 px. They are stacked only in cards and narrow Comfortable rows.
- Dock Comfortable rows show the fields enabled in Settings → Visible fields on the second line, right after the artist, in the order the user saved. Each field is an icon and its value; a field without a value takes no space. All twelve fields stay available; frame 3.1 shows one possible selection.
  - Artist in `foreground`; icons and values in `mutedForeground`, 14 px. 16 between fields, 6 between icon and value.
  - Icons: album `discAlbum`, genre `tag`, year `calendar`, track number `hash`, disc number `disc3`, comment `messageSquareText`, ISRC `barcode`. The number is shown alone ("7", not "Track 7"). Each field has its name as tooltip and semantic label **(call)**.
  - Fixed places on the right, in this order: rating 40, length 56, BPM 72, key 44. Length moved here from the fields because it is worth comparing between tracks. The colour label stays after the title.
- Narrow Comfortable rows and Cards use the same second line, with the fields that fit. Length is on that line there, without an icon, because it already reads as a time **(call)**.
- As width drops, whole fields go from the end of the line, then the artist is cut. Only a comment may be shortened. Frame 3.5 shows 1280.
- Energy has no column or heading. Comfortable dock rows, narrow Comfortable rows and Cards show energy after the other fields on the second line as a flame icon and the number when the track has a value; rows without a value omit it. Compact shows the same flame icon and number in its trailing energy cell **(call)**.
- Cards have gap 8 and as many equal columns as fit at a minimum width of 320 **(call)**. That gives three on the 1641 dock and two at 1280.
- Analysis and stem progress and played dimming appear in every layout. Colour label and rating do too when enabled.
- The dock switch and the narrow layout button change the layout for the current session only, as today's density button does. The narrow button toggles Compact and Comfortable.
- The existing "Track row layout" setting gains "Cards" as a saved default, stored as `cards` in the existing `library_row_density` setting. Missing values still mean Comfortable.
- When Cards is active but not offered (narrow, or History), the list uses Comfortable and the choice is kept **(call)**.
- Manual ordering uses the 48 wide handle in Compact and Comfortable. Cards show the manual order but cannot be reordered; dragging a card always loads or copies it **(call)**.
- Encoder and arrow keys step one track at a time in reading order in Cards **(call)**. The focused card is kept in view.

### History

- **Session row:** cover mosaic, title, then a line with time or date, play count and BPM range. An open session has the live marker; the resumable one has the resume button.
- **Mosaic:** the first four distinct tracks in play order, in a 2 × 2 grid: 40 in the dock, 56 in narrow. One to three tracks leave plain tiles; no tracks shows the history icon **(call)**.
- **BPM range:** lowest and highest BPM recorded in the plays, rounded: `78–96 BPM`. Equal values show one number; no BPM data omits the part.
- The narrow list has day headings, 36 high (Today, Yesterday, then the date), with the time on each row. The dock has no headings and shows the date on the row **(call)**.
- **Plays:** play number, deck badge, title over artist and start and end time, tempo, key, menu. The dock separates tempo and key; narrow stacks them.
- History offers Compact and Comfortable only (3.4 `iB6e5`): plays are read in order **(call)**.

**Data.** Add a library call that takes a session id and returns up to four distinct tracks (track id and location) with the lowest and highest BPM. It reads through the summary cache and parses outside the library lock. Flutter requests it per visible row and refreshes it on the existing history tick. While it loads, or if the file is missing or unreadable, the row shows plain tiles and no BPM range; the row still works **(call)**.

### Press areas

A control that looks 36 or 40 presses at 48 high. In a row of controls, the area extends sideways to the middle of each gap, so areas never overlap. The shared button or tappable widget should own this, so call sites do not add padding.

### States

Loading, empty, error, drop-target and focus states keep their current behaviour and text, restyled with the tokens above. Focus must be visible on rail buttons, layout segments and cards.

## Verification

- Existing library, history and drawer tests pass, updated only where structure or size changed on purpose.
- New widget tests: rail source switching in both widths; the two-page flow; the third layout and its fallbacks; no overflow at 326, 480, 1024, 1280 and 1641 wide and at 1.3 text scale; 48 px press height for header controls.
- New Rust tests: distinct tracks in order, BPM range with missing values, missing file, cache refresh after a session is rewritten, and the `cards` setting round trip.
- Run the app and compare the dock with four decks, the drawer and a phone-size window against the frames.
- Run `mise exec -- flutter analyze --no-fatal-infos`, `mise exec -- flutter test` and `mise exec -- dart format lib test integration_test` in `apps/gui-flutter`, and the Rust tests of the `library` and `host-flutter` crates.
- Update `DESIGN.md` and the user docs in `apps/website/src/content/docs/users/library/` where they describe the old layout.

## Left to the builder

Widget and file boundaries, provider names, the name and shape of the Rust call, row recycling in Cards, and the order of work.
