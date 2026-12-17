"""Summarize E02.2 ground-truth comparison rows.

Rows are grouped by ``(model, ep, overlap_percent)``.  Each group reports the
number of tracks, per-stem median/mean/minimum SDR and median SI-SNR, and the
median over tracks of each track's worst stem SDR.

For every pair of integer overlap percentages sharing a model and execution
provider (null overlaps are grouped but never paired), matched track names are
paired and deltas are reported as
``lower_overlap - higher_overlap`` (for example 50 minus 75): negative values
mean the lower overlap scored worse.  ``max_drop_db`` is the largest
``higher_overlap - lower_overlap`` loss across matched track/stem pairs, not a
difference of worst-stem scores.  Non-finite or missing metrics are ignored in
statistics and serialised as ``null``.
"""

import argparse
import json
import math
import os
import statistics
import sys
import tempfile
from pathlib import Path

from .masks import NI_ORDER


def parse_args(argv=None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="stem_analysis.ground_truth_summary",
        description="Aggregate ground-truth comparison JSONL rows.",
    )
    parser.add_argument(
        "--jsonl",
        type=Path,
        action="append",
        required=True,
        help="input JSONL file (repeatable)",
    )
    parser.add_argument("--out", type=Path, help="atomic JSON output path (default stdout)")
    return parser.parse_args(argv)


def _metric(value, label: str):
    if value is None:
        return None
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"{label} must be a number or null, got {value!r}")
    number = float(value)
    return number if math.isfinite(number) else None


def _parse_row(row) -> dict:
    if not isinstance(row, dict):
        raise ValueError("row must be a JSON object")
    for field in ("model", "ep", "overlap_percent", "track", "stems"):
        if field not in row:
            raise ValueError(f"row missing {field}")
    model = row["model"]
    ep = row["ep"]
    if not (model is None or isinstance(model, str)):
        raise ValueError(f"row model must be a string or null, got {model!r}")
    if not (ep is None or isinstance(ep, str)):
        raise ValueError(f"row ep must be a string or null, got {ep!r}")
    overlap = row["overlap_percent"]
    if overlap is not None and (
        type(overlap) is not int or not 0 <= overlap < 100
    ):
        raise ValueError(
            f"row overlap_percent must be an integer in 0..99 or null, got {overlap!r}"
        )
    track = row["track"]
    if not isinstance(track, str) or not track:
        raise ValueError(f"row track must be a non-empty string, got {track!r}")
    stems = row["stems"]
    if not isinstance(stems, dict):
        raise ValueError("row stems must be a JSON object")

    sdr = {}
    si_snr = {}
    for name in NI_ORDER:
        entry = stems.get(name)
        if not isinstance(entry, dict):
            raise ValueError(f"row stems.{name} must be a JSON object")
        if "sdr_db" not in entry or "si_snr_db" not in entry:
            raise ValueError(f"row stems.{name} must contain sdr_db and si_snr_db")
        sdr[name] = _metric(entry["sdr_db"], f"stems.{name}.sdr_db")
        si_snr[name] = _metric(entry["si_snr_db"], f"stems.{name}.si_snr_db")
    return {
        "model": model,
        "ep": ep,
        "overlap_percent": overlap,
        "track": track,
        "sdr": sdr,
        "si_snr": si_snr,
    }


def _median(values):
    if not values:
        return None
    value = float(statistics.median(values))
    return value if math.isfinite(value) else None


def _mean(values):
    if not values:
        return None
    value = float(statistics.fmean(values))
    return value if math.isfinite(value) else None


def _min(values):
    if not values:
        return None
    value = float(min(values))
    return value if math.isfinite(value) else None


def _worst_stem(row: dict):
    values = [row["sdr"][name] for name in NI_ORDER if row["sdr"][name] is not None]
    return min(values) if values else None


def _sort_value(value):
    return (0, "") if value is None else (1, value)


def _group_stats(model, ep, overlap: int, track_rows: list[dict]) -> dict:
    stems = {}
    for name in NI_ORDER:
        sdr_values = [
            row["sdr"][name] for row in track_rows if row["sdr"][name] is not None
        ]
        si_values = [
            row["si_snr"][name] for row in track_rows if row["si_snr"][name] is not None
        ]
        stems[name] = {
            "median_sdr_db": _median(sdr_values),
            "mean_sdr_db": _mean(sdr_values),
            "min_sdr_db": _min(sdr_values),
            "median_si_snr_db": _median(si_values),
        }
    worst = [
        value
        for row in track_rows
        if (value := _worst_stem(row)) is not None
    ]
    return {
        "model": model,
        "ep": ep,
        "overlap_percent": overlap,
        "tracks": len(track_rows),
        "stems": stems,
        "median_worst_stem_sdr_db": _median(worst),
    }


def summarize_rows(rows: list[dict]) -> dict:
    """Group comparison rows and compute paired overlap deltas."""
    groups_map: dict[tuple, dict[str, dict]] = {}
    by_model_ep: dict[tuple, dict[int, dict[str, dict]]] = {}
    for row in rows:
        parsed = _parse_row(row)
        key = (parsed["model"], parsed["ep"], parsed["overlap_percent"])
        group = groups_map.setdefault(key, {})
        if parsed["track"] in group:
            raise ValueError(
                f"duplicate track {parsed['track']!r} for model={parsed['model']!r} "
                f"ep={parsed['ep']!r} overlap_percent={parsed['overlap_percent']}"
            )
        group[parsed["track"]] = parsed
        by_model_ep.setdefault(
            (parsed["model"], parsed["ep"]), {}
        ).setdefault(parsed["overlap_percent"], {})[parsed["track"]] = parsed

    groups = [
        _group_stats(model, ep, overlap, list(track_rows.values()))
        for (model, ep, overlap), track_rows in sorted(
            groups_map.items(),
            key=lambda item: (
                _sort_value(item[0][0]),
                _sort_value(item[0][1]),
                _sort_value(item[0][2]),
            ),
        )
    ]

    pairs = []
    for (model, ep), overlap_map in sorted(
        by_model_ep.items(),
        key=lambda item: (_sort_value(item[0][0]), _sort_value(item[0][1])),
    ):
        overlaps = sorted(
            value
            for value in overlap_map
            if isinstance(value, int) and not isinstance(value, bool)
        )
        for low_index, low in enumerate(overlaps):
            for high in overlaps[low_index + 1 :]:
                low_rows = overlap_map[low]
                high_rows = overlap_map[high]
                matched = sorted(set(low_rows) & set(high_rows))
                if not matched:
                    continue
                pair_stems = {}
                for name in NI_ORDER:
                    deltas = []
                    for track in matched:
                        low_value = low_rows[track]["sdr"][name]
                        high_value = high_rows[track]["sdr"][name]
                        if low_value is not None and high_value is not None:
                            delta = low_value - high_value
                            if math.isfinite(delta):
                                deltas.append(delta)
                    pair_stems[name] = {"median_delta_db": _median(deltas)}
                worst_deltas = []
                drops = []
                for track in matched:
                    low_worst = _worst_stem(low_rows[track])
                    high_worst = _worst_stem(high_rows[track])
                    if low_worst is None or high_worst is None:
                        continue
                    worst_delta = low_worst - high_worst
                    if math.isfinite(worst_delta):
                        worst_deltas.append(worst_delta)
                    for name in NI_ORDER:
                        low_value = low_rows[track]["sdr"][name]
                        high_value = high_rows[track]["sdr"][name]
                        if low_value is not None and high_value is not None:
                            drop = high_value - low_value
                            if math.isfinite(drop):
                                drops.append(drop)
                pairs.append(
                    {
                        "model": model,
                        "ep": ep,
                        "lower_overlap_percent": low,
                        "higher_overlap_percent": high,
                        "count_matched": len(matched),
                        "matched_tracks": matched,
                        "stems": pair_stems,
                        "median_worst_stem_delta_db": _median(worst_deltas),
                        "max_drop_db": max(drops) if drops else None,
                    }
                )

    return {"groups": groups, "pairs": pairs}


def _read_jsonl(path: Path) -> list[dict]:
    try:
        text = Path(path).read_text(encoding="utf-8")
    except OSError as exc:
        raise ValueError(f"read {path}: {exc}") from exc
    rows = []
    for line_number, line in enumerate(text.splitlines(), start=1):
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except ValueError as exc:
            raise ValueError(f"read {path}:{line_number}: {exc}") from exc
        if not isinstance(row, dict):
            raise ValueError(f"read {path}:{line_number}: row must be a JSON object")
        rows.append(row)
    return rows


def _write_json(path: Path, result: dict) -> None:
    text = json.dumps(result, indent=2, allow_nan=False) + "\n"
    path.parent.mkdir(parents=True, exist_ok=True)
    handle = tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, delete=False)
    try:
        with handle:
            handle.write(text)
        os.replace(handle.name, path)
    except BaseException:
        Path(handle.name).unlink(missing_ok=True)
        raise


def main(argv=None) -> int:
    args = parse_args(argv)
    try:
        if args.out is not None:
            target = args.out.resolve()
            for source in args.jsonl:
                if target == source.resolve():
                    raise ValueError(f"--out {args.out} would overwrite input {source}")
        rows = []
        for path in args.jsonl:
            rows.extend(_read_jsonl(path))
        result = summarize_rows(rows)
        if args.out is None:
            sys.stdout.write(json.dumps(result, indent=2, allow_nan=False) + "\n")
        else:
            _write_json(args.out, result)
    except (OSError, ValueError, OverflowError) as exc:
        print(f"stem_analysis.ground_truth_summary: error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
