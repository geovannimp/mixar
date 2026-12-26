#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Make the app pictures on the website again after the app design changes.

1. In design.pen, export the frames in SCREENS as PNG at 3x into one folder.
   pen.dev names each file after the frame id, such as D5gjc.png.
2. Run: docs/design/refresh-website-pictures.py <folder>
3. Close and open design.pen, so it loads the new pictures.

Needs uv and Google Chrome (or set CHROME to another Chromium browser).
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

HERE = Path(__file__).parent
PICTURES = HERE / "images/website"
MOTION = HERE / "website-motion"
CHROME = os.environ.get("CHROME", "google-chrome")
SCALE = 3

# Frame number in design.pen: (dark frame id, light frame id)
SCREENS = {
    "0.1": ("D5gjc", "fbSpJ"),
    "0.2": ("lsK7B", "Gdq3w"),
    "0.4": ("ruChT", "ZuwSm"),
    "1.1": ("s1FdG", "kQbSx"),
    "2.12": ("g89iTf", "v95cWs"),
    "2.13": ("ZDjft", "xT0P8"),
    "2.14": ("S8iJF", "RUy7I"),
    "2.15": ("bmt9o", "ECaYx"),
    "2.16": ("FclEp", "h3l5R"),
    "2.17": ("AfxUI", "gUiRI"),
    "3.2": ("FJhSe", "f32vmR"),
}
# Picture: (frame, left, top, width, height), in design.pen pixels. No numbers means the whole frame.
CROPS = {
    "booth": ("0.1",),
    "phone": ("1.1",),
    "cards": ("3.2",),
    "decks": ("0.2", 0, 225, 1641, 560),
    "roll": ("2.12", 0, 92 / 3, 524, 236),
    "jump": ("2.13", 0, 92 / 3, 524, 236),
    "sample": ("2.14", 0, 92 / 3, 524, 236),
    "keys": ("2.15", 0, 92 / 3, 524, 236),
    "shift": ("2.16", 0, 92 / 3, 524, 236),
    "jog": ("2.17", 0, 36, 524, 236),
}
# Deck tools, resized to fit a 524 x 236 card.
TOOLS = {
    "cue": ("0.1", 56, 359, 518.5, 230),
    "loop": ("0.1", 1066.5, 418, 518.5, 112),
    "grid": ("0.2", 1236.5, 323, 358.5, 156),
    "stems": ("0.2", 46, 586, 358.5, 196),
}
CARD = {"dark": (24, 24, 28), "light": (250, 249, 246)}


def save(image: Image.Image, path: Path, **options) -> None:
    """Replace the file in one step: pen.dev keeps a half-written picture broken."""
    temporary = path.with_name(f".{path.name}")
    image.save(temporary, format=path.suffix[1:].replace("jpg", "jpeg"), **options)
    temporary.replace(path)


def shoot(query: str, height: int, path: Path) -> Image.Image:
    url = f"{(MOTION / 'index.html').resolve().as_uri()}?{query}"
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as profile:
        subprocess.run(
            [CHROME, "--headless=new", "--hide-scrollbars", "--force-device-scale-factor=2",
             "--window-size=1440,900", "--virtual-time-budget=6000", "--allow-file-access-from-files",
             f"--user-data-dir={profile}", f"--screenshot={path}", url],
            check=True, capture_output=True, timeout=90,
        )
    return Image.open(path).convert("RGB").crop((0, 0, 2880, height * 2))


def main(folder: Path) -> None:
    missing = [f"{i}.png" for ids in SCREENS.values() for i in ids if not (folder / f"{i}.png").exists()]
    if missing:
        sys.exit(f"Export these frames from design.pen at 3x first: {', '.join(missing)}")

    for index, mode in enumerate(CARD):
        def screen(number: str) -> Image.Image:
            image = Image.open(folder / f"{SCREENS[number][index]}.png").convert("RGBA")
            flat = Image.new("RGBA", image.size, (*CARD[mode], 255))
            flat.alpha_composite(image)
            return flat.convert("RGB")

        def cut(number: str, *box: float) -> Image.Image:
            image = screen(number)
            if not box:
                return image
            x, y, w, h = (round(v * SCALE) for v in box)
            return image.crop((x, y, x + w, y + h))

        for name, crop in CROPS.items():
            save(cut(*crop), PICTURES / f"app-{mode}-{name}.png", optimize=True)
        for name, crop in TOOLS.items():
            tool = cut(*crop)
            fit = min(504 * SCALE / tool.width, 224 * SCALE / tool.height, 1.35)
            tool = tool.resize((round(tool.width * fit), round(tool.height * fit)), Image.Resampling.LANCZOS)
            card = Image.new("RGB", (524 * SCALE, 236 * SCALE), CARD[mode])
            card.paste(tool, ((card.width - tool.width) // 2, (card.height - tool.height) // 2))
            save(card, PICTURES / f"app-{mode}-{name}.png", optimize=True)

        short = mode[0]
        for name, image in (("booth", screen("0.4")), ("decks", cut(*CROPS["decks"]))):
            image = image.resize((image.width * 2 // SCALE, image.height * 2 // SCALE), Image.Resampling.LANCZOS)
            save(image, MOTION / f"{name}-{short}.webp", quality=88, method=6)

        with tempfile.TemporaryDirectory() as shots:
            shot = Path(shots) / "shot.png"
            save(shoot(f"t={short}&p=1&parts", 880, shot), PICTURES / f"app-{mode}-parts.jpg", quality=90, subsampling=0)
            for number, position in enumerate((0, 0.2, 0.4, 0.6, 1), start=1):
                save(shoot(f"t={short}&p={position}", 900, shot), PICTURES / f"app-{mode}-scroll-{number}.jpg", quality=90)
        print(f"{mode}: done")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(Path(sys.argv[1]))
