#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow"]
# ///
"""Refresh the website pictures from docs/design/design.op through OP Studio.

Run: docs/design/refresh-website-pictures.py [--embed]

Connect to the OP Studio MCP server at OP_STUDIO_MCP_URL (default
http://127.0.0.1:3100/mcp) with docs/design/design.op open in OP Studio 0.11.0.
It exports the screens in both modes, updates docs/design/images/website and
docs/design/tilted-picture, and restores the app's previous mode and page.

With --embed it also re-encodes the pictures the way the converter did and
updates their copies inside design.op through OP Studio, then saves design.op.
Close any other OP Studio window on design.op first.

Needs uv, Pillow, OP Studio 0.11.0 with this design open, and Google Chrome (or
set CHROME to another Chromium browser).
"""

import argparse
import base64
import copy
import io
import json
import math
import os
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
DESIGN = HERE / "design.op"
PICTURES = HERE / "images/website"
MOTION = HERE / "tilted-picture"
CHROME = os.environ.get("CHROME", "google-chrome")
MCP_URL = os.environ.get("OP_STUDIO_MCP_URL", "http://127.0.0.1:3100/mcp")
SCALE = 3

# Screen number in design: one frame id, used in both dark and light mode.
SCREENS = {
    "0.1": "D5gjc",
    "0.2": "lsK7B",
    "0.3": "nyWkV",
    "0.4": "ruChT",
    "1.1": "s1FdG",
    "2.12": "g89iTf",
    "2.13": "ZDjft",
    "2.14": "S8iJF",
    "2.15": "bmt9o",
    "2.16": "FclEp",
    "2.17": "AfxUI",
    "3.2": "FJhSe",
}
# Picture: (frame, left, top, width, height), in design pixels. No numbers means the whole frame.
CROPS = {
    "booth": ("0.1",),
    "phone": ("1.1",),
    "tablet": ("0.3",),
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

# Embedded copies in design.op: page id, node id, override key (- for the node
# itself), picture file (images/website, or tilted-picture for booth-*.webp).
# A key updates descendants[key].fill on the ref node and keeps every other
# descendant key. Padded stars pictures and app-internal waveform fills are not
# made by this script and are not listed.
EMBED = """
pMBjh AzvkmD - app-dark-booth.png | pMBjh f1PFMD - app-dark-booth.png
pMBjh c7KCQD - app-dark-booth.png | pMBjh mLdFyD - app-dark-booth.png
pMBjh CRFJjD - app-dark-booth.png | O7OzaS WtdFnD - app-dark-booth.png
O7OzaS o3w4cD - app-dark-booth.png | pMBjh sQApzD - app-dark-cards.png
pMBjh S5MZYTD - app-dark-cards.png | V9PAhE pJzFTD - app-dark-cue.png
pMBjh lDDLOD - app-dark-cue.png | pMBjh l1mQTD - app-dark-cue.png
pMBjh duwTHD - app-dark-decks.png | pMBjh SzjhLD - app-dark-decks.png
JxWeh kU08JD - app-dark-decks.png | JxWeh J3tg0TD - app-dark-decks.png
JxWeh RmDunD - app-dark-decks.png | JxWeh m2gV2sD - app-dark-decks.png
JxWeh JOhK7D - app-dark-decks.png | JxWeh oVdgxD - app-dark-decks.png
pMBjh GW1SF c0frLgD app-dark-grid.png | pMBjh n357 - app-dark-grid.png
pMBjh qcgUJ c0frLgD app-dark-jog.png | pMBjh n365 - app-dark-jog.png
JxWeh rwuGs pJzFTD app-dark-jump.png | JxWeh Q5dlLN pJzFTD app-dark-keys.png
V9PAhE c0frLgD - app-dark-loop.png | V9PAhE F4XzDD - app-dark-loop.png
pMBjh n349 - app-dark-loop.png
pMBjh kmcHjD - app-dark-parts.jpg | JxWeh n216 - app-dark-parts.jpg
pMBjh iLbktD - app-dark-phone.png | JxWeh A3bGf pJzFTD app-dark-roll.png
JxWeh Qeaej pJzFTD app-dark-sample.png | JxWeh VDHDU pJzFTD app-dark-shift.png
JxWeh gPKl1 pJzFTD app-dark-stems.png | pMBjh n24 - app-dark-tablet.png
pMBjh n258 - app-dark-tablet.png | JxWeh n242 - booth-d.webp
JxWeh n244 - booth-d.webp | JxWeh n246 - booth-d.webp
JxWeh n248 - booth-d.webp | JxWeh n250 - booth-d.webp
pMBjh AzvkmL - app-light-booth.png | pMBjh f1PFML - app-light-booth.png
pMBjh c7KCQL - app-light-booth.png | pMBjh mLdFyL - app-light-booth.png
pMBjh CRFJjL - app-light-booth.png | O7OzaS WtdFnL - app-light-booth.png
O7OzaS o3w4cL - app-light-booth.png | pMBjh sQApzL - app-light-cards.png
pMBjh S5MZYTL - app-light-cards.png | V9PAhE pJzFTL - app-light-cue.png
pMBjh lDDLOL - app-light-cue.png | pMBjh l1mQTL - app-light-cue.png
pMBjh duwTHL - app-light-decks.png | pMBjh SzjhLL - app-light-decks.png
JxWeh kU08JL - app-light-decks.png | JxWeh J3tg0TL - app-light-decks.png
JxWeh RmDunL - app-light-decks.png | JxWeh m2gV2sL - app-light-decks.png
JxWeh JOhK7L - app-light-decks.png | JxWeh oVdgxL - app-light-decks.png
pMBjh GW1SF c0frLgL app-light-grid.png | pMBjh n358 - app-light-grid.png
pMBjh qcgUJ c0frLgL app-light-jog.png | pMBjh n366 - app-light-jog.png
JxWeh rwuGs pJzFTL app-light-jump.png | JxWeh Q5dlLN pJzFTL app-light-keys.png
V9PAhE c0frLgL - app-light-loop.png | V9PAhE F4XzDL - app-light-loop.png
pMBjh n350 - app-light-loop.png
pMBjh kmcHjL - app-light-parts.jpg | JxWeh n217 - app-light-parts.jpg
pMBjh iLbktL - app-light-phone.png | JxWeh A3bGf pJzFTL app-light-roll.png
JxWeh Qeaej pJzFTL app-light-sample.png | JxWeh VDHDU pJzFTL app-light-shift.png
JxWeh gPKl1 pJzFTL app-light-stems.png | pMBjh n25 - app-light-tablet.png
pMBjh n259 - app-light-tablet.png | JxWeh n243 - booth-l.webp
JxWeh n245 - booth-l.webp | JxWeh n247 - booth-l.webp
JxWeh n249 - booth-l.webp | JxWeh n251 - booth-l.webp
""".strip().splitlines()
PAGE_OF = {}


class ScriptError(Exception):
    pass


class Mcp:
    def __init__(self, url: str) -> None:
        self.url, self.next_id = url, 0

    def call(self, name: str, arguments: dict | None = None):
        self.next_id += 1
        body = json.dumps({"jsonrpc": "2.0", "id": self.next_id, "method": "tools/call",
                           "params": {"name": name, "arguments": arguments or {}}}).encode()
        request = urllib.request.Request(self.url, data=body, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                payload = json.loads(response.read())
        except (urllib.error.HTTPError, urllib.error.URLError, OSError, ValueError) as error:
            raise ScriptError(f"Cannot reach OP Studio at {self.url}. Open docs/design/design.op in OP Studio 0.11.0 and check OP_STUDIO_MCP_URL ({error}).") from error
        if payload.get("error"):
            raise ScriptError(f"OP Studio MCP error calling {name}: {payload['error']}")
        result = payload.get("result") or {}
        text = (result.get("content") or [{}])[0].get("text", "")
        if result.get("isError"):
            raise ScriptError(f"OP Studio rejected {name}: {text}")
        try: return json.loads(text)
        except json.JSONDecodeError: return text


def count_nodes(node: dict) -> int:
    return 1 + sum(count_nodes(child) for child in node.get("children") or [])


def verify_open(mcp: Mcp, document: dict) -> None:
    """Fail clearly when the open OP Studio document is not this design.op."""
    mismatch = "Open docs/design/design.op in OP Studio and try again."
    pages = [(p["id"], p["name"]) for p in document["pages"]]
    listed = [(p.get("id"), p.get("name")) for p in mcp.call("list_pages").get("pages", [])]
    if listed != pages:
        raise ScriptError(f"The document open in OP Studio is not docs/design/design.op (pages differ). {mismatch}")
    info = mcp.call("get_document_info")
    nodes = sum(count_nodes(child) for page in document["pages"] for child in page.get("children") or [])
    if (str(info.get("page_count")), str(info.get("total_nodes"))) != (str(len(pages)), str(nodes)):
        raise ScriptError(f"The document open in OP Studio does not match docs/design/design.op (node count differs). {mismatch}")
    try:
        variables = mcp.call("get_variables")
        if json.loads(variables["variables"]) != document.get("variables", {}) or json.loads(variables["themes"]) != document.get("themes", {}):
            raise ScriptError(f"The document open in OP Studio does not match docs/design/design.op (variables differ). {mismatch}")
    except (KeyError, TypeError, ValueError) as error:
        raise ScriptError(f"Could not check the open document's variables: {error}") from error
    for page in document["pages"]:
        got = mcp.call("batch_get", {"pageId": page["id"], "readDepth": 0}).get("nodes", [])
        actual = [(n.get("id"), n.get("name"), n.get("type")) for n in got]
        expected = [(n.get("id"), n.get("name"), n.get("type")) for n in page.get("children") or []]
        if actual != expected:
            raise ScriptError(f"The document open in OP Studio does not match docs/design/design.op on page {page['name']!r}. {mismatch}")


def export_frames(mcp: Mcp, frames: Path) -> None:
    for mode in CARD:
        mcp.call("set_active_axis_value", {"axis": "mode", "value": mode})
        out = frames / mode
        out.mkdir(parents=True, exist_ok=True)
        for number, frame in SCREENS.items():
            result = mcp.call("export_item", {"itemId": frame, "format": "png", "scale": SCALE})
            try:
                data = base64.b64decode(result["bytes_base64"])
            except (KeyError, TypeError, ValueError) as error:
                raise ScriptError(f"OP Studio did not export {frame} ({number}): {error}") from error
            (out / f"{frame}.png").write_bytes(data)


def save(image: Image.Image, path: Path, **options) -> None:
    """Replace the file in one step so a half-written picture is never used."""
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


def encode_picture(source: Path, width: float, height: float, stretch: bool) -> bytes:
    """Re-encode like make_assets: <= 2x displayed size, WebP q92 or lossless."""
    with Image.open(source) as opened:
        image = opened.copy()
    sw, sh = image.size
    if stretch:
        tw = min(sw, max(1, math.floor(2 * width)))
        th = min(sh, max(1, math.floor(2 * height)))
    else:
        scale = min(1.0, 2 * width / sw, 2 * height / sh)
        tw = max(1, min(sw, math.floor(2 * width), round(sw * scale)))
        th = max(1, min(sh, math.floor(2 * height), round(sh * scale)))
    if (tw, th) != (sw, sh):
        image = image.resize((tw, th), Image.Resampling.BOX)
    lossless = image.mode == "RGBA" or max(image.size) < 500
    buffer = io.BytesIO()
    if lossless:
        image.save(buffer, "WEBP", lossless=True, method=6, exact=True)
    else:
        image.save(buffer, "WEBP", quality=92, method=6)
    return buffer.getvalue()


def image_indexes(fill) -> list[int]:
    if not isinstance(fill, list):
        return []
    return [i for i, item in enumerate(fill)
            if isinstance(item, dict) and item.get("type") == "image"]


def index_nodes(document: dict):
    nodes, parents, page_of = {}, {}, {}

    def add(node, page_id, parent=None):
        if not isinstance(node, dict):
            return
        node_id = node.get("id")
        if node_id:
            nodes[node_id] = node
            parents[node_id] = parent
            page_of[node_id] = page_id
        for child in node.get("children") or []:
            add(child, page_id, node)

    for page in document["pages"]:
        for child in page.get("children") or []:
            add(child, page["id"])
    return nodes, parents, page_of


def display_size(node: dict, override: dict | None, parents: dict) -> tuple[float, float]:
    if override and all(isinstance(override.get(k), (int, float)) for k in ("width", "height")):
        return override["width"], override["height"]
    width, height = node.get("width"), node.get("height")
    if isinstance(width, (int, float)) and isinstance(height, (int, float)):
        return width, height
    parent = parents.get(node.get("id"))
    if parent and isinstance(parent.get("width"), (int, float)):
        pad, horizontal = parent.get("padding"), 0
        if isinstance(pad, list):
            if len(pad) == 2 and isinstance(pad[1], (int, float)): horizontal = pad[1] * 2
            elif len(pad) == 4: horizontal = sum(v for v in (pad[1], pad[3]) if isinstance(v, (int, float)))
        elif isinstance(pad, (int, float)): horizontal = pad * 2
        width = max(1, parent["width"] - horizontal)
    if isinstance(width, (int, float)) and isinstance(height, (int, float)):
        return width, height
    raise ScriptError(f"Cannot size the embedded picture at node {node.get('id')}")

def replace_fill(fill: list, index: int, url: str) -> list:
    updated = list(fill)
    updated[index] = {**updated[index], "url": url}
    return updated


def picture_path(picture: str) -> Path:
    path = PICTURES / picture
    return path if path.is_file() else MOTION / picture


def embed_plan(document: dict):
    nodes, parents, page_of = index_nodes(document)
    page_ids = {page["id"] for page in document["pages"]}
    places, patches, expected = {}, {}, {}
    for page_id, node_id, key, picture in (part.split() for row in EMBED for part in row.split(" | ")):
        key = None if key == "-" else key
        source = picture_path(picture)
        if not source.is_file():
            raise ScriptError(f"Missing embedded picture {source}")
        if page_id not in page_ids or node_id not in nodes or page_of[node_id] != page_id:
            raise ScriptError(f"Missing embedded location {page_id}/{node_id}/{key} for {picture}")
        node, override, target = nodes[node_id], None, nodes[node_id]
        if key is None:
            fill = node.get("fill")
        else:
            override = (node.get("descendants") or {}).get(key)
            if not isinstance(override, dict) or not isinstance(override.get("fill"), list):
                raise ScriptError(f"Missing descendants[{key}] on {node_id} for {picture}")
            fill, target = override["fill"], nodes.get(key.split("/")[-1])
        indexes = image_indexes(fill)
        if len(indexes) != 1:
            raise ScriptError(f"Expected one image fill at {page_id}/{node_id}/{key} for {picture}")
        width, height = display_size(target, override, parents)
        places.setdefault(picture, []).append((page_id, node_id, key, indexes[0],
                                               fill[indexes[0]].get("mode", "fill"), width, height))
    for picture, items in places.items():
        webp = encode_picture(picture_path(picture), max(i[5] for i in items), max(i[6] for i in items),
                              {i[4] for i in items} == {"stretch"})
        url = "data:image/webp;base64," + base64.b64encode(webp).decode()
        for page_id, node_id, key, index, _, _, _ in items:
            patch_key = (page_id, node_id)
            expected[(page_id, node_id, key)] = webp
            if key is None:
                if patch_key in patches:
                    raise ScriptError(f"Duplicate direct fill target {page_id}/{node_id}")
                patches[patch_key] = {"fill": replace_fill(nodes[node_id]["fill"], index, url)}
            else:
                if patch_key not in patches:
                    patches[patch_key] = {"descendants": copy.deepcopy(nodes[node_id]["descendants"])}
                override = patches[patch_key]["descendants"][key]
                override["fill"] = replace_fill(override["fill"], index, url)
    return list(patches.items()), expected

def verify_embedded(expected: dict) -> None:
    document = read_design()
    nodes, _, page_of = index_nodes(document)
    images = document.get("images") or {}
    def image_bytes(url: str) -> bytes:
        if url.startswith("op-image:"): url = images[url.split(":", 1)[1]]
        return base64.b64decode(url.split(",", 1)[1])
    for (page_id, node_id, key), wanted in expected.items():
        node = nodes.get(node_id)
        if page_of.get(node_id) != page_id or node is None:
            raise ScriptError(f"Embedded node {node_id} moved off page {page_id}")
        fill = node.get("fill") if key is None else node["descendants"][key].get("fill")
        indexes = image_indexes(fill)
        if len(indexes) != 1 or image_bytes(fill[indexes[0]]["url"]) != wanted:
            raise ScriptError(f"Embedded picture {page_id}/{node_id}/{key} was not saved")
    print(f"embedded {len(expected)} fills from {len({part.split()[-1] for row in EMBED for part in row.split(' | ')})} pictures")

def read_design(path: Path | None = None) -> dict:
    path = path or DESIGN
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError) as error:
        raise ScriptError(f"Could not read {path}: {error}") from error


def update_node(mcp: Mcp, page_id: str, node_id: str, data: dict) -> None:
    result = mcp.call("update_node", {"node_id": node_id, "pageId": page_id, "data": data})
    if str(result.get("wrote")).lower() != "true":
        raise ScriptError(f"OP Studio did not update {node_id} on page {page_id}: {result}")


def put_back(mcp: Mcp, patched: list) -> list[str]:
    failed = []
    for (page_id, node_id), original in reversed(patched):
        try:
            update_node(mcp, page_id, node_id, original)
        except Exception as error:
            failed.append(f"{node_id}: {error}")
    return failed


def embed_pictures(mcp: Mcp, document: dict) -> None:
    patches, expected = embed_plan(document)
    nodes, _, _ = index_nodes(document)
    patched = []
    save_attempted = False
    try:
        for (page_id, node_id), patch in patches:
            original = {key: copy.deepcopy(nodes[node_id][key]) for key in patch}
            patched.append(((page_id, node_id), original))
            update_node(mcp, page_id, node_id, patch)
        save_attempted = True
        saved = mcp.call("save_document", {"filePath": str(DESIGN)})
        if not saved.get("ok"):
            raise ScriptError(f"OP Studio did not save {DESIGN}: {saved}")
        verify_embedded(expected)
    except BaseException as error:
        failed = put_back(mcp, patched)
        if save_attempted:
            note = "The disk file may hold the new pictures. Restore docs/design/design.op with git."
            if failed:
                raise ScriptError(f"{error} Could not put back the changed nodes. {note} {'; '.join(failed)}") from error
            try:
                saved = mcp.call("save_document", {"filePath": str(DESIGN)})
                if not saved.get("ok"):
                    raise ScriptError(f"OP Studio did not save {DESIGN}: {saved}")
            except Exception as save_error:
                raise ScriptError(f"{error} Could not save the restored nodes. {note} {save_error}") from error
            raise
        if failed:
            raise ScriptError(f"{error} Could not put back the changed nodes. Close docs/design/design.op in OP Studio without saving: {'; '.join(failed)}") from error
        raise


def restore_state(mcp: Mcp, page_id: str, mode: str) -> list[str]:
    errors = []
    try:
        current = mcp.call("get_editor_state")
        if current.get("active_page_id") != page_id:
            mcp.call("set_active_page", {"pageId": page_id})
    except Exception as error:
        errors.append(f"page: {error}")
    try:
        mcp.call("set_active_axis_value", {"axis": "mode", "value": mode})
    except Exception as error:
        errors.append(f"mode: {error}")
    return errors


def main() -> None:
    parser = argparse.ArgumentParser(description="Refresh website pictures through OP Studio MCP.")
    parser.add_argument("--embed", action="store_true",
                        help="also update the embedded copies inside design.op through OP Studio")
    args = parser.parse_args()

    document = read_design()
    for frame_id in SCREENS.values():
        page = next((page for page in document["pages"]
                     if any(child.get("id") == frame_id for child in page.get("children") or [])), None)
        if page is None:
            raise ScriptError(f"Frame {frame_id} is not in design.op")
        PAGE_OF[frame_id] = page["id"]

    mcp = Mcp(MCP_URL)
    verify_open(mcp, document)
    original_page = mcp.call("get_editor_state").get("active_page_id")
    theme = mcp.call("get_active_theme")
    active = theme.get("active") or {}
    original_mode = active.get("mode")
    if original_mode not in ("dark", "light"):
        modes = (theme.get("themes") or {}).get("mode") or document.get("themes", {}).get("mode") or []
        if not modes:
            raise ScriptError(f"OP Studio did not report the active mode: {theme!r}")
        original_mode = modes[0]

    failure = None
    try:
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
            folder = Path(folder)
            frames = folder / "frames"
            export_frames(mcp, frames)

            for mode in CARD:
                def screen(number: str) -> Image.Image:
                    image = Image.open(frames / mode / f"{SCREENS[number]}.png").convert("RGBA")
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
                booth = screen("0.4")
                booth = booth.resize((booth.width * 2 // SCALE, booth.height * 2 // SCALE), Image.Resampling.LANCZOS)
                save(booth, MOTION / f"booth-{short}.webp", quality=88, method=6)

                with tempfile.TemporaryDirectory() as shots:
                    shot = Path(shots) / "shot.png"
                    save(shoot(f"t={short}", 880, shot), PICTURES / f"app-{mode}-parts.jpg", quality=90, subsampling=0)
                print(f"{mode}: done")

            if args.embed:
                embed_pictures(mcp, read_design())
    except BaseException as error:
        failure = error
    finally:
        restore_errors = restore_state(mcp, original_page, original_mode)
    if failure:
        if restore_errors:
            raise ScriptError(f"{failure} Also could not restore OP Studio state: {'; '.join(restore_errors)}")
        raise failure
    if restore_errors:
        raise ScriptError(f"Could not restore OP Studio state: {'; '.join(restore_errors)}")


if __name__ == "__main__":
    try:
        main()
    except ScriptError as error:
        print(error, file=sys.stderr)
        sys.exit(1)
