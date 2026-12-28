#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["skia-python==144.1", "svgelements==1.9.6"]
# ///
"""Make the OP Studio path patch for a Lucide icon.

OP Studio paints icon_font glyphs with butt caps and miter joins, so outline
icons live in design.op as filled paths. This script turns a Lucide SVG into
that path with the same stroke-to-path code the converter used.

Usage:
  uv run docs/design/lucide-path.py tag
  uv run docs/design/lucide-path.py tag --d

The default output is the JSON data patch for `update_node`:
  update_node {"node_id": "<icon-path-id>", "pageId": "<Icons page id>", "data": <the JSON>}
`--d` prints only the path data.

Lucide source: lucide-static 1.96.0 (https://cdn.jsdelivr.net/npm/lucide-static@1.96.0).
Needs network access for the pinned SVG.
"""

import io
import json
import sys
import urllib.request

import skia
from svgelements import SVG, Path as SEPath, Shape, Move, Line, Close, CubicBezier, QuadraticBezier, Arc

LUCIDE_VERSION = "1.96.0"
LUCIDE_URL = "https://cdn.jsdelivr.net/npm/lucide-static@{version}/icons/{name}.svg"


def _skia_geometry(element: Shape) -> skia.Path:
    path = SEPath(element)
    path.approximate_arcs_with_cubics()
    out = skia.Path()
    for seg in path:
        if isinstance(seg, Move):
            out.moveTo(float(seg.end.x), float(seg.end.y))
        elif isinstance(seg, Line):
            out.lineTo(float(seg.end.x), float(seg.end.y))
        elif isinstance(seg, Close):
            out.close()
        elif isinstance(seg, CubicBezier):
            out.cubicTo(
                float(seg.control1.x), float(seg.control1.y),
                float(seg.control2.x), float(seg.control2.y),
                float(seg.end.x), float(seg.end.y),
            )
        elif isinstance(seg, QuadraticBezier):
            out.quadTo(
                float(seg.control.x), float(seg.control.y),
                float(seg.end.x), float(seg.end.y),
            )
        else:
            raise RuntimeError(f"Unhandled path segment: {type(seg).__name__}")
    return out


def _path_to_svg(path: skia.Path, precision: int = 3) -> str:
    parts = []
    fmt = lambda value: (f"{value:.{precision}f}").rstrip("0").rstrip(".") or "0"
    it = skia.Path.Iter(path, False)
    while True:
        verb, pts = it.next()
        if verb == skia.Path.kDone_Verb:
            break
        if verb == skia.Path.kMove_Verb:
            parts.append(f"M{fmt(pts[0].x())} {fmt(pts[0].y())}")
        elif verb == skia.Path.kLine_Verb:
            parts.append(f"L{fmt(pts[1].x())} {fmt(pts[1].y())}")
        elif verb == skia.Path.kQuad_Verb:
            parts.append(f"Q{fmt(pts[1].x())} {fmt(pts[1].y())} {fmt(pts[2].x())} {fmt(pts[2].y())}")
        elif verb == skia.Path.kCubic_Verb:
            parts.append(
                f"C{fmt(pts[1].x())} {fmt(pts[1].y())} "
                f"{fmt(pts[2].x())} {fmt(pts[2].y())} "
                f"{fmt(pts[3].x())} {fmt(pts[3].y())}"
            )
        elif verb == skia.Path.kConic_Verb:
            weight = it.conicWeight()
            quads = skia.Path.ConvertConicToQuads(pts[0], pts[1], pts[2], weight, 2)
            for i in range(1, len(quads), 2):
                control, end = quads[i], quads[i + 1]
                parts.append(f"Q{fmt(control.x())} {fmt(control.y())} {fmt(end.x())} {fmt(end.y())}")
        elif verb == skia.Path.kClose_Verb:
            parts.append("Z")
        else:
            raise RuntimeError(f"Unhandled path verb: {verb}")
    return "".join(parts)


def outline(name: str) -> dict:
    """Return {"d": ..., "fillRule": "evenodd"} for one Lucide icon."""
    url = LUCIDE_URL.format(version=LUCIDE_VERSION, name=name)
    try:
        with urllib.request.urlopen(url, timeout=20) as response:
            svg = response.read()
    except Exception as exc:
        raise SystemExit(f"Could not read Lucide {LUCIDE_VERSION} icon {name!r}: {exc}")
    try:
        parsed = SVG.parse(io.BytesIO(svg), width=24, height=24)
    except Exception as exc:
        raise SystemExit(f"Could not parse Lucide {LUCIDE_VERSION} icon {name!r}: {exc}")
    combined = None
    for element in parsed.elements():
        if not isinstance(element, Shape) or type(element).__name__ == "SVG":
            continue

        def present(color):
            if color is None:
                return False
            value = getattr(color, "value", color)
            return value is not None and str(value).lower() != "none"

        has_stroke = present(element.stroke) and (element.stroke_width or 0) > 0
        has_fill = present(element.fill)
        if not has_stroke and not has_fill:
            continue
        if has_stroke and has_fill:
            style = skia.Paint.kStrokeAndFill_Style
        elif has_stroke:
            style = skia.Paint.kStroke_Style
        else:
            style = skia.Paint.kFill_Style
        paint = skia.Paint(
            Style=style,
            StrokeWidth=float(element.stroke_width or 2.0),
            StrokeCap=skia.Paint.kRound_Cap,
            StrokeJoin=skia.Paint.kRound_Join,
            AntiAlias=True,
        )
        piece = skia.Path()
        if not skia.Paint.getFillPath(paint, _skia_geometry(element), piece):
            raise SystemExit(f"Could not outline {name!r}")
        if combined is None:
            combined = piece
        else:
            union = skia.Op(combined, piece, skia.PathOp.kUnion_PathOp)
            if union is not None:
                combined = union
            else:
                combined.addPath(piece)
    if combined is None:
        raise SystemExit(f"No geometry in Lucide icon {name!r}")
    union = skia.Op(combined, combined, skia.PathOp.kUnion_PathOp)
    if union is not None:
        combined = union
    bounds = combined.computeTightBounds()
    d = _path_to_svg(combined)
    # Keep the 24 x 24 box so OP scales the path into the original icon square.
    if bounds.left() >= 0 and bounds.top() >= 0 and bounds.right() <= 24 and bounds.bottom() <= 24:
        d += "M0 0L24 24"
    return {"d": d, "fillRule": "evenodd"}


def main() -> None:
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        raise SystemExit(__doc__)
    name = args[0].strip()
    if not name or "/" in name or "\\" in name:
        raise SystemExit("Give a Lucide icon name such as tag, list or sun.")
    patch = outline(name)
    if "--d" in args[1:]:
        print(patch["d"])
    else:
        print(json.dumps(patch, separators=(",", ":")))


if __name__ == "__main__":
    main()
