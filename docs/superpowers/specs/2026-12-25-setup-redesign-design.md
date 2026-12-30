# First-run setup redesign

Drawn in `docs/design/design.op`, page "App · Setup". Its components are on the page "Parts", named "Setup / ...".

## Goal

Match setup to the new look. It was already quick, so the steps stay, except that language moves to the title bar.

## Steps

| Step | Frame | What it asks |
| --- | --- | --- |
| Welcome | 5.1 | Nothing |
| Appearance | 5.2 | Theme and accent color |
| Controllers | 5.3 | Which controllers to trust. Only shown when Mixar finds a mapped one |
| Library | 5.4, 5.5 | A music folder, or a library to import |
| Privacy | 5.6 | Share nothing, or share app launches and error reports |
| Ready | 5.7 | Nothing. Three tips |

That is five steps, or six with a controller. Sound is not part of setup.

## Layout

- **Centred.** Headline, one line of text, then the choices as cards with a picture. Back, progress and Continue are at the bottom.
- **Cards.** Up to 372 wide, picture 200 high, 24 apart. Wide-window card rows stay side by side and shrink equally to fit the available width, capped at their design width and centered. The picked card has the accent outline, the tint and a check mark.
- **Narrow windows and phones (5.8 to 5.14).** Each card becomes a row, 88 high, with a small picture on the left. The rows are stacked.
- **Short windows, such as a phone on its side (5.15).** The same rows, next to each other — for windows at least 720 px wide and under 560 px tall; narrower short windows stay stacked.
- If the content is still too tall, it scrolls. The title bar and the bottom buttons stay in place.

## Progress

- Dots only, with no names or numbers. One dot for each step, 8 wide and 8 apart. The current one is longer (32). It is the same on every screen size.
- Finished and current dots use the accent color. Later dots are gray.
- Moving on makes the next dot grow and the last one shrink. With reduced motion they change at once.
- The dots are not buttons. Back is how you return to a step.
- Screen readers hear "Step 3 of 5", as today.

## Language

- A button in the title bar, on every step: "Language", then the current language. It uses the accent color. On a phone the word "Language" is left out.
- It opens a menu with System language, English and Português (Brasil). The app changes as soon as one is picked.
- Screen readers always hear "Language" and the current language.

## Pictures

- They are plain blocks, like the layout pictures in Settings today. They are not pictures of the app.
- A controller is three Lucide icons: `disc-3`, `sliders-vertical`, `disc-3`. All three are gray (`muted`). It is the same for every model.
- The waveforms in the theme picture are a few thick gray bars. They do not use the accent color.
- Each theme card paints the same picture with that theme's colors. System shows both halves.
- The accent color comes from the current choice, so the buttons and highlights in the pictures change when it does.
- They are decoration, so screen readers skip them.

## Behaviour

- **Appearance:** one choice each for theme and accent. The whole window changes at once, as today.
- **Controllers:** one card for each controller. Clicking a card trusts it, and clicking again stops trusting it. Cards are not trusted at first; 5.3 shows one after it is picked. Up to three fit on a row, shrinking to fit; more than three wrap to a new centered row.
- **Library, something found (5.4):** the found libraries are the main choice, as two large cards, 460 wide. With only one found, it is one card in the middle. The folder is a smaller button below them, and it opens the folder picker. Clicking a library card starts today's import, with the same confirmation. A card is busy while it works, then gets the check mark. The folder button does the same and then names the folder it added. If something fails, it goes back to how it was and a toast says why.
- **Library, nothing found (5.5):** only the folder card, with a generic line that says no other mixing software library was found and it can be checked in Settings. The same generic line shows when one library is found and the other is missing; when both are found no missing line shows.
- **Library, still looking:** only the folder card, without the "not found" line.
- **Privacy:** "Share nothing" is picked at first, as today. The copy states what is sent: app launches and error reports, and that your music files are never uploaded, with absolute file paths removed from error reports (checked against `crates/analytics`).
- **Ready:** the tips are plain text with an icon: no card, no outline, no hover. They must not look like the cards you can click. "Skip setup" is hidden here.
- **Skip setup, Enter and the left arrow key** work as they do today.
- **Motion:** the words on Welcome drift, and steps fade as today. With reduced motion, both stand still.

## Text that changed

- Library headline is "Bring your library" when a library is found, and "Bring your music" when not.
- Privacy headline: "Your data stays here" is now "Your data, your choice", because the old one is not true for someone who picks sharing.
- Privacy now says why Mixar asks and what is really sent: app launches and error reports, with your music files never uploaded and absolute file paths removed from error reports. It no longer claims personal information is never included or calls the option anonymous: the tile is "Share app data" because an opted-in install persists a random identifier (`distinct_id`) across launches. The persistent identifier itself remains a product/legal follow-up.
- `docs/design/design.op` frames 5.6 and 5.13 still carry the earlier drawn privacy copy pending a design workflow update.
- Every new text needs a Portuguese version.

## New colors

`glow` and `glow-end` in `design.op` paint the light behind the headline. In the app they come from the accent color.

## Docs to update when it is built

`apps/website/src/content/docs/users/getting-started/overview.mdx` lists Language as a step and describes the old layout.
