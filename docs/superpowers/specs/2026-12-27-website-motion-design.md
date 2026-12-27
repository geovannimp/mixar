# Website motion — Design

Every section of the redesigned website moves, and all of that motion is drawn in `docs/design/design.op`. Lines marked **(call)** were decided while writing and can be changed in review.

## Why

Almost every section of today's website moves. The redesign only described motion for the hero, the two-or-four-decks section and the "Page not found" waveform. Building it as drawn would be a step back. The motion also lived in a separate HTML page, outside the design file.

## Goals

- Each home page section shows its feature working, and the main ones keep playing while they are on screen.
- OP Studio is the only motion reference. Someone can press play there and see each section move.
- Visitors can stop the motion.

**Not goals:** building the website (this changes the design and its documents only), moving anything in the app, or copying today's animations.

**It has failed if** the motion makes the text hard to read, hides content when a script fails, or makes the page slow.

## What OP Studio can do

Tested on a copy with 0.11.0:

- A layer or a whole component instance can fade, move, grow, turn and change colour. It can start when it comes into view, on demand, or repeat for ever.
- A piece **inside** a component instance cannot move on its own. So a pad lights up through a lit layer on top of it, and the jog wheel turns through its own marker layer. These layers are drawn straight in the section's frame.
- Where an extra layer is not enough (the Download cards, the lines of the empty waveform), that frame uses the component's direct parts instead of the whole component. The parts stay instances, so they still follow their own components **(call)**. Motion is never put on a shared component.
- It cannot follow the scrollbar, tilt a flat screen in 3D, or react to a pointer.

## Rules for all motion

The rules for every website and app motion — beat, entrance, distance, steps, loops, what may change, flashing, visitor first, the pause button, reduced motion and no JavaScript — are in `DESIGN.md`, Motion. This document gives each section's order, times and distances.

## Home page

| Section | Entrance | Then repeats |
|---|---|---|
| Header | None | None |
| Hero | Title, text and buttons rise one after another when the section appears. The app is there from the first paint | Stars drift 40 px and back in 60 s. On a computer the four icons float 12 px up and down in 7 s, each at its own point in the cycle. A phone has stars only |
| One window, every control | Follows the scroll, as below | None |
| Performance panels | Title, then the large picture and the mode list, then the three small panels | See "Performance panels" |
| Two or four decks | Title and text rise, then decks A and B | Changes between two and four decks every 8 beats, with the movement already approved (0.6 s, C and D fade in over 0.35 s) |
| Stems | Title and text, then the four rows from top to bottom. Each waveform is uncovered from left to right in 1.2 s | See "Stems" |
| Library | The picture comes in from the right, then its three captions | A 1.33 px `$primary` line (0.68 px on a phone) around a track card moves to the next one every 2 beats, through the first three cards of the first column. One round is 6 beats (3600 ms), starting 600 ms after the picture enters: 2 beats per card, 72 ms crossfades, and the first card fades in over 36 ms and the third fades out over 36 ms so the loop closes. Night Ferry stays the selected track; the moving line only points at cards and is not the selection. The cards run off the right edge, as drawn |
| Small screens | The picture comes in from the left, then the text | A 16-beat round (9600 ms) holds the phone layout (`s1FdG`, 932 × 430) for 7 beats, fades over 1 beat (0.6 s) to the tablet layout (`nyWkV`, 1024 × 768, shown whole at 573 × 430), holds the tablet for 7 beats and fades back over 1 beat. The tablet stays opaque behind the phone; only the phone fades. Both start at the left edge; on a phone they are 350 and 215 wide. The tablet is a new picture, `app-*-tablet`, made by `refresh-website-pictures.py` |
| Price | The big `$0` stays still behind the title, then the six facts | None: a still moment **(call)** |
| Download | The visitor's own system lands first: it rises and grows from 0.96. Then the other cards | None: people choose here **(call)** |
| Contribute | Title and text, buttons, then the four cards | The stars at the top and bottom drift, and on a computer the six icons float, with the hero's timing. A phone has stars only, as drawn |
| Footer | None | None |

Loops on the home page start on a 600 ms beat grid: 1000 ms after the section appears (1600 ms for Stems, whose entrance is longer), except Library and Small screens, whose loops start 600 ms after their picture enters; the stars and icons start at 0. Each beat is 600 ms from there. The hero and Contribute icons have their own phase delays (1750 ms apart over 7 s in the hero; 1167 ms apart in Contribute).

### Hero and the app coming apart

The movement in `2026-12-24-website-home-redesign-design.md` does not change: it follows the scrollbar both ways and never plays by itself. The angles and heights stay in the home page spec.

In OP Studio it is one 1440 × 900 board `n207`, "2.1 to 2.5 · The app comes apart", on the page "Website · Moving parts", for both themes. It plays on demand with the Manual clip `scroll`, and **1 millisecond is 1 pixel of scrolling**, so the timeline is 2100 ms long.

- The header gets its 80 px `$bg` ground and its 1 px `$border` line in the first 40 px of scrolling (40 ms).
- The five flat pieces are cut from the flat booth picture `booth-{d,l}.webp`: each is a clipped frame holding the whole flat picture, so the contents scale with it. They stay opaque until 1680 ms and are hidden behind the picture at 1681 ms.
- The `$booth` ground fades in from 1050 to 1400 ms. The tilted picture `app-*-parts.jpg` at 71% of its size fades in from 1400 to 1680 ms, eased, over the pieces. The picture is as large as the pieces it replaces.
- The title is 76 px at x 270, y 75, below the 80 px header line and lower than in the old reference. The title and the four labels (each with its number) are separate layers over the picture; they fade in and rise from 0.74 to 0.90 (1554 to 1890 ms), the title 30 px and the labels 24 px.
- A note beside the board says the angles are in the home page spec and 1 ms is 1 px of scroll.

### Performance panels

The large picture plays the chosen mode. Pads light up through lit layers over the picture; each lit pad fades in over 80 ms and out over 240 ms. One round is 8 beats (4800 ms). On the home page it starts at 1000 ms.

| Mode | Pads that light, one per beat unless noted |
|---|---|
| Cue | 1, 2, 3, 4, 5, then three beats of rest |
| Roll | 3 held for 4 beats, then 2 held for 4 |
| Jump | 1, 1, 2, 2, then 5, 5, 6, 6 |
| Sample | 1, rest, 2, rest, 3, rest, rest, rest |
| Stems | Vocals stays muted, as drawn; Bass and then Other are muted as well, each for 4 beats, because mutes work independently |
| Keys | 1, 3, 5, 8, 5, 3, 1, rest |
| Shift | 1, 2, 3, 4, each for 2 beats |

Pads count from the top left: 1 to 4 above, 5 to 8 below. The demo does not change the mode by itself. Choosing another mode is not "using the control" here: the new mode starts its own round.

- **Lit pads:** saved cue and sample pads are solid `$cue-red`, `$cue-orange`, `$cue-yellow`, `$cue-green` and `$cue-cyan` with `$on-accent` dark ink (white is hard to read on yellow, green and cyan). Neutral pads are `$primary` with `$on-primary`; the stems mutes are `$stem-*` with `$on-stem`. All are existing variables.
- **Loop panel:** the chosen length moves 4, 8, 16, 8, two beats each, with an 80 ms fade-in on the beat and a 240 ms crossfade before it.
- **Grid panel:** the "Set downbeat" button lights on every fourth beat (local 1800 and 4200 ms).
- **Jog panel:** the marker turns once in 1.8 s, the speed of a 33⅓ record.

The design file draws the Cue round on the home page. The six other modes play on their cards in frame 2.10 (`Q4vvq8`), starting at 0 ms.

### Two decks, or four

The change every 8 beats stops for good when a visitor points at, taps or chooses a panel. On the home page the 16-beat loop (9600 ms, starting at 1000 ms) moves to four at local 4800 ms and back at local 9000 ms, so the return lands on the seam. The design plays both directions on one board, `n180`, "2.6 to 2.7 · Two decks become four", with Manual clips `to-four` and `to-two` (600 ms each, C and D fade 350 ms). Phones do not change by themselves, because the section's height would change.

### Stems

The section shows what its title says: it takes the other parts away until the vocals are alone.

1. The playhead crosses the waveforms from left to right in 16 beats (9600 ms, starting at 1600 ms). It fades in over the first half beat and out over the last half beat, and all parts come back over the last half beat (9300 to 9600 ms), so the next crossing starts without a jump.
2. On a computer the playhead is one 2 × 624 px line across all four rows. On a phone it is four short lines (2 × 72 px), one per waveform, clear of the row names and the Mute and Solo buttons.
3. During one crossing: beats 1 to 4, all parts on. Beats 5 to 8, Other is muted. Beats 9 to 12, Bass as well. Beats 13 to 16, Drums as well, so only Vocals keeps its colour.
4. A muted part turns gray, and its Mute button looks chosen. Mutes begin on the beat and fade over 80 ms.

There is no sound. Screen readers are not told about the demo, and the real buttons keep their real state. Pressing Play, Mute or Solo ends the demo and shows the real player with all four parts on.

## Other pages

| Page | Entrance | Then repeats |
|---|---|---|
| Developers | Title, text and buttons. Then each section's title and its content. The setup commands appear line by line, 300 ms apart, once | In "How it fits together" a dot goes from App to the Event bus, splits into three that reach Engine, Library and Controllers together, and comes back the same way. One round is 8 beats (4800 ms, starting at 1000 ms). On a phone the diagram has no dot: the upper arrow, the lower arrow and the three outlines light up on beats 1, 2 and 3, then the outlines, lower arrow and upper arrow on beats 6, 7 and 8, with beats 4 and 5 at rest |
| Docs home | Title and search, then each section | In "Point at what you want to know" the highlight moves to the next part every 4 beats. One round is 24 beats (14.4 s, starting at 1000 ms) and starts on the third part as frame 3.1 is drawn; the old part fades out over 240 ms before the beat and the next fades in over 80 ms on the beat. It is on the computer only (the phone frame has no highlight or loop). It stops for good when a visitor points at a part or moves keyboard focus there |
| Privacy | Title, then the three short answers, then the table as one block. The full text and its list of contents do not move | None |
| Page not found | "Silence", its text and buttons | The bar lines, beat lines and flat line move together past the fixed playhead: a 4-beat bar (2400 ms, starting at 1000 ms) moves 480 px on a computer and 288 px on a phone, then repeats without a jump |
| Docs articles, docs menu, docs search | None | None: these are for reading |

The page change between pages stays as it is today.

## Phones

Same order and same loops, with the shorter distances. The phone has no floating icons in the hero or Contribute, and its Developers diagram has no dots. The app does not come apart: the One window title and each numbered part and its caption rise one after another as it is reached. Two or four decks changes only when tapped. The docs home has no highlight. Mode buttons and the library picture never scroll sideways by themselves.

## In the design file

- Entrances and loops are drawn on the real frames: `DwHaD` and `zr1Lc` (home), `Q4vvq8` (2.10 pad modes), `KQ7B0` and `V3Uw26` (Developers), `i65hnw` and `nJ7hg` (docs home), `K1vKLe` and `T3Av95` (Privacy), `AHgbQ` and `YVueJ` (Page not found). They start when they come into view.
- The two boards above are new: `n207` and `n180`. They play on demand with the named Manual clips `scroll`, `to-four` and `to-two`.
- A still frame looks as it did before motion, apart from the pause button and the fixed clipped-text widths. Layers that exist only for motion are invisible at rest, and their names start with `Motion / `. The Start here page also gains the motion notes and the tablet row noted above.
- Both themes play the same motion, and every added colour is a variable.
- "Start here" says how to play a section and lists the rules.
- `docs/design/tilted-picture/index.html` draws the tilted app picture for `refresh-website-pictures.py`. The old HTML motion reference, its two-or-four-decks code and the ten scroll pictures are gone. The board replaces them, and the website does not use them. `refresh-website-pictures.py --embed` updates every embedded copy it makes (86 fills from 34 pictures), including the tablet picture, the three panel pictures, the tilted picture and the board's booth pieces; padded stars pictures and app-internal waveform fills are not made by it.
- The rules are in `DESIGN.md`, the home page and other pages specs point here (and the stars are decided there), and the `mixar-design` skill says how to add and check motion.

## Approaches

1. **Each section shows its feature working, and keeps playing (picked).** Says the most about Mixar. Needs a pause button and care with speed.
2. The same scenes, played once. Calmer, but still once you have scrolled past.
3. Every section fades and rises, like most of today's site. Least work, but it says nothing about Mixar.

For the scroll, keeping the HTML page as the reference was also possible. It shows the real 3D tilt, but it keeps two places to look.

## Verification

- For each section, look at frames from the start, middle and end of the entrance and at one full loop, dark and light, computer and phone.
- The first and last moments of each loop match, so it repeats without a jump.
- With motion set to reduced in OP Studio, every frame equals its still picture.
- Still pictures before and after differ only by the pause button, the new boards, and the clipped-text fixes.
- No animation is on a shared component, a docs article, the docs menu or docs search.
- `refresh-website-pictures.py` makes the same tilted picture from `docs/design/tilted-picture/` and embeds every picture it makes. The full `--embed` run on the real file is still to be done; it has only run on a copy.
- The file opens, saves and saves again without changes, and stays under 16 MB.

## Left to the builder

How layers are grouped and named after `Motion / `, how one timeline is split into animations, and the order of work.
