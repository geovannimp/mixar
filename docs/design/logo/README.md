# Mixar logo

One track fades out while the next one comes in. The two volume curves cross and make an M. The x in the name crosses the same way.

The SVG files are the originals. Everything else is made from them.

## Which file to use

| Where                                | File                                                      |
| ------------------------------------ | --------------------------------------------------------- |
| On a dark background                 | `mixar-logo-dark.svg`                                     |
| On a light background                | `mixar-logo-light.svg`                                    |
| Under 20 px high (the app's top bar) | `mixar-logo-small-dark.svg`, `mixar-logo-small-light.svg` |
| On a colour or a photo               | `mixar-logo-white.svg`, `mixar-logo-black.svg`            |
| Without the name                     | `mixar-mark-dark.svg`, `mixar-mark-light.svg`             |
| App icon                             | `mixar-icon.svg`                                          |
| App icon at 32 px or less            | `mixar-icon-small.svg`                                    |

The small files have wider gaps, so the lines between the shapes stay open.

Three folders hold files that are ready to use:

- `app/` goes in `apps/gui-flutter/assets/`. It holds the app icons and the PNG wordmark exports. The app itself draws the wordmark from the SVG files, so copy `mixar-logo-small-dark.svg` and `mixar-logo-small-light.svg` into `apps/gui-flutter/assets/` as `mixar-logo-dark.svg` and `mixar-logo-light.svg`. After replacing the icons, run `moon run gui-flutter:icons` to make the icons for Android, macOS, Windows and the web. Linux uses `mixar-icon.png` directly.
- `website/` goes in `apps/website/public/`.
- `readme/` goes in `docs/`. It is the picture at the top of the project's README.

## Colours

| Part                | Dark background | Light background |
| ------------------- | --------------- | ---------------- |
| Left wave and name  | `#FFFFFF`       | `#09090B`        |
| Right wave          | `#2DD4BF`       | `#0F766E`        |
| App icon background | `#18181B`       | `#18181B`        |

The logo stays teal when someone picks another accent colour in the app.

## Rules

- Keep empty space around the logo, at least half the height of the M.
- Full logo: at least 16 px high. For less, use the M alone.
- Next to text: centre the logo box vertically with the text line, then shift the text down about 3 px so it lines up with the wordmark's letter body, not the dot on the i.
- Don't redraw it, stretch it, tilt it, or add a shadow or an outline.
- Don't put the teal version on a colour. Use the white or black one.
