"""E06 sweep: float, banded, quantized and compressed real-mask reference.

The dump holds ``mix.f32``, ``stem0.f32`` … ``stem3.f32`` (44.1 kHz interleaved
stereo float32, NI stem order), a ``rate`` file and ``manifest.json``.
For every combination of mask exponent, band resolution, bit depth, mask
rate and compression passed on the command line, the sweep builds ideal-ratio
masks over the mixture STFT, reconstructs four stems and writes one JSONL row.

``--bits 0`` stores all four float32 coefficient planes (the float reference);
a positive bit depth quantizes the simplex weights at band resolution and
bit-packs three coefficients per cell.  ``--mask-mode shared`` pools channels
before the masks are built and transmits one mask for both channels.
``--git-sha`` (default ``MIXAR_GIT_SHA``) records the experiment revision as
``experiment_git_sha``, distinct from the dump producer's ``teacher_git_sha``.
"""

import argparse
import hashlib
import json
import math
import os
import sys
import tempfile
import time
from pathlib import Path

import numpy as np

from .bands import band_edges, interpolate_bands, to_band_powers
from .masks import NI_ORDER, _normalise_masks, _shared_power, reconstruct
from .metrics import sdr_db, si_snr_db
from .pack import (
    apply_delta,
    compress,
    decimate_frames,
    decompress,
    interpolate_frames,
    pack_masks,
    undo_delta,
    unpack_masks,
)
from .quantize import dequantize_simplex, quantize_simplex
from .stft import stft

EXPERIMENT = "E06.6"
DUMP_RATE = 44_100
DEFAULT_FFT = 4096
DEFAULT_HOP = 1024
DEFAULT_EXPONENTS = (1.0, 2.0)
DEFAULT_BANDS = ("full",)
DEFAULT_BITS = (0,)
DEFAULT_MASK_RATES = ("full",)
DEFAULT_COMPRESSIONS = ("raw",)
DEFAULT_MASK_MODES = ("shared",)

BAND_CHOICES = ("full", "32", "64", "128", "256", "512")
BIT_CHOICES = (0, 2, 4, 6, 8)
MASK_RATE_CHOICES = ("full", "10", "20", "43", "86")
COMPRESS_CHOICES = ("raw", "delta", "zstd1", "zstd3", "zstd6")
MASK_MODE_CHOICES = ("shared", "stereo")
COMPRESS_SETTINGS = {
    "raw": (None, False),
    "delta": (3, True),
    "zstd1": (1, False),
    "zstd3": (3, False),
    "zstd6": (6, False),
}
NOTES = (
    "band masks: float reference stores four planes; quantized rows pack three "
    "coefficients (fourth implied); delta/zstd payload compression"
)


def parse_args(argv=None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="stem_analysis.sweep",
        description="Banded, quantized and compressed real-mask sweep.",
    )
    parser.add_argument("--dump", type=Path, required=True, help="bench_split --dump directory")
    parser.add_argument("--out", type=Path, required=True, help="JSONL output path")
    parser.add_argument("--fft", type=int, default=DEFAULT_FFT, help="FFT size (default 4096)")
    parser.add_argument("--hop", type=int, default=DEFAULT_HOP, help="hop size (default 1024)")
    parser.add_argument(
        "--exponent",
        type=float,
        action="append",
        dest="exponents",
        metavar="P",
        help="mask power exponent (repeatable; default 1 and 2)",
    )
    parser.add_argument(
        "--bands",
        action="append",
        dest="bands",
        choices=BAND_CHOICES,
        help="frequency bands (repeatable; default full)",
    )
    parser.add_argument(
        "--bits",
        type=int,
        action="append",
        dest="bits",
        choices=BIT_CHOICES,
        help="coefficient bits; 0 = float reference (repeatable; default 0)",
    )
    parser.add_argument(
        "--mask-rate",
        action="append",
        dest="mask_rates",
        choices=MASK_RATE_CHOICES,
        help="mask rate in Hz (repeatable; default full)",
    )
    parser.add_argument(
        "--compress",
        action="append",
        dest="compressions",
        choices=COMPRESS_CHOICES,
        help="payload compression (repeatable; default raw)",
    )
    parser.add_argument(
        "--mask-mode",
        action="append",
        dest="mask_modes",
        choices=MASK_MODE_CHOICES,
        help="shared or per-channel masks (repeatable; default shared)",
    )
    parser.add_argument(
        "--git-sha",
        default=os.environ.get("MIXAR_GIT_SHA") or None,
        help="experiment revision recorded as experiment_git_sha (default MIXAR_GIT_SHA)",
    )
    args = parser.parse_args(argv)
    if args.exponents is not None and any(
        not math.isfinite(p) or not 0.0 < p <= 16.0 for p in args.exponents
    ):
        parser.error("--exponent must be finite and within 0 < P <= 16")
    return args


def _read_f32(path: Path, frames: int, digest: str) -> np.ndarray:
    data = path.read_bytes()
    if not data or len(data) % 8:
        raise ValueError(f"{path} does not contain non-empty interleaved stereo float32")
    if len(data) // 8 != frames:
        raise ValueError(f"{path} has {len(data) // 8} frames but manifest.json declares {frames}")
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"{path} SHA-256 does not match manifest.json (stale dump)")
    return np.frombuffer(data, dtype="<f4").reshape(-1, 2)


def load_dump_with_manifest(
    dump: Path,
) -> tuple[np.ndarray, list[np.ndarray], int, dict, dict]:
    """Read and verify one dump generation, returning row provenance and manifest."""
    manifest_path = dump / "manifest.json"
    try:
        manifest_bytes = manifest_path.read_bytes()
        manifest = json.loads(manifest_bytes)
    except (OSError, ValueError) as exc:
        raise ValueError(f"read {manifest_path}: {exc}") from exc
    if not isinstance(manifest, dict):
        raise ValueError(f"{manifest_path} must contain a JSON object")
    for field, expected in (("schema", 1), ("sample_rate", DUMP_RATE)):
        if type(manifest.get(field)) is not int or manifest[field] != expected:
            raise ValueError(f"{manifest_path} {field} must be {expected}")
    frames = manifest.get("frames")
    if type(frames) is not int or frames <= 0:
        raise ValueError(f"{manifest_path} frames must be a positive integer")

    rate_path = dump / "rate"
    try:
        rate_text = rate_path.read_text(encoding="utf-8").strip()
    except FileNotFoundError as exc:
        raise ValueError(f"{rate_path} is missing; expected {DUMP_RATE}") from exc
    if rate_text != str(DUMP_RATE):
        raise ValueError(f"{rate_path} must contain {DUMP_RATE}, got {rate_text!r}")
    if manifest.get("rate_file") != rate_text:
        raise ValueError(f"{manifest_path} rate_file does not match {rate_path}")

    mix_hash = manifest.get("mix_sha256")
    if not isinstance(mix_hash, str):
        raise ValueError(f"{manifest_path} mix_sha256 must be a string")
    stem_hashes = manifest.get("stems_sha256")
    if (
        not isinstance(stem_hashes, list)
        or len(stem_hashes) != len(NI_ORDER)
        or not all(isinstance(digest, str) for digest in stem_hashes)
    ):
        raise ValueError(f"{manifest_path} stems_sha256 must contain four hash strings")

    teacher = {"dump_manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest()}
    for field in ("model", "model_sha256", "ep", "git_sha"):
        value = manifest.get(field)
        if value is not None and not isinstance(value, str):
            raise ValueError(f"{manifest_path} {field} must be a string or null")
        teacher[f"teacher_{field}"] = value

    mix = _read_f32(dump / "mix.f32", frames, mix_hash)
    stems = [
        _read_f32(dump / f"stem{i}.f32", frames, digest) for i, digest in enumerate(stem_hashes)
    ]
    return mix, stems, DUMP_RATE, teacher, manifest


def load_dump(dump: Path) -> tuple[np.ndarray, list[np.ndarray], int, dict]:
    """Read and verify one dump generation, returning its row provenance."""
    mix, stems, rate, teacher, _manifest = load_dump_with_manifest(dump)
    return mix, stems, rate, teacher


def _repair_simplex(coeffs: np.ndarray, limit: int) -> np.ndarray:
    """Trim rounded temporal interpolation back onto the unit budget."""
    if not (coeffs.sum(axis=0) > limit).any():
        return coeffs
    flat = coeffs.reshape(3, -1).astype(np.int64)
    active = np.flatnonzero(flat.sum(axis=0) > limit)
    while active.size:
        rows = flat[:, active].argmax(axis=0)
        flat[rows, active] -= 1
        active = active[flat[:, active].sum(axis=0) > limit]
    return flat.reshape(coeffs.shape).astype(np.uint16)


def _keep_every(mask_rate_hz: float | None, frame_rate_hz: float) -> int:
    if mask_rate_hz is None:
        return 1
    return max(1, int(round(frame_rate_hz / mask_rate_hz)))


def _encode_masks(
    masks: np.ndarray,
    bits: int,
    keep_every: int,
    compression: str,
):
    level, delta = COMPRESS_SETTINGS[compression]
    if bits > 0:
        encoded = quantize_simplex(masks, bits)
    else:
        # The float reference stores all four planes, so the fourth coefficient
        # is transmitted instead of being re-derived from the unit budget.
        encoded = np.ascontiguousarray(masks, dtype=np.float32)
    stored = decimate_frames(encoded, keep_every, axis=2)
    if delta:
        # Float rows retain the exact coefficients by differencing their bit patterns.
        stored = apply_delta(stored, bits) if bits > 0 else apply_delta(stored.view(np.uint32), 32)
    payload = pack_masks(stored, bits) if bits > 0 else stored.tobytes()
    return payload, compress(payload, level), level, delta


def _decode_masks(
    blob: bytes,
    stored_shape: tuple[int, int, int],
    frames: int,
    keep_every: int,
    edges: np.ndarray,
    n_bins: int,
    bits: int,
    level: int | None,
    delta: bool,
) -> np.ndarray:
    raw = decompress(blob, level)
    if bits > 0:
        # Read the packed integers before reversing their delta and rebuilding masks.
        stored = unpack_masks(raw, math.prod(stored_shape), bits).reshape(3, *stored_shape)
        if delta:
            stored = undo_delta(stored, bits)
        encoded = interpolate_frames(stored, frames, keep_every, axis=2)
        masks = dequantize_simplex(_repair_simplex(encoded, (1 << bits) - 1), bits)
    else:
        stored = np.frombuffer(raw, dtype=np.float32).reshape((4, *stored_shape))
        if delta:
            stored = undo_delta(stored.view(np.uint32), 32).view(np.float32)
        masks = interpolate_frames(stored, frames, keep_every, axis=2)
    return interpolate_bands(masks, edges, n_bins).astype(np.float32, copy=False)


def _finite(value):
    if value is None:
        return None
    value = float(value)
    return value if math.isfinite(value) else None


def build_row(
    *,
    dump: Path,
    teacher: dict,
    git_sha: str | None,
    n_fft: int,
    hop: int,
    exponent: float,
    bands: int,
    bits: int,
    mask_rate_hz,
    effective_mask_rate_hz: float,
    stored_frames: int,
    compression: str,
    mask_mode: str,
    audio_seconds: float,
    wall_seconds: float,
    payload_bytes: int,
    compressed_bytes: int,
    mb_per_5min,
    mix_stft_ms: float,
    decode_ms: float,
    decode_rtf,
    decode_rtf_per_stem,
    sdr_by_stem: dict,
    si_snr_by_stem: dict,
    mixture_sdr_db,
    mixture_si_snr_db,
    notes: str = NOTES,
) -> dict:
    """Assemble one JSONL row; non-finite measurements serialise as ``null``."""
    return {
        "experiment": EXPERIMENT,
        "dump": str(dump),
        **teacher,
        "experiment_git_sha": git_sha,
        "fft": n_fft,
        "hop": hop,
        "exponent": exponent,
        "bands": bands,
        "bits": bits,
        "mask_rate_hz": mask_rate_hz,
        "effective_mask_rate_hz": effective_mask_rate_hz,
        "stored_frames": stored_frames,
        "compress": compression,
        "mask_mode": mask_mode,
        "audio_seconds": audio_seconds,
        "wall_seconds": wall_seconds,
        "payload_bytes": payload_bytes,
        "compressed_bytes": compressed_bytes,
        "mb_per_5min": _finite(mb_per_5min),
        "mix_stft_ms": _finite(mix_stft_ms),
        "decode_ms": _finite(decode_ms),
        "decode_rtf": _finite(decode_rtf),
        "decode_rtf_per_stem": _finite(decode_rtf_per_stem),
        "sdr_db_by_stem": {name: _finite(value) for name, value in sdr_by_stem.items()},
        "si_snr_db_by_stem": {name: _finite(value) for name, value in si_snr_by_stem.items()},
        "mixture_sdr_db": _finite(mixture_sdr_db),
        "mixture_si_snr_db": _finite(mixture_si_snr_db),
        "notes": notes,
    }


def write_rows(path: Path, rows: list[dict]) -> None:
    lines = [json.dumps(row, allow_nan=False) + "\n" for row in rows]
    path.parent.mkdir(parents=True, exist_ok=True)
    handle = tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, delete=False)
    try:
        with handle:
            handle.writelines(lines)
        os.replace(handle.name, path)
    except BaseException:
        Path(handle.name).unlink(missing_ok=True)
        raise


def main(argv=None) -> int:
    args = parse_args(argv)
    exponents = args.exponents if args.exponents is not None else list(DEFAULT_EXPONENTS)
    band_labels = args.bands if args.bands is not None else list(DEFAULT_BANDS)
    bits_list = args.bits if args.bits is not None else list(DEFAULT_BITS)
    rate_labels = args.mask_rates if args.mask_rates is not None else list(DEFAULT_MASK_RATES)
    compressions = (
        args.compressions if args.compressions is not None else list(DEFAULT_COMPRESSIONS)
    )
    mask_modes = args.mask_modes if args.mask_modes is not None else list(DEFAULT_MASK_MODES)

    n_bins = args.fft // 2 + 1
    try:
        band_counts = [n_bins if label == "full" else int(label) for label in band_labels]
        band_configs = [(bands, band_edges(n_bins, bands)) for bands in band_counts]
        mix, stems, rate, teacher = load_dump(args.dump)
        mix_stft_started = time.perf_counter()
        mix_spec = stft(mix, args.fft, args.hop)
        mix_stft_ms = (time.perf_counter() - mix_stft_started) * 1000.0
        magnitude = np.abs(np.stack([stft(stem, args.fft, args.hop) for stem in stems]))
    except (OSError, ValueError) as exc:
        print(f"stem_analysis.sweep: error: {exc}", file=sys.stderr)
        return 2
    audio_seconds = mix.shape[0] / rate
    frame_rate_hz = rate / args.hop

    rows = []
    for exponent in exponents:
        # float64 keeps large exponents from overflowing the power before the
        # masks (and their validation) are built.
        magnitudes = magnitude.astype(np.float64)
        # Silence is decided on |S|**2, never on the exponentiated power: a
        # high exponent can shrink an audible bin below the silence threshold.
        silence_power = magnitudes * magnitudes
        power = magnitudes if exponent == 1.0 else np.power(magnitudes, exponent)
        if not np.isfinite(power).all():
            print(
                "stem_analysis.sweep: error: --exponent produced non-finite power",
                file=sys.stderr,
            )
            return 2
        powers = {"stereo": power}
        silences = {"stereo": silence_power}
        if "shared" in mask_modes:
            powers["shared"] = _shared_power(power)
            silences["shared"] = _shared_power(silence_power)

        for mask_mode in mask_modes:
            source_power = powers[mask_mode]
            source_silence = silences[mask_mode]
            for bands, edges in band_configs:
                band_power = source_power if bands == n_bins else to_band_powers(source_power, edges)
                band_silence = (
                    source_silence
                    if bands == n_bins
                    else to_band_powers(source_silence, edges)
                )
                band_masks = _normalise_masks(band_power, band_silence)
                if not np.isfinite(band_masks).all():
                    print(
                        "stem_analysis.sweep: error: non-finite masks; lower --exponent",
                        file=sys.stderr,
                    )
                    return 2
                shape = band_masks.shape[1:]

                for bits in bits_list:
                    for rate_label in rate_labels:
                        mask_rate_hz = None if rate_label == "full" else float(rate_label)
                        keep_every = _keep_every(mask_rate_hz, frame_rate_hz)
                        effective_mask_rate_hz = frame_rate_hz / keep_every
                        frames = shape[1]
                        stored_frames = math.ceil(frames / keep_every)
                        stored_shape = (shape[0], stored_frames, shape[2])
                        for compression in compressions:
                            started = time.perf_counter()
                            payload, blob, level, delta = _encode_masks(
                                band_masks,
                                bits,
                                keep_every,
                                compression,
                            )
                            decode_started = time.perf_counter()
                            decoded = _decode_masks(
                                blob,
                                stored_shape,
                                frames,
                                keep_every,
                                edges,
                                n_bins,
                                bits,
                                level,
                                delta,
                            )
                            estimates = reconstruct(
                                mix_spec, decoded, args.fft, args.hop, mix.shape[0]
                            )
                            decode_ended = time.perf_counter()
                            decode_seconds = decode_ended - decode_started
                            wall_seconds = decode_ended - started

                            mixture = np.zeros_like(mix)
                            for estimate in estimates:
                                mixture += estimate

                            compressed_bytes = len(blob)
                            rows.append(
                                build_row(
                                    dump=args.dump,
                                    teacher=teacher,
                                    git_sha=args.git_sha,
                                    n_fft=args.fft,
                                    hop=args.hop,
                                    exponent=exponent,
                                    bands=bands,
                                    bits=bits,
                                    mask_rate_hz=mask_rate_hz,
                                    effective_mask_rate_hz=effective_mask_rate_hz,
                                    stored_frames=stored_frames,
                                    compression=compression,
                                    mask_mode=mask_mode,
                                    audio_seconds=audio_seconds,
                                    wall_seconds=wall_seconds,
                                    payload_bytes=len(payload),
                                    compressed_bytes=compressed_bytes,
                                    mb_per_5min=compressed_bytes / audio_seconds * 300.0 / 1e6,
                                    mix_stft_ms=mix_stft_ms,
                                    decode_ms=(decode_seconds * 1000.0) + mix_stft_ms,
                                    decode_rtf=((decode_seconds * 1000.0) + mix_stft_ms)
                                    / 1000.0
                                    / audio_seconds,
                                    decode_rtf_per_stem=((decode_seconds * 1000.0) + mix_stft_ms)
                                    / 1000.0
                                    / (audio_seconds * len(NI_ORDER)),
                                    sdr_by_stem={
                                        name: sdr_db(stems[i], estimates[i])
                                        for i, name in enumerate(NI_ORDER)
                                    },
                                    si_snr_by_stem={
                                        name: si_snr_db(stems[i], estimates[i])
                                        for i, name in enumerate(NI_ORDER)
                                    },
                                    mixture_sdr_db=sdr_db(mix, mixture),
                                    mixture_si_snr_db=si_snr_db(mix, mixture),
                                )
                            )

    write_rows(args.out, rows)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
