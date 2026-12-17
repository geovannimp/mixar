"""E02.2 compare a candidate stem dump against a reference dump.

Reads two verified ``bench_split --dump`` directories with
:func:`stem_analysis.sweep.load_dump`, requires the same input mixture,
model/checkpoint and equal frame counts, and scores each NI stem in the
candidate against the reference: overall SDR and SI-SNR, SDR over the first
and last ``--head-seconds`` window, and the maximum adjacent sample delta
inside ±32 frames of every candidate interior stride boundary.  The same
boundary timestamps are measured in both candidate and reference, so the
boundary discontinuity claim is reproducible.  Output is JSON written either
to ``--out`` or stdout; non-finite scores become ``null``.
"""

import argparse
import hashlib
import json
import math
import os
import sys
import tempfile
from pathlib import Path

import numpy as np

from .dump_layout import MANIFEST_FILENAME, MIX_FILENAME, RATE_FILENAME, stem_filename
from .masks import NI_ORDER
from .metrics import sdr_db, si_snr_db
from .sweep import load_dump

DEFAULT_HEAD_SECONDS = 11.0
DEFAULT_CHUNK_FRAMES = 485_100
BOUNDARY_RADIUS_FRAMES = 32
DUMP_INPUT_FILES = (
    MANIFEST_FILENAME,
    RATE_FILENAME,
    MIX_FILENAME,
    *(stem_filename(i) for i in range(len(NI_ORDER))),
)


def parse_args(argv=None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="stem_analysis.overlap_compare",
        description="Compare a candidate stem dump against a reference dump.",
    )
    parser.add_argument("--reference", type=Path, required=True, help="reference dump directory")
    parser.add_argument("--candidate", type=Path, required=True, help="candidate dump directory")
    parser.add_argument(
        "--head-seconds",
        type=float,
        default=DEFAULT_HEAD_SECONDS,
        help=f"head/tail window length in seconds (default {DEFAULT_HEAD_SECONDS})",
    )
    parser.add_argument(
        "--chunk-frames",
        type=int,
        default=DEFAULT_CHUNK_FRAMES,
        help=f"SCNet chunk length in frames (default {DEFAULT_CHUNK_FRAMES})",
    )
    parser.add_argument("--out", type=Path, help="JSON output path (default stdout)")
    args = parser.parse_args(argv)
    if not math.isfinite(args.head_seconds) or args.head_seconds <= 0.0:
        parser.error("--head-seconds must be finite and positive")
    if args.chunk_frames <= 0:
        parser.error("--chunk-frames must be positive")
    return args


def _finite(value):
    if value is None:
        return None
    value = float(value)
    return value if math.isfinite(value) else None


def _read_manifest(dump: Path) -> tuple[dict, str]:
    path = dump / MANIFEST_FILENAME
    try:
        raw = path.read_bytes()
    except OSError as exc:
        raise ValueError(f"read {path}: {exc}") from exc
    try:
        manifest = json.loads(raw)
    except ValueError as exc:
        raise ValueError(f"read {path}: {exc}") from exc
    if not isinstance(manifest, dict):
        raise ValueError(f"{path} must contain a JSON object")
    return manifest, hashlib.sha256(raw).hexdigest()


def _overlap_percent(manifest: dict, label: str) -> int:
    value = manifest.get("overlap_percent")
    if type(value) is not int or not 0 <= value < 100:
        raise ValueError(
            f"{label} manifest overlap_percent must be an integer in 0..99, got {value!r}"
        )
    return value


def _provenance(
    dump: Path, manifest: dict, manifest_hash: str, overlap: int
) -> dict:
    return {
        "dump": str(dump),
        "manifest_sha256": manifest_hash,
        "model": manifest.get("model"),
        "ep": manifest.get("ep"),
        "overlap_percent": overlap,
    }


def _boundary_positions(frames: int, chunk_frames: int, overlap_percent: int) -> list[int]:
    stride = chunk_frames * (100 - overlap_percent) // 100
    if stride <= 0:
        raise ValueError(
            f"chunk_frames {chunk_frames} and overlap_percent {overlap_percent} yield no stride"
        )
    border = chunk_frames - stride
    if border > 0 and frames > 2 * border:
        # SCNet starts segments on the reflect-padded signal and trims `border`
        # samples from the output, shifting interior boundaries to offset - border.
        positions = []
        for offset in range(stride, frames + border, stride):
            position = offset - border
            if 0 < position < frames:
                positions.append(position)
        return positions
    return list(range(stride, frames, stride))


def _boundary_max_delta(stem: np.ndarray, boundaries: list[int]) -> float | None:
    frames = stem.shape[0]
    best = 0.0
    radius = BOUNDARY_RADIUS_FRAMES
    for boundary in boundaries:
        low = boundary - radius
        high = boundary + radius
        if low < 0 or high >= frames:
            continue
        window = stem[low : high + 1]
        if window.shape[0] < 2:
            continue
        if not np.isfinite(window).all():
            return None
        delta = float(np.max(np.abs(np.diff(window, axis=0))))
        if not math.isfinite(delta):
            return None
        if delta > best:
            best = delta
    return best


def _require_matching_provenance(ref_manifest: dict, cand_manifest: dict) -> None:
    for field in ("mix_sha256", "model", "model_sha256"):
        ref_value = ref_manifest.get(field)
        cand_value = cand_manifest.get(field)
        if not isinstance(ref_value, str) or not isinstance(cand_value, str):
            raise ValueError(f"manifest {field} must be a string")
        if ref_value != cand_value:
            raise ValueError(
                f"{field} mismatch: reference {ref_value!r}, candidate {cand_value!r}"
            )


def compare_dumps(
    reference: Path,
    candidate: Path,
    *,
    head_seconds: float = DEFAULT_HEAD_SECONDS,
    chunk_frames: int = DEFAULT_CHUNK_FRAMES,
) -> dict:
    """Score ``candidate`` against ``reference``; raise ValueError on invalid input."""
    reference = Path(reference)
    candidate = Path(candidate)
    if not math.isfinite(head_seconds) or head_seconds <= 0.0:
        raise ValueError("head_seconds must be finite and positive")
    if chunk_frames <= 0:
        raise ValueError("chunk_frames must be positive")

    ref_manifest, ref_hash = _read_manifest(reference)
    cand_manifest, cand_hash = _read_manifest(candidate)
    ref_overlap = _overlap_percent(ref_manifest, "reference")
    cand_overlap = _overlap_percent(cand_manifest, "candidate")

    ref_mix, ref_stems, ref_rate, _ = load_dump(reference)
    cand_mix, cand_stems, cand_rate, _ = load_dump(candidate)
    if ref_rate != cand_rate:
        raise ValueError(f"sample rate mismatch: reference {ref_rate}, candidate {cand_rate}")
    if ref_mix.shape != cand_mix.shape:
        raise ValueError(
            "shape mismatch: reference has "
            f"{ref_mix.shape[0]} frames, candidate has {cand_mix.shape[0]} frames"
        )
    for index, (ref_stem, cand_stem) in enumerate(zip(ref_stems, cand_stems)):
        if ref_stem.shape != cand_stem.shape:
            raise ValueError(
                f"shape mismatch for stem{index}: reference {ref_stem.shape}, "
                f"candidate {cand_stem.shape}"
            )

    _require_matching_provenance(ref_manifest, cand_manifest)

    frames = ref_mix.shape[0]
    duration_seconds = frames / ref_rate
    if head_seconds >= duration_seconds:
        window = frames
    else:
        window = int(head_seconds * ref_rate)
    if window < 1:
        raise ValueError("head_seconds is shorter than one frame")
    boundaries = _boundary_positions(frames, chunk_frames, cand_overlap)

    stems = {}
    for index, name in enumerate(NI_ORDER):
        ref_stem = ref_stems[index]
        cand_stem = cand_stems[index]
        head_ref, head_cand = ref_stem[:window], cand_stem[:window]
        tail_ref, tail_cand = ref_stem[-window:], cand_stem[-window:]
        stems[name] = {
            "sdr_db": _finite(sdr_db(ref_stem, cand_stem)),
            "si_snr_db": _finite(si_snr_db(ref_stem, cand_stem)),
            "head_sdr_db": _finite(sdr_db(head_ref, head_cand)),
            "head_si_snr_db": _finite(si_snr_db(head_ref, head_cand)),
            "tail_sdr_db": _finite(sdr_db(tail_ref, tail_cand)),
            "tail_si_snr_db": _finite(si_snr_db(tail_ref, tail_cand)),
            "boundary_max_delta": {
                "candidate": _finite(_boundary_max_delta(cand_stem, boundaries)),
                "reference": _finite(_boundary_max_delta(ref_stem, boundaries)),
            },
        }

    return {
        "reference": _provenance(reference, ref_manifest, ref_hash, ref_overlap),
        "candidate": _provenance(candidate, cand_manifest, cand_hash, cand_overlap),
        "reference_manifest_sha256": ref_hash,
        "candidate_manifest_sha256": cand_hash,
        "model": cand_manifest.get("model"),
        "ep": cand_manifest.get("ep"),
        "overlap_percent": cand_overlap,
        "reference_overlap_percent": ref_overlap,
        "frames": frames,
        "head_seconds": head_seconds,
        "chunk_frames": chunk_frames,
        "stems": stems,
    }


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


def _reject_dump_overwrite(out: Path, reference: Path, candidate: Path) -> None:
    out_path = out.resolve()
    for dump in (reference, candidate):
        for name in DUMP_INPUT_FILES:
            protected = (dump / name).resolve()
            if out_path == protected:
                raise ValueError(f"--out {out} would overwrite dump input {dump / name}")


def main(argv=None) -> int:
    args = parse_args(argv)
    try:
        if args.out is not None:
            _reject_dump_overwrite(args.out, args.reference, args.candidate)
        result = compare_dumps(
            args.reference,
            args.candidate,
            head_seconds=args.head_seconds,
            chunk_frames=args.chunk_frames,
        )
        if args.out is None:
            sys.stdout.write(json.dumps(result, indent=2, allow_nan=False) + "\n")
        else:
            _write_json(args.out, result)
    except (OSError, ValueError) as exc:
        print(f"stem_analysis.overlap_compare: error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
