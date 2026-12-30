# Dialogs, Track Editor and Toasts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the approved look and behaviour of every existing dialog, the track editor and the toasts in the Flutter app.

**Architecture:** `MixarDialog` and its shell stay the single place that draws a dialog, so most dialogs change by changing the shell. A few shared parts (choice list, choice tiles, icon row) replace one-off bodies. The track editor stays a route but loses its barrier on wide windows. CDJ export warnings become structured in Rust, so the app can say what each one is about.

**Tech Stack:** Flutter (pinned by mise), Riverpod, shadcn_ui, flutter_rust_bridge, Rust, moon.

**Spec:** `docs/superpowers/specs/2026-12-29-dialogs-redesign-design.md`. Pictures: frames 6.1 to 6.17 and 6.26 to 6.34 on page "App · Dialogs" in `docs/design/design.op`.

**Not in this plan:** the smart playlist editor (frames 6.18 to 6.25) and the "Smart playlist" tile in Create collection. They depend on pull request #623, which conflicts with `main`, and get their own plan after it is rebased.

## Global Constraints

- Dialog widths: question 400, small 480, large 880 (at most 80% of the window height; 24 at the sides under 928).
- Under 768 wide (`mixarDialogBreakpoint`) a dialog is a bottom sheet and the track editor a full-height sheet that stops 48 under the top.
- Surface `card`, 1px `border`, radius 12, soft shadow. A phone sheet rounds only its top corners. Behind it 50% black in both modes, not over the top bar.
- Title Space Grotesk 20; description 14 muted; close button 36. Side padding 24, on a phone 16. Fields 16 apart.
- Buttons 36 high, right-aligned, 8 apart; on a phone 48 high and sharing the full width. Press areas on a phone 48, menu rows 44.
- The main button is a verb and its object. Never "OK", "Yes" or "Submit". Only a button that deletes or replaces is `destructive`.
- Library text stays in English in code. Text that is in the `.arb` files stays translated, in `app_en.arb` and `app_pt.arb`.
- Widgets never call FRB directly; use the transports. Never hand-edit `apps/gui-flutter/lib/src/rust/`.
- Colours come from `context.theme`, sizes from `MixarSizes`, radii from `MixarBorderRadius`.
- With reduced motion, dialogs, sheets and the drawer only fade.
- Run Flutter commands from `apps/gui-flutter` as `mise exec -- flutter ...`.

## Review Focus

- The export dialog is closed with Esc, the close button or a press outside while it works: it must stay open, or the result is lost. (Task 6)
- Edit is pressed on another track while the track editor has unsaved changes: nothing is dropped without asking. (Task 9)
- A window is narrowed past 768 while a dialog or the track editor is open: what was typed stays. (Tasks 1 and 9)
- A very long collection name, file name or error: it wraps or is shortened, and the buttons stay visible. (Tasks 1 and 2)
- Large system text on a phone: buttons and titles don't overflow. (Task 1)

---

### Task 1: Dialog shell

**Files:**
- Modify: `apps/gui-flutter/lib/widgets/shell/mixar_dialog.dart`, `apps/gui-flutter/lib/widgets/mixer/library_drawer.dart` (use the shared scrim constant), `apps/gui-flutter/lib/widgets/shell/header_safe_dialog_route.dart` (same), `apps/gui-flutter/lib/widgets/library/track_edit_drawer.dart` (same; delete `kTrackEditDrawerScrimColor` and change its test)
- Test: `apps/gui-flutter/test/mixar_dialog_test.dart`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `enum MixarDialogSize { question, small, large }`
  - `showMixarDialog<T>({required BuildContext context, required WidgetBuilder builder, MixarDialogSize size = MixarDialogSize.small})`; `showMixarConfirm` always uses `question`
  - `MixarDialog({String? title, String? description, Widget? child, List<Widget> actions, Widget? error, bool closeEnabled = true, VoidCallback? onSubmit, EdgeInsetsGeometry? contentPadding})`. `onSubmit` is what Enter does: the main button's action, or null while that button is off. `error` sits above the buttons. `closeEnabled: false` dims the close button and makes `PopScope.canPop` false, and follows changes while the dialog is open. `PopScope` stops only `maybePop`, which the scrim and Esc use. The close button calls `pop()` today, which would pass it, so it changes to `maybePop()`.
  - `kMixarDialogScrimColor` stays `Color(0x80000000)` and is the only scrim value in `lib/widgets`
  - `const List<BoxShadow> kMixarFloatingShadow` = one shadow, black at 25%, blur 24, offset (0, 8)

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('sizes: question 400, small 480, large 880', ...);
  // 1280x800 window: tester.getSize(find.byType(MixarDialog)).width for each size
testWidgets('large keeps 24 at the sides in a 900 wide window', ...); // width == 852
testWidgets('large is at most 80% of the window height', ...); // 1280x800 -> height <= 640
testWidgets('a long body scrolls between a fixed title and fixed buttons', ...);
  // title and Cancel rects are equal before and after a drag of the body;
  // the rule above the buttons (Key('dialog-footer-rule')) exists only while more content is below
testWidgets('phone: sheet at the bottom, buttons 48 high share the width', ...);
  // 390x844: dialog bottom == 844; both buttons height 48 and equal width
testWidgets('phone: only the top corners are rounded', ...);
testWidgets('Enter in a one-line field calls onSubmit; null does nothing', ...);
testWidgets('Enter on a focused button presses only that button', ...); // Cancel does not submit
testWidgets('Tab and Shift+Tab stay inside the dialog', ...);
testWidgets('Esc closes and focus returns to the button that opened it', ...);
testWidgets('closeEnabled false ignores Esc, scrim press and close button', ...);
testWidgets('resizing from 1280 to 700 keeps typed text', ...);
testWidgets('text scale 2 on a phone does not overflow', ...); // tester.takeException() is null
testWidgets('reduced motion: no scale or slide', ...);
  // MediaQuery(disableAnimations: true): no ScaleTransition or SlideTransition above MixarDialog
```

- [ ] **Step 2: Run them and see them fail**

Run: `mise exec -- flutter test test/mixar_dialog_test.dart`
Expected: FAIL, `MixarDialogSize` is not defined.

- [ ] **Step 3: Implement the interfaces above**

Set `scrollable: false` on the `ShadDialog` and scroll only the body inside `MixarDialog`. Remove the rule under the title; draw the rule above the buttons only while `ScrollMetrics.extentAfter > 0`. The close button is centred on the title's first line and its icon ends on the content's right edge. A sheet slides up; a centred dialog keeps today's fade and scale. The route may already keep Tab inside and give focus back; the tests decide, so add code only for what fails. A dialog with fields sets `autofocus` on its first one.

- [ ] **Step 4: Run the shell tests and every test that opens a dialog**

Run: `mise exec -- flutter test`
Expected: PASS. Update old expectations that pin 512 wide, the title rule or the 16 end inset; don't loosen any other.

- [ ] **Step 5: Commit** `feat(ui): give dialogs the redesigned frame`

---

### Task 2: Shared dialog parts

**Files:**
- Create: `apps/gui-flutter/lib/widgets/shell/mixar_choice_list.dart`, `mixar_choice_tiles.dart`, `mixar_icon_row.dart` (same folder)
- Modify: `apps/gui-flutter/lib/widgets/settings/settings_checkbox.dart` (optional `description`)
- Test: `apps/gui-flutter/test/mixar_dialog_parts_test.dart`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `MixarChoice<T>({required T value, required String label, String? description, IconData? icon})`
  - `MixarChoiceList<T>({required T value, required List<MixarChoice<T>> choices, required ValueChanged<T> onChanged})`: rows with a radio at the right (frames 6.8, 6.10)
  - `MixarChoiceTiles<T>` with the same parameters: equal tiles with icon, label and a check mark (6.5)
  - `enum MixarIconRowTone { muted, warning, destructive }`
  - `MixarIconRow({required IconData icon, required String text, String? heading, MixarIconRowTone tone = muted})` (6.1, 6.13, 6.14)
  - `SettingsCheckbox({..., String? description})`

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('choice list: radio inset equals text inset', ...);
  // row.right - radio.right == 16 && label.left - row.left == 16
  // radio centre y == row centre y, for every row
testWidgets('choice list: pressing a row and arrow keys change the value', ...);
testWidgets('choice list: each row is announced as a radio with its state', ...);
  // semantics: isInMutuallyExclusiveGroup, isChecked for the chosen row only
testWidgets('choice tiles: equal widths, check mark only on the chosen one', ...);
testWidgets('icon row: icon centred on the first line without a heading', ...); // |dy| <= 1.5, two-line text
testWidgets('icon row: with a heading the icon is centred on heading and text together', ...);
testWidgets('icon row: a 200 character file name wraps without overflow at 300 wide', ...);
testWidgets('checkbox description is muted and toggles when pressed', ...);
```

- [ ] **Step 2: Run them and see them fail**

Run: `mise exec -- flutter test test/mixar_dialog_parts_test.dart`
Expected: FAIL, missing imports.

- [ ] **Step 3: Implement the four parts**

Unchosen radios use `mutedForeground` for their outline, which is at least 3 to 1 on `card` in both modes. Icon row: 18 icon in a 24 slot, gap 12, heading 12 muted, text 14. The icon is centred on the first line, or on heading and text together when there is a heading.

- [ ] **Step 4: Run the test file again.** Expected: PASS

- [ ] **Step 5: Commit** `feat(ui): add choice list, choice tiles and icon row`

---

### Task 3: Questions

**Files:**
- Modify: `apps/gui-flutter/lib/widgets/shell/mixar_dialog.dart` (`showMixarConfirm`), and its callers: `apps/gui-flutter/lib/core/utils/collection_actions.dart`, `apps/gui-flutter/lib/screens/settings_page.dart`, `apps/gui-flutter/lib/widgets/settings/{settings_storage_panel,rekordbox_import_panel,mixxx_import_panel,settings_curves_panel}.dart`, `apps/gui-flutter/lib/widgets/library/{history_restore_bridge,history_detail_pane}.dart`, `apps/gui-flutter/lib/widgets/mixer/deck_cover.dart`, `apps/gui-flutter/lib/l10n/app_{en,pt}.arb`
- Test: `apps/gui-flutter/test/mixar_dialog_test.dart` and the callers' existing tests

**Interfaces:**
- Consumes: `MixarIconRow` (Task 2), `MixarDialogSize` (Task 1).
- Produces: `showMixarConfirm<T>({..., String? removed, String? stays})`. When set, it shows the rows "Removed" (trash icon) and "Stays" (shield-check icon) instead of `body`. The labels are new strings `dialogRemoved` / `dialogStays`; Portuguese "Removido" / "Mantido".

Exact copy (dialogs that are in English only today stay so):

| Question | Removed | Stays | Main button |
|---|---|---|---|
| Collection | `{name} and tracks only it uses` | Other collections and original audio files on disk | Delete collection |
| History session | The session and its file | Your tracks and collections | Delete session |
| Curve | `{name}` | Your other curves | Delete curve |
| Curve set | `{name}` | The curves in it | Delete set |

Other main buttons: Unload deck, Restore, Save (second button Discard), Restart and apply (unchanged), Import. The storage questions keep their current verb and name what they act on.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('confirm shows Removed and Stays rows', ...);
testWidgets('a destructive question starts with focus on Cancel', ...);
  // Enter right after opening returns the cancel value
testWidgets('a normal question starts with focus on the main button', ...);
testWidgets('deleting a collection names it and says Delete collection', ...); // collection_actions_menu_test.dart
```

- [ ] **Step 2: Run** `mise exec -- flutter test test/mixar_dialog_test.dart test/collection_actions_menu_test.dart`. Expected: FAIL, no parameter `removed`.

- [ ] **Step 3: Implement.** Sets only refer to curves by id, so deleting a set keeps them. In `settings_page.dart` the Discard button for unsaved settings becomes `MixarButtonVariant.outline` (frames 6.2 and 6.4).

- [ ] **Step 4: Run** `mise exec -- flutter gen-l10n && mise exec -- flutter test`. Expected: PASS after changing button labels in old tests.

- [ ] **Step 5: Commit** `feat(ui): say what a question removes and keeps`

---

### Task 4: Small dialogs

**Files:**
- Modify: `apps/gui-flutter/lib/widgets/library/{create_collection_dialog,analyze_collection_dialog,collection_actions_menu,history_detail_pane}.dart`, `apps/gui-flutter/lib/widgets/mixer/deck_pads_panel.dart`, `apps/gui-flutter/lib/widgets/curves/{curve_dialogs,curve_import_export_dialog}.dart`, `apps/gui-flutter/lib/l10n/app_{en,pt}.arb`, `crates/config-adapters/src/virtualdj/mod.rs` (error texts)
- Test: `crates/config-adapters/src/virtualdj/tests.rs`, `apps/gui-flutter/test/{analyze_collection_dialog,collection_actions_menu,history_detail_pane,deck_pads_panel}_test.dart`; create `apps/gui-flutter/test/create_collection_dialog_test.dart` and `apps/gui-flutter/test/curve_import_dialog_test.dart`

**Interfaces:**
- Consumes: `MixarChoiceList`, `MixarChoiceTiles`, `SettingsCheckbox.description`, `MixarIconRow`.
- Produces: no new public names. `CreateCollectionInput` and `CreateCollectionResult` don't change.

- [ ] **Step 1: Write the failing tests**

```dart
// create_collection_dialog_test.dart
testWidgets('type is chosen with tiles Folder and Playlist', ...); // no "Smart playlist" tile yet
testWidgets('changing type keeps the name', ...);
testWidgets('from a history session there is no type', ...);
testWidgets('main button says Create collection and is off without a name', ...);
// history_detail_pane_test.dart
testWidgets('choosing a format does not export until Export session is pressed', ...); // CSV is chosen first
testWidgets('rename: the name is selected and Enter renames; empty is off', ...);
// deck_pads_panel_test.dart: give its pumpPanel helper a samplerPlayMode override
testWidgets('play mode shows four explained rows', ...);
  // 'Follows Settings, now Oneshot' / 'Press once. Plays to the end' /
  // 'Plays while you hold the pad' / 'Repeats while you hold the pad'
testWidgets('Default names the mode that is set in Settings', ...); // samplerPlayMode hold -> 'now Hold'
testWidgets('saving Default still sends a null play mode', ...);
// analyze_collection_dialog_test.dart
testWidgets('analyze a track: Force re-analysis with its line under it', ...);
// each dialog with fields
testWidgets('the first field has focus, and Enter presses the main button', ...);
// curve_import_dialog_test.dart
testWidgets('an error that names crossfaderCurve is under that field', ...);
testWidgets('an error that names crossfaderCustom is under that field', ...);
testWidgets('an error that names both is under crossfaderCustom', ...);
testWidgets('any other error is above the buttons', ...);
```

Add a Rust test, `import_errors_name_their_option`, for the error texts in Step 3.

- [ ] **Step 2: Run the six files** and `cargo test -p config-adapters virtualdj`. Expected: FAIL.

- [ ] **Step 3: Implement**

Copy: analyze a collection: "Force re-analysis" with "Replaces existing BPM/key and beat grid", and "Also generate stems" with "Queues stems for every track, one at a time". Analyze a track: the same "Force re-analysis" row, without stems. Export session: CSV "Track, artist, time and deck in a spreadsheet.", M3U8 "A playlist file for players and DJ apps.", Plain text "A readable list for sharing or printing." Main buttons: Create collection, Rename, Start analysis, Export session, Create bank / Save bank, Create curve / Create set, Import curve. In the curve export, the main button is Copy and says "Copied" for 2 seconds. Choose the field for an import error by whether its text contains `` `crossfaderCustom` `` (checked first) or `` `crossfaderCurve` ``. Some errors name neither today, so change their texts in Rust: `AmountOutOfRange` names `` `crossfaderCurve` ``; `MalformedPoint`, `PositionOutOfRange`, `GainOutOfRange` and `NonIncreasingPosition` name `` `crossfaderCustom` ``. Every other error goes above the buttons.

- [ ] **Step 4: Run** `mise exec -- flutter gen-l10n && mise exec -- flutter test`, and `cargo test -p config-adapters`. Expected: PASS

- [ ] **Step 5: Commit** `feat(ui): redesign the small dialogs`

---

### Task 5: CDJ export warnings say what they are about

**Files:**
- Modify: `crates/library-core/src/{export,lib}.rs` (`ExportReport` lives here), `crates/library-adapters/src/cdj/{mod,manifest,plan}.rs`, `apps/gui-flutter/lib/widgets/library/export_cdj_usb_dialog.dart`, `crates/host-flutter/src/api/library.rs`
- Generated: `moon run gui-flutter:generate`
- Test: `crates/library-adapters/tests/cdj_export.rs`, tests in `manifest.rs` and `plan.rs`, `apps/gui-flutter/test/export_cdj_usb_dialog_test.dart`

**Interfaces:**
- Consumes: nothing.
- Produces: in `library_core`, next to `ExportReport` and with the same derives, `pub struct ExportWarning { pub subject: Option<String>, pub message: String }` (`None` means the drive); `ExportReport.warnings` and the plan's `warnings` become `Vec<ExportWarning>`. In the host, `pub struct CdjExportWarning { pub subject: Option<String>, pub message: String }` and `CdjExportReport.warnings: Vec<CdjExportWarning>`.

Exact messages:

| Today | Subject | Message |
|---|---|---|
| no Mixar export state beside it | drive | No Mixar export record was found, so its database was rebuilt from this export |
| changed outside Mixar | drive | Its database was changed outside Mixar, so it was rebuilt from this export |
| database missing | drive | Its database was missing, so it was rebuilt from this export |
| written by a newer Mixar | drive | It was written by a newer Mixar, so it was rebuilt from this export |
| state unreadable, or names files outside | drive | Its export record could not be used, so it was rebuilt from this export |
| state not written | drive | The export record could not be saved ({err}) |
| no analysis data | file label | No analysis data. The player analyzes it on first load |
| not a playable type | track label | CDJ/XDJ players can't play this file type |
| analysis unavailable / artwork not written | track label | Analysis could not be read ({err}) / Cover could not be written ({err}) |
| folder / playlist failed | its name | {err} |
| not a collection of that type / not in the library | the id | Not a {label} collection / Not in the library |

- [ ] **Step 1: Change the existing warning tests** to expect the subject and message above, and add `warning_about_a_track_names_the_track` and `warning_about_the_drive_has_no_subject`. In `export_cdj_usb_dialog_test.dart`, make `_report` take `List<CdjExportWarning>`.
- [ ] **Step 2: Run** `cargo test -p library-adapters`. Expected: FAIL to compile, no `ExportWarning`.
- [ ] **Step 3: Implement**, then run `moon run gui-flutter:generate`. Make `export_cdj_usb_dialog.dart` compile by joining `subject: message` in its toast; Task 6 replaces it.
- [ ] **Step 4: Run** `cargo test -p library-core -p library-adapters -p host_flutter` and `mise exec -- flutter test test/export_cdj_usb_dialog_test.dart`. Expected: PASS
- [ ] **Step 5: Commit** `feat(cdj): report what each export warning is about`

---

### Task 6: CDJ export stays open until it is done

**Files:**
- Modify: `apps/gui-flutter/lib/widgets/library/export_cdj_usb_dialog.dart`, `apps/gui-flutter/lib/l10n/app_{en,pt}.arb`
- Test: `apps/gui-flutter/test/export_cdj_usb_dialog_test.dart`

**Interfaces:**
- Consumes: `MixarDialog.closeEnabled` (Task 1), `MixarIconRow` (Task 2), `CdjExportWarning` (Task 5).
- Produces: nothing for later tasks.

States: ready, working, done, failed (frames 6.11 to 6.14). Titles: "Exported", "Exported with {n} warnings" and "Exported with {n} errors" as ICU plurals. Errors in the report are listed first, in the destructive tone. A warning without a subject has the heading "USB drive".

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('working: fields, Cancel, close and Export are off; one "Exporting…"', ...);
testWidgets('working: Esc, the close button and a press outside do not close it', ...);
testWidgets('working ends: it can be closed again', ...);
testWidgets('done: summary, warnings with headings, one Done button, no toast', ...);
testWidgets('done: 40 warnings scroll and Done stays visible', ...);
testWidgets('one warning reads "Exported with 1 warning"', ...);
testWidgets('failed: reason, Close and Try again; Try again exports with the same fields', ...);
```

- [ ] **Step 2: Run** `mise exec -- flutter test test/export_cdj_usb_dialog_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** with a sealed state class in the same file. The progress line moves without a number, because the host reports none; with reduced motion it stands still. Delete `_toastReport` and `_toastError` and their unused strings. Replace the old tests that expect the dialog to close and a toast to appear.
- [ ] **Step 4: Run the file again.** Expected: PASS
- [ ] **Step 5: Commit** `feat(library): show CDJ export progress and results in the dialog`

---

### Task 7: Toasts

**Files:**
- Modify: `apps/gui-flutter/lib/widgets/shell/{mixar_toast,controller_offer_bridge}.dart`
- Test: `apps/gui-flutter/test/mixar_toast_test.dart`; create `apps/gui-flutter/test/controller_offer_toast_test.dart` for the two audio offer tests

**Interfaces:**
- Consumes: `kMixarFloatingShadow` (Task 1).
- Produces: `MixarToastClearance({required EdgeInsets insets, required Widget child, Key? key})`. While it is mounted, toasts keep that much extra distance from the window's edges. With several, the largest value per side counts. `showMixarToast` keeps its signature.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('card: card colour, radius 12, border, shadow, no wash', ...); // no MixarWashCard
testWidgets('warning has its own colour', ...); // disc differs from primary
testWidgets('glyph centre equals disc centre for every variant and "?"', ...); // within 0.5
testWidgets('phone: full width with 16 at the sides', ...); // 390 wide -> 358
testWidgets('clearance moves toasts and releases when removed', ...); // right: 400
testWidgets('audio offer: Remember is above the buttons and nothing overflows at 390', ...);
testWidgets('audio offer: the restart warning is an icon and plain text, without a filled bar', ...);
```

- [ ] **Step 2: Run** `mise exec -- flutter test test/mixar_toast_test.dart test/controller_offer_toast_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Glyphs: info "i", check, triangle, "!", without their own ring. Warning uses the theme's cue colour, as in frame 6.28. Durations, pausing on hover, stacking and motion don't change. In `controller_offer_bridge.dart`, put Remember on its own line above the buttons and make `_EngineRestartWarning` an icon with plain text (frame 6.30). Replace the old tests that expect the wash card, a primary-coloured warning or the old glyphs. Give phone sheets with buttons `insets.bottom` 80 in the dialog shell. Delete `mixar_wash_card.dart` if nothing uses it any more.
- [ ] **Step 4: Run** `mise exec -- flutter test`. Expected: PASS
- [ ] **Step 5: Commit** `feat(ui): redesign toasts`

---

### Task 8: Track editor form

**Files:**
- Modify: `apps/gui-flutter/lib/widgets/library/track_edit_drawer.dart`
- Test: `apps/gui-flutter/test/track_edit_drawer_test.dart`

**Interfaces:**
- Consumes: `MixarIconRow`, `showMixarConfirm`.
- Produces: `trackEditDrawerWidth = 400.0`.

Groups, order and labels as in the spec's "Track editor" and frames 6.15 and 6.34. Rating stars 24, filled when chosen. The saved values and the full-replacement write don't change.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('groups are Rating and colour, Main, Mixing, Release, Comment', ...);
testWidgets('energy and play count are text, not fields', ...);
testWidgets('a failed save keeps the drawer and the text, and shows the error above the buttons', ...);
  // appNoticeProvider stays empty
testWidgets('the error goes away when saving again', ...);
testWidgets('an invalid BPM shows its error under BPM', ...);
testWidgets('closing with changes asks "Discard changes?"', ...);
  // close button, Cancel and Esc; "Keep editing" keeps the text, "Discard" closes
testWidgets('closing without changes does not ask', ...);
```

- [ ] **Step 2: Run** `mise exec -- flutter test test/track_edit_drawer_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Use `PopScope` for the question, so every way of closing asks. A save that finishes after the drawer has closed still reports its error through `appNoticeProvider`, as today. Replace the old tests that pin five full-width stars of 40 and a Save button as wide as the drawer: stars are 24 with Clear at the right, and Cancel and "Save track" sit at the right. In the other old tests, change "Save" to "Save track".
- [ ] **Step 4: Run the file again.** Expected: PASS
- [ ] **Step 5: Commit** `feat(library): redesign the track editor form`

---

### Task 9: Keep the library usable beside the track editor

**Files:**
- Modify: `apps/gui-flutter/lib/widgets/library/track_edit_drawer.dart`
- Test: `apps/gui-flutter/test/track_edit_drawer_test.dart`

**Interfaces:**
- Consumes: `MixarToastClearance` (Task 7), the discard question (Task 8).
- Produces: `showTrackEditDrawer` keeps its signature. Called while the drawer is open, it switches the open drawer to that track.
  - Between host and panel (private): the panel reports `onStateChanged({required bool dirty, required bool saving})`, and the host owns the requested next track. The panel never decides about switching.

What a request for another track does:

| Panel | Result |
|---|---|
| No changes | Switches at once |
| Unsaved changes | Asks "Discard changes?". Discard switches, Keep editing drops the request |
| Saving | Waits. When the save succeeds, the drawer stays open on the new track. When it fails, the first track stays with its error, and the request is dropped |

A newer request replaces a waiting one.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('wide: no scrim, and a library row behind it can be pressed', ...);
testWidgets('wide: a deck button behind it can be pressed', ...);
testWidgets('edit on another track shows that track in the same drawer', ...); // one drawer in the tree
testWidgets('edit on another track with changes asks first', ...);
  // Keep editing: first track and text stay. Discard: second track, clean form
testWidgets('edit on the same track keeps the text', ...);
testWidgets('switching while a save runs waits for the save', ...); // the first track is written once, then the second is shown
testWidgets('a failed save drops the waiting switch and keeps the text', ...);
testWidgets('phone: sheet from the bottom, 48 under the top, with a scrim', ...);
testWidgets('narrowing from 1280 to 700 keeps the text', ...);
testWidgets('a toast stays left of the open drawer', ...); // toast.right <= drawer.left
testWidgets('phone: a toast sits above the sheet buttons', ...); // toast.bottom <= Save track top
testWidgets('phone: the sheet slides up, rounds its top corners and has no left line', ...);
testWidgets('reduced motion: the drawer and the sheet only fade', ...);
```

- [ ] **Step 2: Run the file.** Expected: FAIL.
- [ ] **Step 3: Implement.** Keep `HeaderSafeDialogRoute`, and add `HeaderSafeBarrier` only under 768. One stateful host inside the route holds the current track and gives the panel `ValueKey(track.id)`; `showTrackEditDrawer` finds an open host through a private top-level reference that the host clears in `dispose`. The route itself must let presses through beside the panel, so nothing in it may fill the window on wide. Wrap the panel in `MixarToastClearance`: right 400 on wide, bottom 80 on a phone. On wide, delete the old tests for the scrim and for closing with a press outside; keep both at phone width.
- [ ] **Step 4: Run** `mise exec -- flutter test`. Expected: PASS
- [ ] **Step 5: Commit** `feat(library): keep the library usable while editing a track`

---

### Task 10: Documents and a check in the running app

**Files:**
- Modify: `DESIGN.md`, user docs under `apps/website/src/content/docs/users/` that describe these dialogs, `docs/design/design.op` (pictures only, through the script)

- [ ] **Step 1: Update `DESIGN.md`:** toasts move from radius 0 to 12; shadows also under toasts; the Toasts line; a new Dialogs entry with the four shapes and sizes; that dialogs dim the app with 50% black in both modes (`dialog-scrim` in `design.op`, `kMixarDialogScrimColor` in the app, no token because only the app uses it); and the "What is built" line.
- [ ] **Step 2: Update the user docs** for CDJ export, history export, sampler banks and editing a track. At least `library/track-editing.mdx` (it says "Press **Save**") and `library/export-to-cdj-usb.mdx` change. Find others with `grep -rnE "Export|Play mode|Edit|Rename|Delete" apps/website/src/content/docs/users`. A dialog without a user page today needs no new page.
- [ ] **Step 3: Check the running app** with `agent-desktop` or by hand, in dark and light, at 1280x800 and 390x844, against frames 6.1 to 6.17 and 6.26 to 6.34. Play a track and open, use and close each dialog: the music must not stop. Switch the app to Portuguese and check that no button or title is cut off.
- [ ] **Step 4: Run everything**

Run: `moon run gui-flutter:lint gui-flutter:format-check && (cd apps/gui-flutter && mise exec -- flutter test) && cargo test -p library-core -p library-adapters -p config-adapters -p host_flutter`
Expected: all pass.

- [ ] **Step 5: Commit** `docs: describe the redesigned dialogs and toasts`
- [ ] **Step 6: Before the pull request,** run the `open-code-review-delegate` review and fix what it finds.
