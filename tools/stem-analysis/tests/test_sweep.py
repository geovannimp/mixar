import json
import math
import subprocess
import sys
from pathlib import Path

import numpy as np

RATE = 44100
SECONDS = 2
PROJECT_ROOT = Path(__file__).resolve().parents[1]
BANDS = ((80.0, 180.0), (180.0, 400.0), (400.0, 2000.0), (2000.0, 7000.0))


def _write_dump(dump_dir: Path) -> np.ndarray:
    rng = np.random.default_rng(11)
    n = RATE * SECONDS
    freqs = np.fft.rfftfreq(n, 1.0 / RATE)
    stems = []
    for index, (low, high) in enumerate(BANDS):
        noise = rng.standard_normal(n) * 0.02
        spectrum = np.fft.rfft(noise)
        spectrum[(freqs < low) | (freqs >= high)] = 0.0
        mono = np.fft.irfft(spectrum, n).astype(np.float32)
        stereo = np.stack([mono, mono * (0.9 - 0.1 * index)], axis=1).astype(np.float32)
        stems.append(stereo)
    mix = np.sum(stems, axis=0, dtype=np.float32)

    dump_dir.mkdir(parents=True, exist_ok=True)
    for index, stem in enumerate(stems):
        stem.astype("<f4").tofile(dump_dir / f"stem{index}.f32")
    mix.astype("<f4").tofile(dump_dir / "mix.f32")
    (dump_dir / "rate").write_text("44100\n")
    return mix


def _run_sweep(dump_dir: Path, out: Path, *extra: str) -> list[dict]:
    subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.sweep",
            "--dump",
            str(dump_dir),
            "--out",
            str(out),
            *extra,
        ],
        check=True,
        cwd=PROJECT_ROOT,
    )
    return [json.loads(line) for line in out.read_text().splitlines()]


def test_sweep_writes_one_row_per_exponent(tmp_path):
    dump_dir = tmp_path / "dump"
    mix = _write_dump(dump_dir)
    rows = _run_sweep(dump_dir, tmp_path / "out.jsonl", "--mask-mode", "stereo")

    assert len(rows) == 2
    assert {row["exponent"] for row in rows} == {1.0, 2.0}

    frames = 1 + math.ceil(len(mix) / 1024)
    bins = 4096 // 2 + 1
    for row in rows:
        assert row["experiment"]
        assert row["dump"] == str(dump_dir)
        assert row["fft"] == 4096
        assert row["hop"] == 1024
        assert row["bands"] == bins
        assert row["bits"] == 0
        assert row["mask_rate_hz"] is None
        assert row["stored_frames"] == frames
        assert row["compress"] == "raw"
        assert row["mask_mode"] == "stereo"
        assert row["payload_bytes"] == frames * bins * 2 * 4 * 3
        assert row["compressed_bytes"] == row["payload_bytes"]
        assert row["mb_per_5min"] > 0.0
        assert row["decode_ms"] > 0.0
        assert row["decode_rtf"] is not None
        assert row["audio_seconds"] > 0.0
        assert row["mixture_sdr_db"] > 40.0
        assert row["mixture_si_snr_db"] is not None
        assert set(row["sdr_db_by_stem"]) == {"drums", "bass", "other", "vocals"}
        assert all(value is not None for value in row["sdr_db_by_stem"].values())
        assert set(row["si_snr_db_by_stem"]) == {"drums", "bass", "other", "vocals"}


def test_sweep_packed_banded_payload_uses_three_bits_coefficients(tmp_path):
    dump_dir = tmp_path / "dump"
    mix = _write_dump(dump_dir)
    rows = _run_sweep(
        dump_dir,
        tmp_path / "packed.jsonl",
        "--exponent",
        "2",
        "--bands",
        "64",
        "--bits",
        "4",
        "--compress",
        "zstd3",
    )

    assert len(rows) == 1
    row = rows[0]
    assert row["bands"] == 64
    assert row["bits"] == 4
    assert row["mask_mode"] == "shared"
    assert row["mask_rate_hz"] is None
    assert row["compress"] == "zstd3"

    frames = 1 + math.ceil(len(mix) / 1024)
    assert row["stored_frames"] == frames
    assert row["payload_bytes"] == math.ceil(3 * 4 * 64 * frames / 8)
    assert row["payload_bytes"] < 3 * 64 * frames
    assert row["compressed_bytes"] > 0
    assert row["mb_per_5min"] is not None
    assert row["decode_ms"] > 0.0
    assert row["decode_rtf"] is not None
    assert row["mixture_sdr_db"] > 0.0
    assert all(value is not None for value in row["sdr_db_by_stem"].values())


def test_sweep_mask_rate_decimates_stored_payload(tmp_path):
    dump_dir = tmp_path / "dump"
    mix = _write_dump(dump_dir)
    rows = _run_sweep(
        dump_dir,
        tmp_path / "rates.jsonl",
        "--exponent",
        "2",
        "--bands",
        "64",
        "--bits",
        "4",
        "--compress",
        "raw",
        "--mask-rate",
        "full",
        "--mask-rate",
        "20",
    )

    assert len(rows) == 2
    by_rate = {row["mask_rate_hz"]: row for row in rows}
    full = by_rate[None]
    decimated = by_rate[20.0]
    frames = 1 + math.ceil(len(mix) / 1024)

    keep_every = max(1, round(44100 / 1024 / 20))
    stored_frames = math.ceil(frames / keep_every)
    assert keep_every == 2
    assert full["stored_frames"] == frames
    assert decimated["stored_frames"] == stored_frames
    assert decimated["payload_bytes"] == math.ceil(3 * 4 * 64 * stored_frames / 8)
    assert decimated["payload_bytes"] < full["payload_bytes"]
    assert decimated["compressed_bytes"] == decimated["payload_bytes"]
    assert decimated["mixture_sdr_db"] > 0.0
