# Website: docs, Developers, Privacy and page not found — Design

Items marked **(call)** were decided while drawing or writing this, not by Geovanni. The direction of all five pages was approved; the drawings have not been reviewed yet.

## Intent

Someone who leaves the redesigned home page should feel they are still in the same place, and find their answer faster. Today the docs home shows twelve equal cards and no search, no article has a picture, Developers repeats what the home page says, and Privacy hides its short answer in long paragraphs.

## Design file

`docs/design/design.op`, page "Website · Other pages". Edit it in OP Studio through the `mixar-design` skill. Each frame shows both dark and light mode when you switch the file mode.

| Frame | Computer (1440) | Phone (390) |
|---|---|---|
| Docs home | 3.1 `i65hnw` | 3.3 `nJ7hg` |
| Docs article, with a labelled picture | 4.1 `SHkXU` | 4.5 `VzV8j` |
| Developer article, with a table and code | 4.3 `RjR3F` | |
| Docs menu | in 4.1 | 4.7 `aY1FK` |
| Docs search | 4.9 `Ub0uZ` | |
| Developers | 5.1 `KQ7B0` | 5.3 `V3Uw26` |
| Privacy | 6.1 `K1vKLe` | 6.3 `T3Av95` |
| Page not found | 7.1 `AHgbQ` | 7.3 `YVueJ` |

Shared parts are on the page "Website parts": Header, Docs search, Guide link, Docs menu item, Docs audience, Docs note, Docs previous and next, Developer guides, Silent waveform, and the "pin" size of Number. Where a frame and this document disagree, this document wins.

Motion is drawn in the same file. Its timing and order for these pages are in `docs/superpowers/specs/2026-12-27-website-motion-design.md`, and its rules are in `DESIGN.md`, Motion. Docs articles, the docs menu and docs search do not move.

## Goals

- The header, footer, headings, colours, buttons and cards of the home page on every page.
- Search is the first thing on the docs home.
- All current docs pages, addresses and `#` links keep working.
- The privacy page answers in one screen, and its full text keeps its meaning.

## Non-goals

- Rewriting the docs articles. The article text in the frames is shortened to show the layout. Keep the text in `src/content/docs`.
- Changes to what search finds or how it ranks.
- Changes to analytics, beyond the new `data-placement` names.

## Anti-goals

- Stars, moving parts or large pictures in articles. Stars appear only on Developers.
- Docs home cards that all look equally important.

## Order of work

This builds on `2026-12-24-website-home-redesign-design.md` and needs its header, footer, buttons and colours first. It replaces that document's rule that these pages get only the new header, footer and buttons. **Do not publish the app pictures before the redesigned app is in a release (call)**, for the same reason as the home page.

## Current code

Paths are under `apps/website/src/`.

| What | Where |
|---|---|
| Docs home | `pages/docs/index.astro` |
| Article page and layout | `pages/docs/[...slug].astro`, `layouts/DocsLayout.astro` |
| Docs menu | `components/docs/DocsNav.astro`, `components/docs/DocsNavNode.astro` |
| Search | `components/docs/DocsSearch.astro`, `scripts/docs-search.ts` |
| Notes and tables | `components/docs/Callout.astro`, `components/docs/DocsTable.astro` |
| Topics and their order | `lib/docs.ts` |
| Developers | `pages/developers.astro`, `components/Dev*.astro`, `components/ArchitectureDiagram.astro` |
| Privacy | `pages/privacy.astro` |
| Page not found | none; GitHub Pages shows its own |

## Design

### Every page

- Content is 1360 wide with 40 at the sides, like the home page. On a phone, 20 at the sides.
- Page titles: `font-title` 112 on a computer and 60 on a phone. Section titles 72 (56 for the developer guides) and 44 (40 for the developer guides). Article titles 72 and 52; headings inside articles 34 and 28.
- Reading text is 18 with a line height of 1.65 on a computer, 17 on a phone.
- The header is clear over stars. On articles it has a line under it, because the menu and text scroll below it.

### Docs home

- Left: "How Mixar works", one line of text, and search. Right: "New to Mixar? Start here".
- Start here links: Install Mixar → `/docs/users/getting-started`; Set up your sound → `/docs/users/getting-started/audio-setup`; Load the first track → the "Load a track" heading of the install page; No sound? → `/docs/users/getting-started/troubleshooting`.
- "Point at what you want to know": pointing at a row, or focusing it, fills the row with `tint` and draws a 3 px `primary` frame around that part of the picture. Pointing at a part of the picture chooses its row. The first row is chosen at the start **(call)**; frame 3.1 shows the third one pointed at. Clicking either opens the guide.
- Rows: Waveforms → `/docs/users/decks/jog-and-waveform`, Decks → `/docs/users/decks`, Performance pads → `/docs/users/performance-pads`, Mixer → `/docs/users/mixer`, Beat FX → `/docs/users/mixer/beat-fx`, Library → `/docs/users/library`.
- The rows are the links. The picture's areas repeat them for the mouse only, and are hidden from keyboards and screen readers **(call)**.
- "Every guide" lists every user page by topic, from `lib/docs.ts`, never typed by hand. A topic name opens its overview, so the overview is not listed again. Columns fill top to bottom: Getting started and Decks, Performance pads and Stems, Library and Mixer, Settings.
- Phone: the picture has no numbers and is not a link. Topics open and close, and Getting started is open. A topic's name is its button there, so its list starts with "Overview", and the count includes it **(call)**.
- "Build on Mixar" lists the developer topics with their page counts. "Developer page" goes to `/developers`.

### Docs articles

- From 1280 wide: menu 260, text 720, "On this page" 220. Between 1280 and 1440 the gaps shrink first, then the text **(call)**.
- From 1024 to 1279: menu and text. "On this page" becomes a button that opens a list, under the introduction, as on a phone **(call)**.
- Below 1024: the bar in 4.5 stays under the header. Its left button names the current topic and opens the menu (4.7); the right one opens search.
- Menu: Users or Developers at the top; each opens the other docs home section's first page (Install Mixar, or the first developer topic) **(call)**. Only the current topic is open. Other topics open in place without leaving the page.
- The current page is a `tint` pill. Pages inside pages, such as `[inputs]`, are indented by 20 more.
- "On this page" marks the heading being read. It lists the second and third heading levels, as today.
- An overview page uses its topic's name as title: "Decks", not "Overview". The menu still says "Overview" **(call)**.
- "Improve this page on GitHub" opens the page's own source file for editing. New link **(call)**.
- Previous and Next stay inside the topic, as today.
- Code blocks have a bar with the language or file name and a Copy button that says "Copied" for 2 seconds **(call)**. Long lines scroll inside the block. Keep the current syntax colours if they pass the contrast check on `card`; the frame's colours are a guide.
- Wide tables scroll inside their frame on a phone.

### Labelled pictures

- Only in the overviews of Decks, Mixer, Library, Performance pads, Stems and Settings. Frame 4.1 is the pattern; the other five are not drawn. Other articles and the developer docs stay text only.
- A picture sits on `secondary`, 24 from the edge. Pins are solid `primary`, at most six, and never cover a value or a label. The captions below repeat the numbers, so the picture works without the pins.
- There is a light and a dark picture; load only the one for the current theme. Its text alternative names what is shown. Pins are hidden from screen readers.
- The pictures use made-up tracks, artists and collections, as on the home page.
- **Use captures of the released redesign (call).** Update the overview texts at the same time, because they describe the old deck.

### Search

- The same dialog on every docs page, on the docs home and on Page not found. Those two start on "Users".
- Ctrl K, or ⌘ K on a Mac, opens it. Arrow keys, Enter and Esc work as today. Each result has the page, its topic and one line.
- On a phone it fills the screen, with a close button instead of "Esc" **(call)**.

### Developers

- For people ready to write code. The home page already invites everyone else.
- "Open GitHub" → `GITHUB_REPO`. "Find a first issue" → `CONTRIBUTING_URL`, GitHub's list of first issues. If that list is empty when you build this, use `ISSUES_URL` and say "See open issues" **(call)**.
- "Run it" shows the README's five commands. Copy takes all five, without the `$`. Check them against `README.md` when building. The README link goes to `QUICK_START_URL`. Say "on Linux" until the README explains macOS and Windows.
- "How it fits together" replaces the current diagram and is drawn in the page, not as a picture. The last row shows what each part connects to outside Mixar. "Read the tech spec" → `TECH_SPEC_URL`.
- "Pick a part": each row opens its folder on GitHub, in `main`. For "Sound", open `crates` **(call)**. "Controllers" opens `/docs/developers/midi-mappings` instead **(call)**.
- The "Download", "Star" and "Get involved" parts of today's page go away; the header and home page have them.

### Privacy

- One sentence that says no personal information is collected, three short answers, one table, then the full text with "The full text" list beside it. On a phone the table becomes one card for the website and one for the app, and the list is left out.
- **The full text keeps every statement of today's page, except the one about MIDI controllers below.** The frames show a shortened sample and a note that says so; the note is not part of the page. The user agent, the daily hash and IP address, the error report details and "Turning it off" must all stay.
- The page says why data is collected: in the short answers and in the table's "Why" row. Asked for in review.
- Today's page promises that MIDI controller identifiers are never collected. Remove that promise: Mixar may later count which controllers are used most. Nothing collects them today, so do not say that they are collected. **Before that starts, add it to the table and the full text (call).** It must follow the same switch, and send the controller's model only, never a serial number **(call)**.
- "We never collect personal information" needs the full text about the browser version and IP address beside it: they are used once to make the daily code, and the IP address is not kept.
- The short answer about music says that an error report can name one damaged file. Do not shorten that away.
- Today's page says "Settings → UI → Analytics". The switch is in Settings → Privacy, so correct it. Read `2026-12-22-settings-redesign-design.md` for its place after the app redesign.
- "PostHog, in the EU" must match `resolvePosthogHost()`. If the site is built with another host, show the host instead **(call)**.

### Page not found

- New `pages/404.astro`, which builds `404.html`; GitHub Pages serves it for any missing address.
- A full-width deck waveform with nothing on it: bar lines, beat lines, the playhead in the middle and a flat line with a trace of noise. Under it, centred: "Silence", one sentence, search, "Home page" and "All guides". Chosen in review; an empty deck, a record and several illustrations were rejected.
- The beat lines and the flat line scroll slowly past the fixed playhead, like a playing track **(call)**. The line never gets louder, and the page never plays sound **(call)**.
- With reduced motion, or without JavaScript, the waveform stands still and looks like the frame.
- The waveform is decoration: hidden from screen readers and skipped by the keyboard. The page's heading is "Silence", and the page title is "Page not found" so that tabs and screen readers say what happened **(call)**.
- On a phone the waveform is 240 high instead of 420, and the buttons are full width, one under the other.
- It must not be in the sitemap or be indexed by search engines.

## Constraints

- Every colour comes from a variable, and both themes work everywhere.
- Every press target is at least 44 high.
- Without JavaScript: every link works, menu topics open (`<details>`), the picture shows its numbers, and the search field is hidden.
- With reduced motion nothing slides or fades.
- Pages keep working after moving between them, as the home page spec describes.

## Approaches

1. **Same look, different jobs (picked).** The home page's type, colours and cards; each page is arranged for what people come to do. Articles stay calm.
2. New header, footer and buttons only. Cheapest, and it was the first plan, but the pages would keep the problems above.
3. The home page's motion and large pictures everywhere. Closest to the home page, but tiring to read and slow to maintain across 60 articles.

For pictures in articles, text only was also offered: less to update when the app changes. Pictures in overviews were picked.

## Verification

- Add the new `data-placement` names to `PLACEMENTS` and remove the ones no longer used.
- New tests: every user page appears once in "Every guide"; each link of Start here and of the app picture exists; an overview uses its topic name as title; the edit link points to a file that exists.
- Remove what is no longer used: `Dev*.astro`, `ArchitectureDiagram.astro`, and `Ticker`, `SectionHeader`, `FeatureCard` and `ghost-word.ts` if the home page no longer uses them either.
- Run `npm run test -w website`, `npm run check -w website`, `npm run build -w website` and `npm run tokens:check`.
- Compare with the frames at 1440 and 390. Also check 320, 768, 1024, 1280 and 1920: nothing overlaps and the page never scrolls sideways.
- Go through each page with the keyboard only, with a screen reader, with reduced motion and without JavaScript.
- Compare the old and new privacy text statement by statement. Only the MIDI controller promise is gone.
- Open a missing address, and check that the waveform scrolls, and that it stands still with reduced motion.
- Open a wrong address on the published site and check that the new page shows.
- Update `DESIGN.md` where it describes the docs, Developers and Privacy.

## Left to the builder

Component and file boundaries, how the chosen part of the picture is drawn, and the order of work.
