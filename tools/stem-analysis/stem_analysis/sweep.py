"""E06 sweep: float, banded, quantized and compressed real-mask reference.

The dump holds ``mix.f32``, ``stem0.f32`` … ``stem3.f32`` (44.1 kHz interleaved
stereo float32, NI stem order) and a ``rate`` file.  For every combination of
mask exponent, band resolution, bit depth, mask rate and compression passed on
the command line the sweep builds ideal-ratio masks over the mixture STFT,
reconstructs four stems and appends one JSONL row.

``--bits 0`` keeps full float32 coefficients (the float reference); a positive
bit depth quantizes the simplex weights at band resolution and bit-packs three
coefficients per cell.  ``--mask-mode shared`` pools channels before the masks
are built and transmits one mask for both channels.
"""

import argparse
import json
import math
import time
from pathlib import Path

import numpy as np

from .bands import band_edges, interpolate_bands, to_band_powers
from .masks import NI_ORDER, OTHER_INDEX, reconstruct
from .metrics import si_snr_db, sdr_db
from .pack import (
    compress,
    decimate_frames,
    decompress,
    interpolate_frames,
    pack_masks,
    unpack_masks,
)
from .quantize import dequantize_simplex, quantize_simplex
from .stft import stft

EXPERIMENT = "E06.6"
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
    "delta": (None, True),
    "zstd1": (1, False),
    "zstd3": (3, False),
    "zstd6": (6, False),
}
NOTES = (
    "band masks, optional simplex quantization (three coefficients, fourth "
    "implied), bit packing and delta/zstd payload compression"
)
_EPS = 1e-12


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
    return parser.parse_args(argv)


def _read_f32(path: Path) -> np.ndarray:
    raw = np.fromfile(path, dtype="<f4")
    if raw.size % 2 != 0:
        raise ValueError(f"{path} does not contain interleaved stereo float32")
    return raw.reshape(-1, 2)


def load_dump(dump: Path) -> tuple[np.ndarray, list[np.ndarray], int]:
    """Read the mixture, the four teacher stems, and the sample rate."""
    mix = _read_f32(dump / "mix.f32")
    stems = [_read_f32(dump / f"stem{i}.f32") for i in range(len(NI_ORDER))]
    rate_text = (dump / "rate").read_text(encoding="utf-8").split()
    if not rate_text:
        raise ValueError(f"{dump / 'rate'} is empty")
    rate = int(rate_text[0])
    for i, stem in enumerate(stems):
        if stem.shape != mix.shape:
            raise ValueError(
                f"stem{i}.f32 has {stem.shape[0]} frames but mix.f32 has {mix.shape[0]}"
            )
    return mix, stems, rate


def _normalise_masks(power: np.ndarray) -> np.ndarray:
    """Normalize per-stem power along the stem axis; silent bins go to other."""
    denominator = power.sum(axis=0)
    silent = denominator <= _EPS
    masks = np.divide(power, denominator, out=np.zeros_like(power), where=~silent)
    if silent.any():
        masks[OTHER_INDEX] = np.where(silent, 1.0, masks[OTHER_INDEX])
    return masks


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
        encoded = np.ascontiguousarray(masks[:3], dtype=np.float32)
    stored = decimate_frames(encoded, keep_every, axis=2)
    payload = pack_masks(stored, bits) if bits > 0 else stored.tobytes()
    return payload, compress(payload, level, delta), level, delta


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
    raw = decompress(blob, level, delta)
    count = stored_shape[0] * stored_shape[1] * stored_shape[2]
    if bits > 0:
        stored = unpack_masks(raw, count, bits).reshape(3, *stored_shape)
        encoded = interpolate_frames(stored, frames, keep_every, axis=2)
        masks = dequantize_simplex(_repair_simplex(encoded, (1 << bits) - 1), bits)
    else:
        stored = np.frombuffer(raw, dtype=np.float32).reshape(3, *stored_shape)
        encoded = interpolate_frames(stored, frames, keep_every, axis=2)
        masks = np.empty((4,) + encoded.shape[1:], dtype=np.float64)
        masks[:3] = encoded
        masks[3] = 1.0 - encoded.sum(axis=0)
    return interpolate_bands(masks, edges, n_bins).astype(np.float32)


def _finite(value):
    if value is None:
        return None
    value = float(value)
    return value if math.isfinite(value) else None


def build_row(
    *,
    dump: Path,
    n_fft: int,
    hop: int,
    exponent: float,
    bands: int,
    bits: int,
    mask_rate_hz,
    stored_frames: int,
    compression: str,
    mask_mode: str,
    audio_seconds: float,
    wall_seconds: float,
    payload_bytes: int,
    compressed_bytes: int,
    mb_per_5min,
    decode_ms: float,
    decode_rtf,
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
        "fft": n_fft,
        "hop": hop,
        "exponent": exponent,
        "bands": bands,
        "bits": bits,
        "mask_rate_hz": mask_rate_hz,
        "stored_frames": stored_frames,
        "compress": compression,
        "mask_mode": mask_mode,
        "audio_seconds": audio_seconds,
        "wall_seconds": wall_seconds,
        "payload_bytes": payload_bytes,
        "compressed_bytes": compressed_bytes,
        "mb_per_5min": _finite(mb_per_5min),
        "decode_ms": _finite(decode_ms),
        "decode_rtf": _finite(decode_rtf),
        "sdr_db_by_stem": {name: _finite(value) for name, value in sdr_by_stem.items()},
        "si_snr_db_by_stem": {name: _finite(value) for name, value in si_snr_by_stem.items()},
        "mixture_sdr_db": _finite(mixture_sdr_db),
        "mixture_si_snr_db": _finite(mixture_si_snr_db),
        "notes": notes,
    }


def write_rows(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as handle:
        for row in rows:
            handle.write(json.dumps(row, allow_nan=False) + "\n")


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

    mix, stems, rate = load_dump(args.dump)
    mix_spec = stft(mix, args.fft, args.hop)
    stem_specs = [stft(stem, args.fft, args.hop) for stem in stems]
    stacked = np.stack(stem_specs)
    n_bins, _, _ = mix_spec.shape
    audio_seconds = mix.shape[0] / rate if rate > 0 else 0.0
    frame_rate_hz = rate / args.hop if args.hop > 0 else 0.0

    rows = []
    for exponent in exponents:
        power = np.abs(stacked) ** 2
        if exponent != 2.0:
            power = np.power(power, exponent / 2.0)
        powers = {"stereo": power}
        if "shared" in mask_modes:
            shared = power.mean(axis=-1, keepdims=True)
            powers["shared"] = np.power(shared, exponent / 2.0) if exponent != 2.0 else shared

        for mask_mode in mask_modes:
            source_power = powers[mask_mode]
            for band_label in band_labels:
                bands = n_bins if band_label == "full" else int(band_label)
                edges = band_edges(n_bins, bands)
                band_power = source_power if bands == n_bins else to_band_powers(source_power, edges)
                band_masks = _normalise_masks(band_power)
                shape = band_masks.shape[1:]

                for bits in bits_list:
                    for rate_label in rate_labels:
                        mask_rate_hz = None if rate_label == "full" else float(rate_label)
                        keep_every = _keep_every(mask_rate_hz, frame_rate_hz)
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
                            decode_seconds = time.perf_counter() - decode_started
                            estimates = reconstruct(
                                mix_spec, decoded, args.fft, args.hop, mix.shape[0]
                            )
                            wall_seconds = time.perf_counter() - started

                            mixture = np.zeros_like(mix)
                            for estimate in estimates:
                                mixture += estimate

                            compressed_bytes = len(blob)
                            mb_per_5min = (
                                compressed_bytes / audio_seconds * 300.0 / 1e6
                                if audio_seconds > 0
                                else None
                            )
                            decode_rtf = (
                                decode_seconds / audio_seconds if audio_seconds > 0 else None
                            )
                            rows.append(
                                build_row(
                                    dump=args.dump,
                                    n_fft=args.fft,
                                    hop=args.hop,
                                    exponent=exponent,
                                    bands=bands,
                                    bits=bits,
                                    mask_rate_hz=mask_rate_hz,
                                    stored_frames=stored_frames,
                                    compression=compression,
                                    mask_mode=mask_mode,
                                    audio_seconds=audio_seconds,
                                    wall_seconds=wall_seconds,
                                    payload_bytes=len(payload),
                                    compressed_bytes=compressed_bytes,
                                    mb_per_5min=mb_per_5min,
                                    decode_ms=decode_seconds * 1000.0,
                                    decode_rtf=decode_rtf,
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
