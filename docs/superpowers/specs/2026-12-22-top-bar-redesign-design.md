# Top bar redesign — Design

Items marked **(call)** were decided while writing this document, not by Geovanni. Everything else was chosen or approved in design review.

## Intent

The 28 px FX bar at the bottom of the booth is too small to press on a phone, and making it taller would take space from the decks. Remove it. Its two jobs, Beat FX and levels, become buttons in the top bar that open panels.

## Design file

`docs/design/design.op`, page "App · Top bar" (`PI6Az`). Edit it in OP Studio through the `mixar-design` skill. Every frame on that page is approved. Frames 0.1 to 0.3 are on the page "App · Whole app" (`D1oH8B`). Each frame has a number, which is the start of its name, and an id.

| Frame | Id |
|---|---|
| Default layout, desktop (the main screen) | 0.1 `D5gjc` |
| Phone | 1.1 `s1FdG` |
| Phone, Beat FX open | 1.2 `F0N9qs` |
| Phone, levels open | 1.3 `h3Ybp` |
| Button states | 1.4 `N1I6V` |
| 4 decks, desktop | 0.2 `lsK7B` |
| 4 decks, 1024 wide | 0.3 `nyWkV` |

Waveforms in these frames are rough sketches: do not change how waveforms are drawn. Where a frame and this document disagree, this document wins.

## Related specs

- `2026-12-22-decks-mixer-redesign-design.md`: everything below the top bar. Do this top bar spec first, because it gives the booth 28 px back.
- `2026-12-22-library-redesign-design.md`: the Library button uses the same icon as the library's rail.
- `2026-12-22-settings-redesign-design.md`: puts the settings search in this same bar.

## Goals

- No bar at the bottom of the booth.
- Every Beat FX and level control that exists today is still reachable, on desktop and phone, in at most two presses.
- Beat FX on/off is always one press.
- Top bar controls can be pressed on the bar's full height.

## Non-goals

- New effects, more than one FX unit, or changes to `engine-dsp` or the FRB API.
- Changes to the pages menu, window controls or window dragging.
- Translating booth text. It stays in English, as today. Settings strings are localised.

## Anti-goals

Tried and rejected in review:

- Beat FX as a row in the mixer or as a fifth deck tool.
- A large Levels button with an arrow.
- Beat FX on/off separated from the effect button.

## Current code

Paths are under `apps/gui-flutter/lib/`.

| What | Where |
|---|---|
| FX bar and its effect menu, beat stepper, level slider, on/off button | `widgets/mixer/fx_bar.dart` (`FxBar`, `_EffectMenu`, `_BeatStepper`, `_FxWetSlider`, `_ArmButton`, `_fxCmd`) |
| Master meter button | `widgets/mixer/master_meter_bar.dart` (`MasterMeterBar`) |
| Levels dialog | `widgets/mixer/master_strip.dart` (`MasterStrip`) |
| Top bar | `widgets/shell/app_header.dart` (`AppHeader`, `kAppHeaderHeight`) |
| Bottom bar in the layout | `screens/mixer_page.dart` (the `MixerPaneIds.bar` entry), `widgets/mixer/layout/mixer_layout_solver.dart` (`barPx`, `barVisible`), `mixer_plan.dart` (`bar`), `mixer_content.dart` (`FxBarContent`), `mixer_panes.dart`, `mixer_slot.dart` |
| FX state | `fxSlotsProvider`, `kBeatFxSlot` |
| FX actions | `providers/mixer/engine_providers.dart`: `setFxUnitSlot`, `setFxUnitSlotEnabled`, `setFxUnitDivision`, `setFxUnitWet`, `setDeckFxRouted` |
| Level actions | same file: `setMasterVolume`, `setCueVolume`, `setCueMix`, `setMasterCue` |
| Beat lengths | `core/utils/fx_params.dart` (`fxDivisionLabels`, `kFxDivisionLabels`) |
| Setting | `showFxBar`, stored as `show_fx_bar` in `crates/host-flutter/src/api/settings.rs` |

## Design

Sizes are logical pixels.

### Bar

| | Desktop window | Phone or tablet |
|---|---|---|
| Bar height | 40 | 48 |
| Buttons look | 32 high | 36 high |
| Buttons press | full 40 | full 48 |

- `isDesktopWindow` picks the column **(call)**.
- `kAppHeaderHeight` is a constant used in more places than the bar. All of them must follow the real height: `library_drawer.dart`, `track_edit_drawer.dart`, `mixar_dialog.dart`, `header_safe_dialog_route.dart` and `app_header.dart`.
- Left, 8 from the edge: **Levels**. On macOS it starts after `kMacOSWindowControlsInset`.
- Centre: the pages menu, unchanged and still centred on the window.
- Right, 8 apart: **Beat FX group**, then **Library** when a drawer is available, then the window controls where they exist.
- Levels, Beat FX and Library appear only on the booth. Other pages keep the back button in the Levels position.
- Empty parts of the bar still move the window. Pressing or dragging a button must not.

**When space is short (call).** Buttons must never touch the centred pages menu. Remove in this order until they fit: the level percentage, the beat length, the "Library" text (its icon and semantic label stay), the meter inside Levels. At 932 wide (frame 1.1 `s1FdG`) nothing is removed. A 1024 desktop window with the Library button and window controls does need this.

### Levels button

- Outlined pill (1 px `border`), 12 side padding, 8 gap: `volume2` icon 16, then the stereo master meter, 47 × 13.
- The meter reuses `LevelMeter` in its horizontal stereo mode and today's meter colours, and updates without rebuilding the button.
- Too loud: only the last meter segments turn red, as in 1.4 `N1I6V`. The button does not change.
- Panel open: `primaryTint` fill, no outline, `primary` icon.
- Tooltip and semantic label: "Master levels", as today.

### Beat FX group

One pill (`secondary` fill, 1 px `border`, 2 padding, 2 gap) that holds two separate buttons:

1. **FX**, 46 wide. Turns the unit on and off. On: `primaryTint` fill and `primary` text. Off: no fill and `mutedForeground` text.
2. **Settings**. Opens the panel. Shows the effect name, the beat length, a 16 px ring filled to the level with its percentage, and a chevron that points up while the panel is open.

When the unit is off, the settings text is muted and a 1 × 16 separator (`MixarZinc.s700` in dark, `border` in light) stands between the two buttons. Reverb has no beat length, so that part is left out. When the engine is stopped both buttons are disabled, as today.

The ring watches only the level, so dragging it does not rebuild the bar.

### Beat FX panel

360 wide, 12 radius, `card` fill, 1 px `border`, 16 side padding. It opens 6 below the bar and stays inside the window. Same panel on desktop and phone (1.2 `F0N9qs`), always anchored to the button, whatever the "Select style" setting **(call)**.

| Row | Content |
|---|---|
| Header, 64 | "Beat FX"; one round button per deck; On/Off |
| Effect, 48 | Two joined options: Echo, Reverb |
| Beat length, 2 × 48 | One button per length: 1/16, 1/8, 1/4, 1/2, 3/4, 1, 2. Four per row, 6 apart. Hidden for Reverb |
| Level, 48 | "Level", slider, percentage |

- The deck buttons are the same state as each deck's FX toggle (`setDeckFxRouted`). A routed deck has a dark fill of its deck colour and its letter in the deck colour. With two decks they are 48 × 44; with four, 40 × 44 with a gap of 2 **(call)**.
- `kFxDivisionLabels` stays `1/1` and `2/1`; the panel and the group show them as `1` and `2` **(call)**.
- Choosing an effect does not turn the unit on, as today. The level can be changed while the unit is off, as today.
- Keep the double-click or double-tap reset on the level slider (default 0.5).

### Levels panel

360 wide, same style as the Beat FX panel, opens under the Levels button (1.3 `h3Ybp`). It replaces the `MasterStrip` dialog and keeps everything in it:

- **Master:** title with the master cue button at its right; volume slider with percentage; the stereo meter under the slider.
- 1 px divider.
- **Headphones:** volume slider with percentage; then the Cue/Master mix slider with "Cue" and "Master" at its ends and a centre mark.
- When the preview bus is off, "Enable in settings" appears at the right of the Headphones title and does what it does today: `pendingSettingsDeepLinkProvider` with `scrollToPreviewBus: true`.
- Slider rows are 48 high and the slider thumb is 24. Keep the current defaults, reset gestures and error toasts.

### Both panels

- Pressing outside or Esc closes the panel. Opening one closes the other. Opening the library drawer or the pages menu closes both **(call)**.
- They are not modal: the decks keep playing and the bar's other buttons work with one press.
- Focus moves into the panel when it is opened from the keyboard, and returns to its button on close.
- If the panel is taller than the space under the bar, its content scrolls.

### Library button

- Outlined pill, 14 side padding, 8 gap: `library` icon 16 and "Library". This is the rail's Collections icon; it replaces `libraryBig`.
- Drawer open: `primaryTint` fill, no outline, `primary` icon and text.
- It is shown under the same conditions as today: the drawer is enabled, or `mixerLibraryForcedDrawerProvider` is true.

### Remove the bottom bar

- Delete `FxBar` and `MasterMeterBar`, the `bar` pane and its solver, plan and content parts. The solver splits the full body height.
- Keep the setting and its stored name. `showFxBar` now means "show Beat FX in the top bar". When it is off, only the Beat FX group is hidden.
- **Levels is always shown.** Today, hiding the FX bar also hides master and headphone levels; that must no longer happen.
- The FX engine state does not change when the group is hidden, as today.
- Layout presets keep setting `showFxBar: true`.
- Update the Layout settings texts in `lib/l10n/app_en.arb`, `app_pt.arb` and, where it differs, `app_pt_BR.arb`: title "Beat FX", description "Shown in the top bar. Levels always stay there." Update the preset descriptions that mention the FX bar.

## Constraints

- Widgets go through `EngineTransport` and Riverpod, never raw FRB calls. Generated files are not edited by hand.
- Colours and radii come from `context.theme`. Both light and dark themes must work, as must the five accent palettes.
- Booth controls keep semantic labels and tooltips.

## Verification

- `test/fx_bar_test.dart`: move its cases to tests for the group and panel. Keep the coverage for: arming, unarmed effect change, beat length change, Reverb without beat length, level, engine echo, stopped engine, and two quick presses before the engine answers.
- New tests: the bar at 640, 932, 1024, 1280 and 1641 wide, with 2 and 4 decks, with and without the Library button and window controls, at text scale 1.0 and 1.3: no overflow and no overlap with the pages menu.
- New tests: press height equals the bar height; Levels is present with `showFxBar` false; opening one panel closes the other; Esc returns focus; the "Enable in settings" link.
- Update `mixer_layout_solver_test.dart`, `mixer_layout_plan_test.dart`, `mixer_layout_visibility_test.dart`, `library_drawer_pages_test.dart`, `ui_layout_preset_test.dart`, `settings_layout_panel_test.dart` and `widget_test.dart` where they rely on the bar.
- Run `mise exec -- flutter analyze --no-fatal-infos`, `mise exec -- flutter test` and `mise exec -- dart format lib test integration_test` in `apps/gui-flutter`.
- Run the app and compare it with 0.1 `D5gjc` (desktop) and with 1.1 `s1FdG`, 1.2 `F0N9qs` and 1.3 `h3Ybp` (932 × 430).
- Update the user docs that describe the FX bar or the master meter: `mixer/beat-fx.mdx`, `mixer/overview.mdx`, `mixer/cueing.mdx`, `settings/interface.mdx` and `getting-started/troubleshooting.mdx`, all in `apps/website/src/content/docs/users/`. Update `DESIGN.md` → App chrome.

## Left to the builder

Widget and file boundaries, how the panels are anchored (`MixarPopover` or `MixarMenuAnchor`), and the order of work.
