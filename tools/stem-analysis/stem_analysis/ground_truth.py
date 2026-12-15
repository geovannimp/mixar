"""E02.2 compare a bench_split dump against MUSDB18-HQ ground-truth WAV stems.

Reads a verified ``bench_split --dump`` directory and the four ground-truth
stems (``drums.wav``, ``bass.wav``, ``other.wav``, ``vocals.wav``, NI order)
from a track directory.  WAV input may be 16/24/32-bit PCM or 32-bit IEEE
float, mono or interleaved stereo; mono is duplicated to stereo.  Ground-truth
sample rates must match the dump.  Ground-truth stems may be longer than a
dump excerpt (the first ``frames`` are evaluated), but must be at least as
long as the dump and all four stems must have equal length.

Each stem is scored with SDR and SI-SNR overall and over the first and last
``head_seconds`` of audio.  Non-finite scores become ``null`` so the result is
strict JSON.  ``--out`` atomically replaces a JSON file, ``--jsonl`` appends
one line, and stdout is the default; outputs may never overwrite dump inputs
or ground-truth WAVs.
"""

import argparse
import json
import math
import os
import struct
import sys
import tempfile
from pathlib import Path

import numpy as np

from .masks import NI_ORDER
from .metrics import sdr_db, si_snr_db
from .sweep import load_dump_with_manifest

EXPERIMENT = "E02.2"
DEFAULT_HEAD_SECONDS = 11.0
DUMP_INPUT_FILES = (
    "manifest.json",
    "rate",
    "sha256",
    "mix.f32",
    *(f"stem{i}.f32" for i in range(len(NI_ORDER))),
)
GROUND_TRUTH_FILES = ("mixture.wav", *(f"{name}.wav" for name in NI_ORDER))


def parse_args(argv=None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="stem_analysis.ground_truth",
        description="Compare a candidate stem dump against MUSDB ground-truth WAV stems.",
    )
    parser.add_argument("--dump", type=Path, required=True, help="bench_split --dump directory")
    parser.add_argument(
        "--gt-dir", type=Path, required=True, help="directory with drums/bass/other/vocals WAVs"
    )
    parser.add_argument(
        "--head-seconds",
        type=float,
        default=DEFAULT_HEAD_SECONDS,
        help=f"head/tail window length in seconds (default {DEFAULT_HEAD_SECONDS})",
    )
    parser.add_argument(
        "--track", help="track label recorded in the row (default: manifest track/source)"
    )
    output = parser.add_mutually_exclusive_group()
    output.add_argument("--out", type=Path, help="atomic JSON output path (default stdout)")
    output.add_argument("--jsonl", type=Path, help="append one JSON line to this file")
    args = parser.parse_args(argv)
    if not math.isfinite(args.head_seconds) or args.head_seconds <= 0.0:
        parser.error("--head-seconds must be finite and positive")
    if args.track is not None and not args.track.strip():
        parser.error("--track must be non-empty")
    return args


def _finite(value):
    if value is None:
        return None
    value = float(value)
    return value if math.isfinite(value) else None


def read_wav_stereo(path: Path) -> tuple[np.ndarray, int]:
    """Read a PCM 16/24/32 or IEEE float32 WAV as float32 ``(frames, 2)`` + rate."""
    path = Path(path)
    try:
        data = path.read_bytes()
    except OSError as exc:
        raise ValueError(f"read {path}: {exc}") from exc
    if len(data) < 12 or data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise ValueError(f"read {path}: not a RIFF/WAVE file")
    riff_size = struct.unpack_from("<I", data, 4)[0]
    riff_end = 8 + riff_size
    if riff_end < 12 or riff_end > len(data):
        raise ValueError(f"read {path}: truncated RIFF chunk")

    fmt_range = None
    data_range = None
    pos = 12
    while pos + 8 <= riff_end:
        chunk_id = data[pos : pos + 4]
        size = struct.unpack_from("<I", data, pos + 4)[0]
        start = pos + 8
        end = start + size
        if end > riff_end:
            raise ValueError(f"read {path}: truncated {chunk_id!r} chunk")
        if chunk_id == b"fmt ":
            if fmt_range is not None:
                raise ValueError(f"read {path}: duplicate fmt chunk")
            fmt_range = (start, end)
        elif chunk_id == b"data":
            if data_range is not None:
                raise ValueError(f"read {path}: duplicate data chunk")
            data_range = (start, end)
        pos = end + (size & 1)

    if fmt_range is None or fmt_range[1] - fmt_range[0] < 16:
        raise ValueError(f"read {path}: missing or short fmt chunk")
    if data_range is None:
        raise ValueError(f"read {path}: missing data chunk")
    fmt_start = fmt_range[0]
    format_tag, channels, rate, _byte_rate, block_align, bits = struct.unpack_from(
        "<HHIIHH", data, fmt_start
    )
    if format_tag == 0xFFFE:
        if fmt_range[1] - fmt_start < 40:
            raise ValueError(f"read {path}: extensible fmt chunk is too short")
        cb_size = struct.unpack_from("<H", data, fmt_start + 16)[0]
        if cb_size < 22:
            raise ValueError(f"read {path}: extensible fmt chunk cbSize is too small")
        subformat = struct.unpack_from("<I", data, fmt_start + 24)[0]
        guid_tail = data[fmt_start + 28 : fmt_start + 40]
        if guid_tail != bytes.fromhex("00001000800000aa00389b71"):
            raise ValueError(
                f"read {path}: unsupported WAVE_FORMAT_EXTENSIBLE subformat "
                f"{data[fmt_start + 24 : fmt_start + 40].hex()}"
            )
        format_tag = subformat
    if channels not in (1, 2):
        raise ValueError(f"read {path}: unsupported channel count {channels}; expected 1 or 2")
    if rate <= 0:
        raise ValueError(f"read {path}: invalid sample rate {rate}")
    if format_tag == 1:
        if bits not in (16, 24, 32):
            raise ValueError(f"read {path}: unsupported PCM bit depth {bits}")
    elif format_tag == 3:
        if bits != 32:
            raise ValueError(f"read {path}: unsupported IEEE float bit depth {bits}")
    else:
        raise ValueError(f"read {path}: unsupported WAV format tag {format_tag}")
    bytes_per_sample = (bits + 7) // 8
    expected_align = channels * bytes_per_sample
    if block_align != expected_align:
        raise ValueError(
            f"read {path}: block alignment {block_align} does not match "
            f"{channels} channels x {bytes_per_sample} bytes"
        )

    start, end = data_range
    length = end - start
    if length % block_align:
        raise ValueError(f"read {path}: data size {length} is not a whole number of frames")
    frames = length // block_align
    count = frames * channels
    if format_tag == 3:
        samples = (
            np.frombuffer(data, dtype="<f4", offset=start, count=count)
            .reshape(frames, channels)
            .astype(np.float32, copy=False)
        )
    elif bits == 16:
        samples = np.frombuffer(data, dtype="<i2", offset=start, count=count).reshape(
            frames, channels
        ).astype(np.float32)
        samples /= np.float32(32768.0)
    elif bits == 24:
        raw = np.frombuffer(
            data, dtype=np.uint8, offset=start, count=count * 3
        ).reshape(-1, 3)
        ints = (
            raw[:, 0].astype(np.int32)
            | (raw[:, 1].astype(np.int32) << 8)
            | (raw[:, 2].astype(np.int32) << 16)
        )
        ints = (ints ^ 0x800000) - 0x800000
        samples = ints.astype(np.float32).reshape(frames, channels)
        samples /= np.float32(8388608.0)
    else:  # 32-bit PCM
        samples = np.frombuffer(data, dtype="<i4", offset=start, count=count).reshape(
            frames, channels
        ).astype(np.float32)
        samples /= np.float32(2147483648.0)

    if channels == 1:
        samples = np.repeat(samples, 2, axis=1)
    return np.ascontiguousarray(samples, dtype=np.float32), rate


def _track_label(track: str | None, manifest: dict, dump: Path) -> str:
    if track is not None:
        return str(track)
    manifest_track = manifest.get("track")
    if isinstance(manifest_track, str) and manifest_track:
        return manifest_track
    source = manifest.get("source_audio")
    if isinstance(source, str) and source:
        source_path = Path(source)
        if source_path.stem and source_path.stem != "mixture":
            return source_path.stem
        if source_path.parent.name:
            return source_path.parent.name
    return dump.name


def compare_dump_to_ground_truth(
    dump: Path,
    gt_dir: Path,
    *,
    head_seconds: float = DEFAULT_HEAD_SECONDS,
    track: str | None = None,
) -> dict:
    """Score ``dump`` against ``gt_dir``; raise ValueError on invalid input."""
    dump = Path(dump)
    gt_dir = Path(gt_dir)
    if not math.isfinite(head_seconds) or head_seconds <= 0.0:
        raise ValueError("head_seconds must be finite and positive")

    _mix, stems, rate, teacher, manifest = load_dump_with_manifest(dump)
    overlap = manifest.get("overlap_percent")
    if overlap is not None and (type(overlap) is not int or not 0 <= overlap < 100):
        raise ValueError(
            f"{dump / 'manifest.json'} overlap_percent must be an integer in 0..99 "
            f"or null, got {overlap!r}"
        )

    frames = stems[0].shape[0]
    gt_stems = []
    gt_frames = None
    for name in NI_ORDER:
        path = gt_dir / f"{name}.wav"
        if not path.is_file():
            raise ValueError(f"missing ground-truth stem {path}")
        gt_stem, gt_rate = read_wav_stereo(path)
        if gt_rate != rate:
            raise ValueError(
                f"sample rate mismatch for {path}: dump {rate}, ground truth {gt_rate}"
            )
        if gt_stem.shape[0] < frames:
            raise ValueError(
                f"frame count mismatch for {path}: dump {frames}, "
                f"ground truth {gt_stem.shape[0]}"
            )
        if gt_frames is None:
            gt_frames = gt_stem.shape[0]
        elif gt_stem.shape[0] != gt_frames:
            raise ValueError(
                f"ground-truth stem frame count mismatch for {path}: "
                f"expected {gt_frames}, got {gt_stem.shape[0]}"
            )
        gt_stems.append(gt_stem[:frames])
    assert gt_frames is not None

    duration_seconds = frames / rate
    if head_seconds >= duration_seconds:
        window = frames
    else:
        window = int(head_seconds * rate)
    if window < 1:
        raise ValueError("head_seconds is shorter than one frame")

    stems_result = {}
    for index, name in enumerate(NI_ORDER):
        gt_stem = gt_stems[index]
        estimate = stems[index]
        head_gt, head_est = gt_stem[:window], estimate[:window]
        tail_gt, tail_est = gt_stem[-window:], estimate[-window:]
        stems_result[name] = {
            "sdr_db": _finite(sdr_db(gt_stem, estimate)),
            "si_snr_db": _finite(si_snr_db(gt_stem, estimate)),
            "head_sdr_db": _finite(sdr_db(head_gt, head_est)),
            "head_si_snr_db": _finite(si_snr_db(head_gt, head_est)),
            "tail_sdr_db": _finite(sdr_db(tail_gt, tail_est)),
            "tail_si_snr_db": _finite(si_snr_db(tail_gt, tail_est)),
        }

    return {
        "experiment": EXPERIMENT,
        "dump": str(dump),
        "dump_manifest_sha256": teacher["dump_manifest_sha256"],
        "track": _track_label(track, manifest, dump),
        "model": teacher["teacher_model"],
        "model_sha256": teacher["teacher_model_sha256"],
        "ep": teacher["teacher_ep"],
        "overlap_percent": overlap,
        "git_sha": teacher["teacher_git_sha"],
        "rate": rate,
        "frames": frames,
        "gt_frames": gt_frames,
        "seconds": duration_seconds,
        "head_seconds": head_seconds,
        "stems": stems_result,
    }


def _reject_overwrite(
    target: Path, flag: str, dump: Path, gt_dir: Path
) -> None:
    target_path = Path(target).resolve()
    protected = [
        (dump / name, f"dump input {dump / name}") for name in DUMP_INPUT_FILES
    ] + [
        (gt_dir / name, f"ground-truth WAV {gt_dir / name}") for name in GROUND_TRUTH_FILES
    ]
    target_exists = target_path.exists()
    for path, label in protected:
        if target_path == path.resolve():
            raise ValueError(f"{flag} {target} would overwrite {label}")
        if target_exists and path.exists():
            try:
                same_file = os.path.samefile(target_path, path)
            except OSError:
                same_file = False
            if same_file:
                raise ValueError(f"{flag} {target} would overwrite {label}")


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


def _append_jsonl(path: Path, result: dict) -> None:
    line = (json.dumps(result, allow_nan=False) + "\n").encode("utf-8")
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a+b") as handle:
        handle.seek(0, os.SEEK_END)
        if handle.tell() > 0:
            handle.seek(-1, os.SEEK_END)
            if handle.read(1) != b"\n":
                handle.write(b"\n")
        handle.write(line)


def main(argv=None) -> int:
    args = parse_args(argv)
    try:
        if args.out is not None:
            _reject_overwrite(args.out, "--out", args.dump, args.gt_dir)
        if args.jsonl is not None:
            _reject_overwrite(args.jsonl, "--jsonl", args.dump, args.gt_dir)
        result = compare_dump_to_ground_truth(
            args.dump,
            args.gt_dir,
            head_seconds=args.head_seconds,
            track=args.track,
        )
        if args.out is None and args.jsonl is None:
            sys.stdout.write(json.dumps(result, indent=2, allow_nan=False) + "\n")
        elif args.out is not None:
            _write_json(args.out, result)
        else:
            _append_jsonl(args.jsonl, result)
    except (OSError, ValueError) as exc:
        print(f"stem_analysis.ground_truth: error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
