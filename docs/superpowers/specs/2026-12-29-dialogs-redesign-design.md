# Dialogs, track editor and toasts redesign: Design

Approved by Geovanni on 2026-12-30, with frames 6.1 to 6.34. Items marked **(call)** were proposed while writing this document. Everything else was chosen in design review.

## Intent

The dialogs, the track editor and the toasts are the last app parts in the old look. They should match the redesigned booth, library and settings, and all behave the same way. Smart playlists ([#48](https://github.com/geovannimp/mixar/issues/48)) get their editor designed as part of this, before pull request #623 is finished.

This work ends with approved frames in `docs/design/design.op` and this document. Building them in the app is the next step, with its own plan.

## Goals

- One shape for each kind of task, so people know what to expect.
- The main button always says what it does.
- Long work shows its progress, result and errors where it was started.
- Anyone can make a smart playlist at first sight, as with the filters in a shop, and sees the matching tracks while changing it.
- Everything works with touch and with only a keyboard.

## Non-goals

- The library drawer (frames 3.6 to 3.10), the Levels and Beat FX panels, and dropdown menus. They are already redesigned.
- New features in the existing dialogs. Only smart playlists add something.
- Changing how smart playlist rules are stored or evaluated in #623. The form offers less than the stored rules allow.
- Translating library text, which stays in English. Texts that are translated today stay translated.

## Anti-goals

- A dialog that opens another dialog or drawer. The two exceptions are the question about unsaved changes and, on a phone, a list of choices.
- "OK", "Yes" or "Submit" on a button.
- Closing a dialog and leaving only a toast to say that something failed.

## Approaches

Where the smart playlist editor opens was drawn three ways:

| | Trade-off |
|---|---|
| A. Right-side drawer | Real library beside it, but it covers most of deck B |
| **B. Large centred dialog (picked by Geovanni)** | Filters and tracks side by side. Dims the app while it is open |
| C. Inside the library | Decks stay free, but only one track is visible with the library under the decks |

The first form in that dialog had groups, operators and "match all or any". Geovanni found it too complex, so two simpler ones were drawn:

| | Trade-off |
|---|---|
| **D. Only the filters you add (picked by Geovanni)** | One calm line per filter. The other filters are behind "Add filter" |
| E. Everything at a glance | All common filters always visible, so there is more to read |

The track editor opens as a right-side drawer, also picked by Geovanni. It keeps the library beside it.

The other parts were drawn as options. Geovanni picked:

| Part | Picked | Not picked |
|---|---|---|
| Delete collection | **1B.** Two rows: what is removed and what stays | 1A. A paragraph |
| Create collection | **2A.** Type as three tiles | 2B. A list that explains each type. 2C. Type chosen in the "+" menu |
| CDJ USB export | **3A.** The dialog stays open until it is done | 3B. A progress card in the corner |
| Track editor | **4A.** A form with every value in its own field | 4B. Rows that become a field when pressed |
| Toasts | **5A.** Cards in the bottom right corner | 5B. A bar under the top bar. 5C. Inside the top bar |

## The four shapes

| Shape | For | Computer | Phone (window under 768) |
|---|---|---|---|
| Question | Yes or no, delete, unsaved changes | 400 wide **(call)** | Bottom sheet |
| Small dialog | One to five fields or choices | 480 wide **(call)** | Bottom sheet |
| Large dialog | Smart playlist | 880 wide, at most 80% of the window's height; under 928 it keeps 24 at the sides **(call)** | Full-height sheet that stops 48 under the top |
| Side drawer | Track editor | 400 wide, right side, from the top bar to the bottom **(call)** | The same full-height sheet. It comes from the bottom |

Shared rules:

- **Surface:** `card`, 1px `border`, radius 12, and the shadow that `DESIGN.md` gives to what floats over the app. Today's dialogs have none. A sheet rounds only its top corners. The drawer has square corners and one line on its left.
- **Behind it:** a scrim over the app, but not over the top bar, as today. It is 50% black in both modes, as in the app now, with a new colour name `dialog-scrim`. The existing `scrim` is almost the dialog's own colour in light mode, so dialogs don't stand out from it **(call)**.
- **Behind the drawer:** nothing. The library stays usable, and Edit on another track shows that track. With unsaved changes it asks "Discard changes?" first **(call)**.
- **Top:** title in Space Grotesk 20, an optional muted line of 14 under it, and a close button of 36 at the right.
- **Middle:** scrolls when it is too long. Top and bottom stay in place, and a line appears above the buttons only when there is more to scroll **(call)**. Side padding 24, or 16 on a phone. Fields are 16 apart, with their label above.
- **Bottom:** buttons at the right, 8 apart: Cancel (outline), then the main button (filled). Height 36, or 48 on a phone, where they share the full width.
- **Main button:** a verb and its object: "Create collection", "Start analysis", "Delete collection". It is dimmed until the form can be sent.
- **Danger:** a main button that deletes or replaces something uses `destructive`. Nothing else in the dialog is red.
- **Choice list:** the radio button has the same distance to the right edge as the text has to the left edge.
- **Rows with an icon:** the icon is centred on the first line of text, or on the heading and text together when there is a heading.
- **Errors:** under the field they belong to. An error that has no field sits above the buttons, with an icon and a way to try again.
- **Keyboard:** focus starts in the first field, or on Cancel in a question that deletes. Tab stays inside a dialog. Enter presses the main button, except in a text field that takes several values. Esc closes. Focus goes back to where it was.
- **Closing with changes:** the track editor and the smart playlist ask "Discard changes?" with "Keep editing" and "Discard". Small dialogs just close **(call)**.
- **While music plays:** nothing in a dialog stops the decks. Controller input keeps working.
- **Motion:** as today, a short fade. A sheet slides up, and the drawer slides in from the right. With reduced motion they only fade.

## Every dialog

### Questions

Title is the question, and the buttons name the two outcomes. A question that deletes shows two rows with an icon: "Removed" and "Stays" (1B). The others say what happens in one or two sentences.

| Question | Main button |
|---|---|
| Delete a collection. Lists what is removed and what stays | Delete collection |
| Delete a history session | Delete session |
| Delete a curve / curve set | Delete curve / Delete set |
| Unload a deck that is playing. Says that the track stops | Unload deck |
| Restore the last session | Restore |
| Leave settings with unsaved changes | Save. Second button: Discard. The close button keeps you on the page |
| Change the number of decks, which restarts audio | Restart and apply |
| Sync or clear in Settings, Storage | The verb and what it acts on |
| Import from Mixxx / rekordbox. Shows how many tracks and playlists | Import |

### Small dialogs

| Dialog | Content | Main button |
|---|---|---|
| Create collection | Name; Type as three choice tiles: Folder, Playlist, Smart playlist. Folder adds path with Browse and "Scan subfolders". Playlist adds "Sortable". Smart playlist: see below. Opened from a history session it makes a playlist from that session, so it has no Type, as today | Create collection |
| Rename: collection, session, curve, curve set | One field with the name selected | Rename |
| Analyze a collection / a track | The checkboxes it has today, each with one line that says what it costs or replaces | Start analysis |
| Export to CDJ USB | See below | Export |
| Export a history session | CSV, M3U8, Plain text as a choice list with one line each. Today a press exports at once; now you choose, then export **(call)** | Export session |
| Create a curve / set | Name, id, control | Create curve / Create set |
| Import a VirtualDJ curve | Two text areas, with the parse error under them | Import curve |
| Export a VirtualDJ curve | The script in a read-only box | Copy. It says "Copied" for 2 seconds |
| Sampler bank | Name, then play mode as a choice list with one line each: Default "Follows Settings, now Oneshot"; Oneshot "Press once. Plays to the end"; Hold "Plays while you hold the pad"; Loop "Repeats while you hold the pad" | Create bank / Save bank |
| List of a select, or a menu, on a phone | Rows of 44 with a check mark, the height all menus share; no buttons at the bottom | none |

**Export to CDJ USB** has four states in the same dialog:

1. **Ready:** collection and track count, destination with Browse, "Override files already on the drive".
2. **Working:** a progress line, and the fields are dimmed. Cancel and the close button are dimmed too, because an export can't be stopped today. Esc and a press outside do nothing until it is done or has failed.
3. **Done:** what was written and copied, with warnings in a list that scrolls. One button: Done. Each warning looks like the rows in "Delete collection": an icon, a small heading with what it is about (a track or the drive), and the text under it. The app sends warnings as plain text today, so it must also say what each one is about.
4. **Failed:** the reason, with "Try again" and Close.

The progress line shows real progress only if the app reports it. Otherwise it moves without a number.

## Track editor

A drawer with everything it has today, in groups:

1. **Top:** cover 56, title and artist of the track, close.
2. **Rating and colour:** five stars, then the colour labels as round swatches of 28 in press areas of 48, in two rows if needed.
3. **Main:** Title, Artist, Album, Genre.
4. **Mixing:** BPM and Key side by side. Energy and play count as plain text, because they can't be edited here.
5. **Release:** Year, Track and Disc in one row, then ISRC.
6. **Comment:** a box of three lines.
7. **Bottom:** Cancel and "Save track".

If saving fails, the drawer stays open with everything that was typed. If the track was changed elsewhere in the meantime, fields that were not touched keep the newer value, as today.

## Toasts

Cards in the bottom right corner (5A). They cover only library rows, never the transport, the mixer, the pads or the waveforms.

- **Card:** `card`, 1px `border`, radius 12 and the same shadow as dialogs. 300 to 420 wide, as today, and on a phone the full width with 16 at the sides **(call)**. `DESIGN.md` says square today and changes with this work.
- **Content:** a round icon in the colour of its kind (message, success, warning, error), the title, an optional line under it and a close button. Only the icon has colour. The card's coloured wash goes away.
- **Question:** the same card with its buttons at the bottom right. "Remember" gets its own line above them, so nothing is cut off. The warning is plain text with an icon, not a filled bar **(call)**.
- **Behaviour, as today:** closes after 5 seconds, waits while the pointer is on it, and a question stays until it is answered. New ones appear nearest the corner and push the others up.
- **With the track editor open:** toasts move to the left of the drawer, so they never cover "Save track". On a phone they sit above a sheet's buttons **(call)**.
- **Not for dialog errors:** if the dialog or drawer is still open, the error is shown in it. A toast is for work that has no open dialog. The CDJ USB export therefore no longer ends in a toast.

## Smart playlist

It is created from "Create collection": choosing "Smart playlist" turns the small dialog into the large one, with the name kept **(call)**. "Edit filters" in the playlist's menu opens the same dialog.

### Left: the filters

Frame 6.18 is the reference. The form never says rule, match, operator, group or contains.

- **Name:** a real text field at the top.
- **Empty:** "Which tracks should be in it?" and one button, "Add filter".
- **Filter:** one line with an icon, a plain name, its value in words and a remove button. For example "Tempo, 120 to 126 BPM", "Key, Fits the playing deck", "Genre, House, Disco". Lines are at least 56 high, with a thin line between them.
- **How filters combine:** a track must fit every filter. Several values in one filter mean any of them.
- **Add filter:** a menu with plain names in three groups. Mixing: Tempo, Key. Music: Genre, Artist, Album, Year, Length. Yours: Rating, Colour, Comment, Date added. Each filter can be used once, so one that is in use is dimmed **(call)**. The new line opens at once, ready to fill in.
- **Changing a filter:** pressing a line opens its choices under it, inside the dialog. One line is open at a time **(call)**. Tempo shows two number fields for its range. Key shows the 24 keys only when "Choose keys" is chosen, with the names the library uses.
- **Start from a preset:** one quiet select at the top right of the form, with "Same as playing deck", "±6% + harmonic key" and the user's own presets. Choosing one replaces the filters with its own, and they can all be changed. "Undo" appears beside it until the next change. This differs from #623, where a chosen preset is read-only **(call)**.
- **Save as preset:** the last entry in that menu. It asks for the name in the same place, not in a new dialog.

| Filter | Choices | Stored in #623 as |
|---|---|---|
| Tempo | "From 120 to 126 BPM", or "Within 6% of the playing deck" | BPM between, or deck BPM difference between |
| Key | "Fits the playing deck", or the 24 keys as toggles | Deck key harmonically compatible, or key is one of |
| Genre | One or more names, as chips that can be removed | Is one of |
| Artist, Album | The same chips | A group that matches any, with one "is" per name |
| Year, Length | From and to. Either may stay empty | Between |
| Rating | Stars, "3 or more" | Between |
| Colour | The eight labels as toggles | Is one of |
| Comment | One text that must be in the comment | Contains |
| Date added | Last 7 days, last 30 days, or a number of days | Between |

What the form gives up compared with #623 **(call)**: "this or that" across different filters, part of a name, empty values, following one certain deck, and filters on title and loudness. The stored rules still allow all of it, so it can be added later. If a saved playlist has rules that the form can't show, the dialog says so and keeps them unchanged until the user chooses "Start over".

### Right: the matching tracks

- "42 tracks", then the first tracks with cover, title, artist, BPM and key.
- It updates half a second after the last change. While it updates, the old tracks stay, dimmed.
- **New work for the app step:** #623 can only show the tracks of a saved playlist. The library code can already evaluate any rules, but the app has no call for it. One new call takes unsaved rules and returns the number of matches, the first 50 tracks and how many tracks were skipped because they have no analysis. It is built together with this dialog on top of #623 **(call)**.

| State | What it shows |
|---|---|
| No filters yet | "Add a filter to see its tracks" |
| A filter isn't complete | The last result stays. The empty value has a quiet outline, and the main button is dimmed |
| Nothing matches | "No tracks fit these filters" |
| A filter follows the playing deck, and none is playing | "Play a deck to see tracks. This playlist follows what is playing" |
| Tracks without analysis | A line under the list: "118 tracks have no BPM or key yet, so they are left out" |

Main button: "Create playlist" or "Save playlist". It needs a name and at least one complete filter.

### On a phone

One column in a full-height sheet: name, preset, filters. The bottom shows "42 tracks" as a button above Cancel and "Save playlist". Pressing it slides the list over the filters, with a back button. "Add filter" opens its menu as a list from the bottom.

## Frames to draw

A new page "App · Dialogs", numbered 6.1 onward (Setup uses 5), dark and light by the file's mode:

| | Frames |
|---|---|
| Questions | Delete collection; unsaved settings; both as phone sheets |
| Small | Create collection (Folder); rename; analyze; export session; VirtualDJ import with an error; sampler bank |
| CDJ export | Ready, working, done with warnings, failed |
| Track editor | In the whole app; with an error; phone; scrolled to the end (6.34) |
| Smart playlist | In the whole app; new and empty; "Add filter" menu open; Tempo open; Key open; no deck playing; phone filters; phone results |
| Toasts | Message, success, warning, error with a line, question, and three stacked, in the whole app; beside the open track editor; phone |
| Parts | Toast, dialog frame, sheet frame, drawer frame, filter line and choice tile, as components on the pages Parts and Sections |

Dialogs that are not drawn follow the closest frame in the same group. Texts in the app decide what a question says; this document only sets how it looks and what its buttons are called. The ideas pages with the options were deleted after approval.

## Verification

- Every frame in dark and light: nothing cut off or overlapping, colours by name, and text contrast at least 4.5 to 1. Dialogs must stand out from the scrim in light mode, which was weak in the first drawings.
- Texts in Portuguese, which are longer, fit the buttons and titles of the translated dialogs.
- Press areas are 48 high on a phone, except menu rows (44).
- Earlier pages in `design.op` do not change, except for new components on Parts and Sections.

## Left to the builder

The names and split of components, the exact icons, and the wording of the short lines under choices, within the rules above.
