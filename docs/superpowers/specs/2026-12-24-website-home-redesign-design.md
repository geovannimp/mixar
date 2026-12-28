# Website home page redesign — Design

Items marked **(call)** were decided while writing this document, not by Geovanni. Everything else was chosen or approved in design review.

## Intent

The home page should look like the redesigned app and feel alive. It shows the app in one window, takes it apart while the visitor scrolls, and explains each part with real screens. It says plainly that Mixar is free, and it invites people to help build it without scaring those who don't write code.

## Design file

`docs/design/design.op`. Edit it in OP Studio through the `mixar-design` skill. Each frame has a number, which is the start of its name, and an id. Frame 1.1 and 1.3 are on the page "Website · Home page" (`pMBjh`); the rest are on "Website · Moving parts" (`JxWeh`). One frame shows both dark and light mode when you switch the file mode.

| Frame | Id |
|---|---|
| Home (1440 wide) | 1.1 `DwHaD` |
| Home on a phone (390 wide) | 1.3 `zr1Lc` |
| The app comes apart, five moments (2.1 to 2.5) | Board `n207`, "2.1 to 2.5 · The app comes apart" on "Website · Moving parts" |
| Two decks, four decks | 2.6 `CTNIs`, 2.7 `ydPwS`; the change plays on board `n180`, "2.6 to 2.7 · Two decks become four" |
| Two decks, four decks on a phone | 2.8 `BYbfk`, 2.9 `fgBbk` |
| Pad modes, all seven **(call)** | 2.10 `Q4vvq8` |
| Download on Linux, macOS, Windows | 2.11 `X2rDj`, 2.12 `eoTfC`, 2.13 `CSUDV` |
| Download on iPhone, Android | 2.14 `XMyxu`, 2.15 `dWHuG` |
| Phone menu **(call)** | 2.16 `ryp7x` |
| Button states **(call)** | 2.17 `SE147` |

Frames 2.10, 2.16 and 2.17 were drawn for this document and have not been reviewed. All the others are approved. The 2.1 to 2.5 board uses the real header.

Motion is drawn in `docs/design/design.op` on the website frames and the two boards. The reference is `docs/superpowers/specs/2026-12-27-website-motion-design.md`; the rules for all motion are in `DESIGN.md`, Motion. Where a frame and this document disagree on layout, this document wins; the motion spec gives the timing and order for every section.

## Related specs

The page shows the app after its redesign: `2026-12-22-top-bar-redesign-design.md`, `2026-12-22-decks-mixer-redesign-design.md`, `2026-12-22-library-redesign-design.md` and `2026-12-22-settings-redesign-design.md`. **Do not publish this page before that redesign is in a release (call)**, or visitors download an app that looks different from the one they saw.

## Goals

- One home page, in light and dark, for computers and phones.
- The visitor's own system is the first download offered.
- Every claim is true today. Planned things are called planned.
- The page works without a mouse, without JavaScript and with reduced motion.

## Non-goals

- New layouts for the docs, `/developers` and `/privacy`. In this work they get the new header, footer and buttons, and keep the rest. Their redesign is in `2026-12-25-website-other-pages-redesign-design.md`.
- A demo of the app that runs in the browser.
- Changes to analytics, beyond what the new links need.
- Phone apps. They are planned.

## Anti-goals

Tried and rejected in review:

- A crossfader or split screen as the theme of the page.
- 3D pads, and an exploded view that is hard to read.
- Reflections under the decks.
- Two and four decks as two separate pictures, one in each panel.
- Terminal commands in the contribute section.
- Opening the app only after the scroll ends.

## Current code

Paths are under `apps/website/`.

| What | Where |
|---|---|
| Home page | `src/pages/index.astro` |
| Sections it uses | `src/components/`: `Hero.astro`, `Ticker.astro`, `Features.astro`, `Stems.astro`, `Pricing.astro`, `Platforms.astro`, `DevelopersSection.astro` |
| Header, footer, page shell, theme switch | `src/components/Header.astro`, `src/components/Footer.astro`, `src/layouts/BaseLayout.astro` |
| Buttons | `src/components/ui/Button.astro` |
| Colours | `tokens/web.json` in the repository root, which generates `src/styles/tokens.css` |
| Stars, stem colours, square corners | `src/styles/global.css` |
| Stems player | `src/scripts/stem-demo-player.ts`, `src/scripts/stem-demo-ui.ts`, `public/demo/track.stem.mp4` |
| Click counting | `src/scripts/analytics-events.ts` (`PLACEMENTS`, `resolveDestination`) |
| Outside links | `src/consts.ts` |
| Publishing | `.github/workflows/pages.yml`, in the repository root |

## Design

Sizes are CSS pixels.

### Page

| | Computer | Phone |
|---|---|---|
| Used from | 1024 wide **(call)** | below 1024 **(call)** |
| Side margin | 40 | 20 |
| Content width | up to 1360, centred | up to 560, centred **(call)** |
| Section titles | 88 at 1440 wide | 48 |
| Body text | 16 to 20 | 15 to 18 |

- Titles and pictures shrink with the window between 1024 and 1440 **(call)**. Body text does not.
- Wider than 1440: section backgrounds fill the window and the content stays centred **(call)**.
- The header and footer use the 1360 width on every page, so they don't jump between pages. The docs text keeps `--max-width-content` **(call)**.
- Titles: Space Grotesk 700, line height 0.96, letter spacing -0.04em. Everything else: Outfit. Both fonts are already on the site.
- Buttons are full pills, 56 high in sections and 44 or 48 in tight places. Cards and pictures have 6 radius and a 1 px `--border` line. No shadows, except under the app parts and the decks.
- Icons are Lucide, as today.
- Remove the numbered eyebrows ("04 / Platforms") and the ticker from the home page. `/developers` keeps them.

**Colours**

| In the design file | On the website |
|---|---|
| `bg`, `secondary`, `card`, `border` | `--bg`, `--bg-elevated`, `--bg-card`, `--border` |
| `fg`, `muted`, `primary` | `--text`, `--text-muted`, `--accent` |
| `tint` | new `accent-tint`: `#CCFBF1` light, `#042F2E` dark |
| Big gray numbers | new `ghost`: `#E3E0D8` light, `#1B1B20` dark |
| Big gray 4 | new `ghost-strong`: `#D9D5CB` light, `#222228` dark |

- Add the new colours to `tokens/web.json` and generate the CSS. Text on `--accent` is white in light and `#042F2E` in dark.
- Stem colours come from the `--stem-*` variables, not from the drawing.
- Dark stays the default theme and a stored choice still wins, as today.

### Header

- Computer: logo; Features, Stems, Docs, Contribute; then theme, GitHub and Download buttons. Clear over the stars, and `--header-bg` with a bottom line once the page scrolls, as today.
- Phone: logo, theme button, menu button. The menu (2.16) lists the same four links, GitHub and Download. It closes with its button, Esc, or by choosing a link **(call)**.
- Features, Stems and Contribute go to `#features`, `#stems` and `#developers`. From other pages they go to `/#features` and so on. Keep these ids and `#pricing`, because other pages link to them. Header Download goes to the new `#download` **(call)**.

### Hero and the app coming apart

Frames 2.1 to 2.5. The hero and "One window, every control" are one pinned stage on a computer.

1. At the top the app is flat, straight and cut by the bottom of the window.
2. It starts to tilt with the first pixel of scroll. It opens **during** the scroll, not after it.
3. At the end its five parts float apart, numbered: 1 waveforms, 2 both decks, 3 mixer, 4 library. The four labels are under them.

The stage is 1440 × 900 and scales to fit the window. Scrolling 2100 px takes it from 0 to 1. The steps, as parts of that travel:

| Part | From | To | What happens |
|---|---|---|---|
| Hero text | 0 | 0.42 | Moves up 560. Fades out between 0.10 and 0.36 |
| App position | 0 | 0.62 | Moves from 520 to 14 below the top of the stage |
| Tilt | 0 | 0.80 | From flat to 17 degrees, fast at first |
| Parts move apart | 0 | 0.80 | 46 px gaps; the 1360 × 870 app scales from 1 to 0.576; mixer rises most (78), the rest 32 |
| Stars | 0 | 0.80 | Fade out |
| Title, numbers, labels | 0.74 | 0.90 | Fade in and rise 30 (title) or 24 (labels) |

Motion: see the motion spec, "Hero and the app coming apart". In OP Studio the board `n207` plays this on demand (`scroll`, 2100 ms, 1 ms per pixel). The pieces are cut from the flat booth picture; the ground fades in from 1050 to 1400 ms and the tilted picture from 1400 to 1680 ms. The header gets its ground in the first 40 px of scrolling. The title is 76 px at y 75, lower than in the old reference.

- It follows the scrollbar both ways and never plays on its own.
- Move only `transform` and `opacity`. If the changing blur under the parts drops frames, fade between two fixed shadows instead **(call)**.
- **Phone:** no pinned stage. The app is 700 wide and runs off the right edge. Below it, each numbered part is a flat picture under its own label.
- **Reduced motion or no JavaScript (call):** no pinned stage. The hero with the flat app, then the finished view from 2.5 as a normal section.
- The hero title and buttons are in the HTML, so the first paint does not wait for a script.
- Buttons: the first downloads for the visitor's system, with the same rules as the Download section. "Help build it" goes to `#developers`. On a phone the first button says "Download" and goes to `#download` **(call)**.

### Performance panels

- The large picture shows the chosen pad mode. The list at its right has seven modes: Cue, Roll, Jump, Sample, Stems, Keys, Shift. Cue is chosen at first.
- Choosing a mode changes the picture and the title and text under it. The page height does not change **(call)**.
- Phone: the modes are a row of buttons that scrolls sideways, under the picture.
- It is a tab list: arrow keys move between modes **(call)**.
- Loop, Grid and Jog below are pictures with a title and one line. They are not buttons.

| Mode | Short line | Text when chosen |
|---|---|---|
| Cue | Save and jump to marked points | Tap an empty pad to save the spot you are at. Tap it again later to jump back there and play. |
| Roll | Loop only while you hold the pad | Hold a pad to repeat a short piece of the track. Let go, and the track carries on as if it had never looped. |
| Jump | Move ahead or back by beats | Tap a pad to skip 1, 2, 4 or 8 beats ahead. The bottom row goes back by the same amounts. |
| Sample | Fire up to eight sounds | Drag a sound from your library onto a pad. Tap the pad to play it over the track. |
| Stems | Mute or solo drums, bass, vocals | The top row mutes one part of the track. The bottom row plays one part alone. |
| Keys | Play a cue at another pitch | Choose a saved cue, then hold a pad to play it higher or lower, like the keys of a piano. |
| Shift | Change the key of the track | Tap a pad to move the whole track up or down in pitch. The tempo stays the same. |

The texts for the six modes after Cue are **(call)**.

Motion: see the motion spec, "Performance panels". Lit pads use `$on-accent` dark ink on the saved cue and sample colours; white is hard to read on yellow, green and cyan.

### Two decks, or four

One preview, always in the centre of the screen, on top of both panels.

| | Two decks chosen | Four decks chosen |
|---|---|---|
| Panel widths at 1440 | 940 and 500 | 500 and 940 |
| Preview | A and B, 1161 × 280, from 426 | A and B from 280, C and D from 580 |
| Gray title | "Or four" | "Two decks" |

- The section is 920 high in both. Only the panels change width. The decks keep their size: A and B move up, and C and D come out from under them.
- Motion: see the motion spec, "Two decks, or four". The change every 8 beats stops for good when a visitor uses a control, and phones change only when tapped.
- Pointing at a panel with a mouse chooses it, and so does a click or a tap. The choice stays when the pointer leaves. The decks don't react to the pointer.
- Keyboard focus alone does not choose a panel; Enter and Space do **(call)**. The panels are buttons with `aria-expanded`.
- **Phone:** the panels are stacked, and tapping one opens it and closes the other. The open panel shows its decks one under the other, 350 wide. The closed one is 160 high, with its title, text and an arrow. The section is 696 high with two decks and 1060 with four.

### Stems

- "Play Hittin Hard" plays the demo track the site already has. While it plays the button says "Pause Hittin Hard" **(call)**.
- Under the button: "Demo track from the Native Instruments free Stems pack.", with "Native Instruments" linking to `NI_STEMS_URL`, as today.
- Four rows: Drums, Bass, Other, Vocals, each with its waveform, Mute and Solo. A line crosses all four at the current time.
- Mute and Solo work as they do now, before and during play. All four parts are on at first **(call)**; the drawing shows Other muted as an example. A muted waveform is gray.
- Build the waveforms from the real track, as today. Load the track only when today's code would.
- Remove the video band, the pads, the disc and the connecting lines from this section.
- Motion: see the motion spec, "Stems". On a phone the playhead is one short line per waveform.

### Library, small screens and price

- Library: the picture runs off the right edge. Keep "New, and not yet tested on real players" until USB export has been tested on real CDJ or XDJ players. Say that Rekordbox imports bring hot cues and loops; Mixxx imports do not.
- Small screens: picture at the left, starting at the edge of the window. The text says that phone apps are planned.
- Price: the big gray `$0` is behind the title and hidden from screen readers. The title already says "Free." **(call)**
- Motion: see the motion spec, "Home page" (Library, Small screens, Price).

### Download

The visitor's system gets the big teal card, and the others get small cards.

| Visitor | First card | Then |
|---|---|---|
| Linux, macOS, Windows | That system, "Your system", "Download for …" | The other two with Download; iPhone and iPad, Android as "Planned" |
| iPhone, iPad, Android | "The app is planned, not ready yet", "Follow on GitHub" | "On your computer" with Copy link; the three systems without buttons; the other phone as "Planned" |
| Unknown, or no JavaScript **(call)** | Linux, without the "Your system" label | As on a computer |

- An iPad can say it is a Mac. Check for touch support as well **(call)**.
- Phones have no download button until there is an app to download.
- "Copy link" copies `https://mixar.top` and says "Copied" for 2 seconds. "Follow" goes to the GitHub repository **(call)**.
- Download buttons link to the file itself. The file names contain the version, so read the latest release, its files and their sizes from GitHub when the site is built. Pre-releases count: today all releases are pre-releases. If GitHub does not answer, link to `RELEASES_URL` and leave the sizes out **(call)**.
- Publishing a release must rebuild the site, or the page keeps offering the old version. `pages.yml` only deploys from `main`, and a release runs from its tag, so a `release` trigger there would build and never publish. Use a small workflow that runs on `release: published` and starts `pages.yml` on `main` **(call)**.
- Keep the warnings: "Early build, not notarized yet" for macOS, "Early build, SmartScreen warns" for Windows, and the line that says the version is a pre-release. Hide that line once the latest release is not a pre-release.
- Motion: see the motion spec, "Home page" (Download).

### Contribute and footer

- Same stars as the hero, so the page ends as it began. Motion: the stars drift and, on a computer, the six icons float, as in the hero; see the motion spec, "Home page" (Contribute).
- "Open GitHub" goes to `GITHUB_REPO` and "Developer guide" to `/developers`.
- Four cards, and each whole card is a link **(call)**: Report a bug → `ISSUES_URL`; Add your controller → `/docs/developers/midi-mappings`; Write code → `/developers`; Improve the docs → `apps/website/src/content/docs` in the repository.
- "The DDJ-400 works today" is true while `mappings/` holds only that controller. Update the text when more are added.
- Footer: logo, one line about the licence and analytics, and links to Docs, Troubleshooting, Developers, GitHub, License and Privacy.

### States

Frame 2.17, all **(call)**.

- Main button: `--accent`; pointed at, `--accent-hover`.
- Other buttons: `--bg-card` with a line; pointed at, `--border-hover` line.
- Chosen Mute or Solo: `--text` fill with `--bg` text.
- Keyboard focus: 3 px `--accent` outline, 3 px away from the button.

## Constraints

- Every colour comes from a variable, and both themes work in every section.
- Section pictures exist in light and dark. Load only the one for the current theme, sized for the screen, and only when it is near, except the hero's.
- Every press target is at least 44 high.
- The page keeps working after moving between pages: scripts start on `astro:page-load` and stop before the swap, as the current ones do.
- The app pictures use made-up tracks, artists and collections. Never show a real person's library or real artists, in real captures too. Their waveforms were computed from the demo track with the app's own formula, so they look like the real ones.
- Source pictures are in `docs/design/images/website/`. The light ones are recoloured drawings, not real screens. **Replace all app pictures with captures of the released redesign before publishing (call).**

## Verification

- Add the new `data-placement` names to `PLACEMENTS`. Links to release files must count as `releases`; today they would count as `repo`. Add tests for both.
- New tests: which download comes first for each system, for an iPad that says it is a Mac, and for an unknown system; the build when GitHub does not answer.
- Remove what is no longer used, with its tests: the old section components, `hero-mobile-tilt.ts`, `deferred-hero-tilt.ts`, `stem-connector-flow.ts` and `deferred-stem-connector-flow.ts`. Keep `Ticker`, `SectionHeader`, `FeatureCard` and `ghost-word.ts`, which `/developers` uses, and `mixar-banner.png`, which is the social card.
- Run `npm run test -w website`, `npm run check -w website`, `npm run build -w website` and `npm run tokens:check`.
- Compare with 1.1 at 1440 and 1.3 at 390, in dark and light mode. Also check 1024, 768, 1920 and 320 wide: nothing overlaps and the page never scrolls sideways.
- Compare the scroll with board `n207` (clip `scroll`) in OP Studio and the motion spec, on a computer and with a slowed-down processor.
- Go through the page with the keyboard only, with reduced motion, and without JavaScript.
- Open `/developers`, `/privacy` and a docs page in both themes: only the header, footer and buttons changed.
- Update `DESIGN.md`: the website's layout, hero, buttons and motion, the square corners rule, and the rule about showing the in-development status in the hero. That status is now next to the downloads.
- Update the platform status in `PRODUCT.md`: it still says macOS and Windows are not available, but releases have installers for both.

## Left to the builder

Component and file boundaries, how the scroll is driven, and the order of work.
