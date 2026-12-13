"""E06.1 sweep: float real-mask reference over a ``bench_split --dump`` dir.

The dump holds ``mix.f32``, ``stem0.f32`` … ``stem3.f32`` (44.1 kHz interleaved
stereo float32, NI stem order) and a ``rate`` file.  For every mask exponent the
sweep computes real masks of the mixture STFT, reconstructs four stems, scores
them against the teacher stems and appends one JSONL row.
"""

import argparse
import json
import math
import time
from pathlib import Path

import numpy as np

from .masks import NI_ORDER, real_masks, reconstruct
from .metrics import si_snr_db, sdr_db
from .stft import stft

EXPERIMENT = "E06.1"
DEFAULT_FFT = 4096
DEFAULT_HOP = 1024
DEFAULT_EXPONENTS = (1.0, 2.0)
MASK_MODE = "stereo"
NOTES = "float32 real masks, stereo, no quantization"


def parse_args(argv=None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="stem_analysis.sweep",
        description="Float real-mask reference sweep over a bench_split dump.",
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


def payload_bytes(n_bins: int, n_frames: int, channels: int) -> int:
    """Float32 mask upper bound: frames * bins * channels * 4 bytes * 3."""
    return n_frames * n_bins * channels * 4 * 3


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
    mask_mode: str,
    audio_seconds: float,
    wall_seconds: float,
    payload_bytes: int,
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
        "mask_mode": mask_mode,
        "audio_seconds": audio_seconds,
        "wall_seconds": wall_seconds,
        "payload_bytes": payload_bytes,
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
    mix, stems, rate = load_dump(args.dump)

    mix_spec = stft(mix, args.fft, args.hop)
    stem_specs = [stft(stem, args.fft, args.hop) for stem in stems]
    n_bins, n_frames, channels = mix_spec.shape
    audio_seconds = mix.shape[0] / rate if rate > 0 else 0.0
    mask_payload = payload_bytes(n_bins, n_frames, channels)

    rows = []
    for exponent in exponents:
        started = time.perf_counter()
        masks = real_masks(mix_spec, stem_specs, exponent=exponent)
        estimates = reconstruct(mix_spec, masks, args.fft, args.hop, mix.shape[0])
        wall_seconds = time.perf_counter() - started

        mixture = np.zeros_like(mix)
        for estimate in estimates:
            mixture += estimate

        sdr_by_stem = {
            name: sdr_db(stems[i], estimates[i]) for i, name in enumerate(NI_ORDER)
        }
        si_snr_by_stem = {
            name: si_snr_db(stems[i], estimates[i]) for i, name in enumerate(NI_ORDER)
        }
        rows.append(
            build_row(
                dump=args.dump,
                n_fft=args.fft,
                hop=args.hop,
                exponent=exponent,
                mask_mode=MASK_MODE,
                audio_seconds=audio_seconds,
                wall_seconds=wall_seconds,
                payload_bytes=mask_payload,
                sdr_by_stem=sdr_by_stem,
                si_snr_by_stem=si_snr_by_stem,
                mixture_sdr_db=sdr_db(mix, mixture),
                mixture_si_snr_db=si_snr_db(mix, mixture),
            )
        )

    write_rows(args.out, rows)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
