import hashlib
import json
import math
import os
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest

from stem_analysis import ground_truth, sweep

RATE = 44100
PROJECT_ROOT = Path(__file__).resolve().parents[1]
NI_ORDER = ("drums", "bass", "other", "vocals")


def _encode_pcm(samples: np.ndarray, bits: int) -> bytes:
    flat = np.asarray(samples, dtype=np.float64).reshape(-1)
    if bits == 16:
        return np.clip(np.round(flat * 32768.0), -32768, 32767).astype("<i2").tobytes()
    if bits == 24:
        ints = np.clip(np.round(flat * 8388608.0), -8388608, 8388607).astype(np.int64)
        ints &= 0xFFFFFF
        out = np.empty((ints.size, 3), dtype=np.uint8)
        out[:, 0] = ints & 0xFF
        out[:, 1] = (ints >> 8) & 0xFF
        out[:, 2] = (ints >> 16) & 0xFF
        return out.tobytes()
    if bits == 32:
        ints = np.clip(np.round(flat * 2147483648.0), -2147483648, 2147483647)
        return ints.astype("<i4").tobytes()
    if bits == 8:
        return np.clip(np.round(flat * 128.0 + 128.0), 0, 255).astype(np.uint8).tobytes()
    raise AssertionError(f"unsupported PCM bit depth {bits}")


def _write_wav(
    path: Path,
    samples: np.ndarray,
    *,
    rate=RATE,
    format_tag=3,
    bits=32,
    extensible=False,
) -> None:
    array = np.asarray(samples, dtype=np.float32)
    if array.ndim == 1:
        array = array[:, None]
    channels = array.shape[1]
    bytes_per_sample = (bits + 7) // 8
    block_align = channels * bytes_per_sample
    if extensible:
        fmt = struct.pack(
            "<HHIIHHHHI", 0xFFFE, channels, rate, rate * block_align, block_align, bits,
            22, bits, 3 if channels == 2 else 4,
        ) + struct.pack("<I", format_tag) + bytes.fromhex(
            "00001000800000aa00389b71"
        )
    else:
        fmt = struct.pack(
            "<HHIIHH", format_tag, channels, rate, rate * block_align, block_align, bits
        )
    payload = (
        np.ascontiguousarray(array, dtype="<f4").tobytes()
        if format_tag == 3
        else _encode_pcm(array, bits)
    )
    chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt
    if len(fmt) % 2:
        chunks += b"\x00"
    chunks += b"data" + struct.pack("<I", len(payload)) + payload
    if len(payload) % 2:
        chunks += b"\x00"
    path.write_bytes(
        b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks
    )


def _write_dump(
    dump_dir: Path,
    stems: list[np.ndarray],
    *,
    model="scnet",
    model_sha256="b" * 64,
    ep="cpu",
    overlap_percent=75,
    git_sha="abc1234",
    manifest_extra=None,
) -> None:
    mix = np.sum(np.stack(stems), axis=0, dtype=np.float32)
    dump_dir.mkdir(parents=True, exist_ok=True)
    for index, stem in enumerate(stems):
        np.asarray(stem, dtype="<f4").tofile(dump_dir / f"stem{index}.f32")
    np.asarray(mix, dtype="<f4").tofile(dump_dir / "mix.f32")
    (dump_dir / "rate").write_text(f"{RATE}\n")

    def digest(name):
        return hashlib.sha256((dump_dir / name).read_bytes()).hexdigest()

    manifest = {
        "schema": 1,
        "git_sha": git_sha,
        "source_audio": "fixture.wav",
        "source_sha256": "a" * 64,
        "seconds": len(mix) / RATE,
        "model": model,
        "model_sha256": model_sha256,
        "ep": ep,
        "overlap_percent": overlap_percent,
        "sample_rate": RATE,
        "frames": len(mix),
        "rate_file": "44100",
        "mix_sha256": digest("mix.f32"),
        "stems_sha256": [digest(f"stem{i}.f32") for i in range(len(stems))],
    }
    if manifest_extra:
        manifest.update(manifest_extra)
    (dump_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (dump_dir / "sha256").write_text(f"{manifest['mix_sha256']}  mix.f32\n")


def _stems(frames=1000, seed=7) -> list[np.ndarray]:
    rng = np.random.default_rng(seed)
    return [
        (rng.standard_normal((frames, 2)) * 0.05).astype(np.float32)
        for _ in range(len(NI_ORDER))
    ]


def _write_gt(gt_dir: Path, stems: list[np.ndarray], **kwargs) -> None:
    gt_dir.mkdir(parents=True, exist_ok=True)
    for name, stem in zip(NI_ORDER, stems):
        _write_wav(gt_dir / f"{name}.wav", stem, **kwargs)
    mixture = np.sum(np.stack(stems), axis=0, dtype=np.float32)
    _write_wav(gt_dir / "mixture.wav", mixture, **kwargs)


@pytest.fixture
def fixture(tmp_path):
    stems = _stems()
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, stems)
    _write_gt(gt_dir, stems)
    return dump_dir, gt_dir, stems


@pytest.mark.parametrize(
    ("format_tag", "bits", "atol"),
    [
        (1, 16, 1.0 / 32768.0),
        (1, 24, 1.0 / 8388608.0),
        (1, 32, 1.0 / 2147483648.0),
        (3, 32, 0.0),
    ],
    ids=["pcm16", "pcm24", "pcm32", "float32"],
)
def test_read_wav_stereo_formats(tmp_path, format_tag, bits, atol):
    rng = np.random.default_rng(3)
    samples = (rng.uniform(-0.75, 0.75, size=(257, 2))).astype(np.float32)
    # Make channels clearly distinct so interleaving bugs cannot hide.
    samples[:, 1] = -samples[:, 1]
    path = tmp_path / f"wav-{format_tag}-{bits}.wav"
    _write_wav(path, samples, format_tag=format_tag, bits=bits)
    loaded, rate = ground_truth.read_wav_stereo(path)
    assert rate == RATE
    assert loaded.dtype == np.float32
    assert loaded.shape == samples.shape
    np.testing.assert_allclose(loaded, samples, atol=atol, rtol=0.0)


def test_read_wav_stereo_mono_duplicates(tmp_path):
    mono = np.linspace(-0.5, 0.5, 129, dtype=np.float32)
    path = tmp_path / "mono.wav"
    _write_wav(path, mono, format_tag=1, bits=16)
    loaded, rate = ground_truth.read_wav_stereo(path)
    assert rate == RATE
    assert loaded.shape == (mono.size, 2)
    assert loaded.dtype == np.float32
    np.testing.assert_allclose(loaded[:, 0], loaded[:, 1], atol=0.0)
    np.testing.assert_allclose(loaded[:, 0], mono, atol=1.0 / 32768.0, rtol=0.0)


def test_read_wav_stereo_skips_odd_size_chunk_padding(tmp_path):
    samples = np.linspace(-0.25, 0.25, 64 * 2, dtype=np.float32).reshape(64, 2)
    base = tmp_path / "base.wav"
    _write_wav(base, samples, format_tag=1, bits=16)
    raw = base.read_bytes()
    # Insert an odd-sized LIST chunk (3 bytes + 1 pad) before fmt/data.
    chunk = b"LIST" + struct.pack("<I", 3) + b"abc" + b"\x00"
    patched = bytearray(raw[:12] + chunk + raw[12:])
    struct.pack_into("<I", patched, 4, len(patched) - 8)
    path = tmp_path / "padded.wav"
    path.write_bytes(bytes(patched))
    loaded, rate = ground_truth.read_wav_stereo(path)
    assert rate == RATE
    assert loaded.shape == samples.shape
    np.testing.assert_allclose(loaded, samples, atol=1.0 / 32768.0, rtol=0.0)


def test_read_wav_stereo_rejects_unsupported_and_malformed(tmp_path):
    path = tmp_path / "bad.wav"
    path.write_bytes(b"not a wav file at all")
    with pytest.raises(ValueError, match="read|RIFF|WAVE"):
        ground_truth.read_wav_stereo(path)

    path8 = tmp_path / "8bit.wav"
    _write_wav(path8, np.zeros((8, 2), dtype=np.float32), format_tag=1, bits=8)
    with pytest.raises(ValueError, match="bit|format|PCM"):
        ground_truth.read_wav_stereo(path8)

    path3 = tmp_path / "3ch.wav"
    _write_wav(path3, np.zeros((8, 3), dtype=np.float32))
    with pytest.raises(ValueError, match="channel"):
        ground_truth.read_wav_stereo(path3)

    truncated = tmp_path / "truncated.wav"
    _write_wav(truncated, np.zeros((8, 2), dtype=np.float32))
    truncated.write_bytes(truncated.read_bytes()[:-3])
    with pytest.raises(ValueError):
        ground_truth.read_wav_stereo(truncated)

    with pytest.raises(ValueError, match="read"):
        ground_truth.read_wav_stereo(tmp_path / "missing.wav")


def test_wav_fixture_declares_exact_riff_length(tmp_path):
    path = tmp_path / "exact.wav"
    _write_wav(path, np.zeros((8, 2), dtype=np.float32))
    raw = path.read_bytes()
    assert struct.unpack_from("<I", raw, 4)[0] == len(raw) - 8


@pytest.mark.parametrize(
    ("format_tag", "bits", "atol"),
    [
        (1, 16, 1.0 / 32768.0),
        (1, 24, 1.0 / 8388608.0),
        (3, 32, 0.0),
    ],
    ids=["pcm16", "pcm24", "float32"],
)
def test_read_wav_stereo_extensible_formats(tmp_path, format_tag, bits, atol):
    rng = np.random.default_rng(4)
    samples = rng.uniform(-0.75, 0.75, size=(129, 2)).astype(np.float32)
    samples[:, 1] = -samples[:, 1]
    path = tmp_path / f"extensible-{format_tag}-{bits}.wav"
    _write_wav(
        path,
        samples,
        format_tag=format_tag,
        bits=bits,
        extensible=True,
    )
    loaded, rate = ground_truth.read_wav_stereo(path)
    assert rate == RATE
    assert loaded.shape == samples.shape
    np.testing.assert_allclose(loaded, samples, atol=atol, rtol=0.0)


def test_read_wav_stereo_extensible_mono_duplicates(tmp_path):
    mono = np.linspace(-0.5, 0.5, 65, dtype=np.float32)
    path = tmp_path / "extensible-mono.wav"
    _write_wav(
        path,
        mono,
        format_tag=1,
        bits=16,
        extensible=True,
    )
    loaded, rate = ground_truth.read_wav_stereo(path)
    assert rate == RATE
    assert loaded.shape == (mono.size, 2)
    np.testing.assert_allclose(loaded[:, 0], mono, atol=1.0 / 32768.0, rtol=0.0)
    np.testing.assert_allclose(loaded[:, 1], loaded[:, 0], atol=0.0)


def test_read_wav_stereo_bounds_chunks_by_declared_riff_length(tmp_path):
    samples = np.linspace(-0.25, 0.25, 64 * 2, dtype=np.float32).reshape(64, 2)
    base = tmp_path / "base.wav"
    _write_wav(base, samples, format_tag=1, bits=16)
    raw = base.read_bytes()

    # Trailing bytes past the declared RIFF end must not be parsed as chunks.
    trailing = tmp_path / "trailing.wav"
    trailing.write_bytes(raw + b"JUNK" + struct.pack("<I", 100) + b"x")
    loaded, rate = ground_truth.read_wav_stereo(trailing)
    assert rate == RATE
    assert loaded.shape == samples.shape

    # A chunk that extends past the declared RIFF end is rejected even when
    # the enclosing file has more bytes.
    data_pos = raw.find(b"data")
    size = struct.unpack_from("<I", raw, data_pos + 4)[0]
    oversized = bytearray(raw)
    struct.pack_into("<I", oversized, data_pos + 4, size + 8)
    bad = tmp_path / "oversized.wav"
    bad.write_bytes(bytes(oversized) + b"\0" * 8)
    with pytest.raises(ValueError, match="truncated|RIFF"):
        ground_truth.read_wav_stereo(bad)


def test_identity_dump_matches_ground_truth_at_cap(fixture):
    dump_dir, gt_dir, _ = fixture
    result = ground_truth.compare_dump_to_ground_truth(
        dump_dir, gt_dir, head_seconds=0.01, track="Track A"
    )
    assert result["experiment"] == "E02.2"
    assert result["dump"] == str(dump_dir)
    manifest_sha = hashlib.sha256((dump_dir / "manifest.json").read_bytes()).hexdigest()
    assert result["dump_manifest_sha256"] == manifest_sha
    assert result["track"] == "Track A"
    assert result["model"] == "scnet"
    assert result["model_sha256"] == "b" * 64
    assert result["ep"] == "cpu"
    assert result["overlap_percent"] == 75
    assert result["git_sha"] == "abc1234"
    assert result["rate"] == RATE
    assert result["frames"] == 1000
    assert result["seconds"] == pytest.approx(1000 / RATE)
    assert result["head_seconds"] == 0.01
    assert set(result["stems"]) == set(NI_ORDER)
    for name in NI_ORDER:
        metrics = result["stems"][name]
        assert set(metrics) == {
            "sdr_db",
            "si_snr_db",
            "head_sdr_db",
            "head_si_snr_db",
            "tail_sdr_db",
            "tail_si_snr_db",
        }
        for value in metrics.values():
            assert value == pytest.approx(120.0)
    json.dumps(result, allow_nan=False)


def test_comparator_uses_manifest_snapshot_from_verified_load(tmp_path, monkeypatch):
    stems = _stems()
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(
        dump_dir,
        stems,
        manifest_extra={"track": "Original Track", "overlap_percent": 75},
    )
    _write_gt(gt_dir, stems)
    expected_manifest_sha = hashlib.sha256(
        (dump_dir / "manifest.json").read_bytes()
    ).hexdigest()
    real_load = sweep.load_dump_with_manifest

    def load_then_mutate(dump):
        result = real_load(dump)
        manifest_path = dump / "manifest.json"
        manifest = json.loads(manifest_path.read_text())
        manifest["track"] = "Mutated Track"
        manifest["overlap_percent"] = 5
        manifest_path.write_text(json.dumps(manifest))
        return result

    monkeypatch.setattr(ground_truth, "load_dump_with_manifest", load_then_mutate)
    result = ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)
    assert result["track"] == "Original Track"
    assert result["overlap_percent"] == 75
    assert result["dump_manifest_sha256"] == expected_manifest_sha


def test_null_overlap_manifest_is_preserved(tmp_path):
    stems = _stems()
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, stems, manifest_extra={"overlap_percent": None})
    _write_gt(gt_dir, stems)
    result = ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)
    assert result["overlap_percent"] is None
    assert result["stems"]["drums"]["sdr_db"] == pytest.approx(120.0)
    json.dumps(result, allow_nan=False)


def test_ground_truth_longer_than_dump_is_truncated_from_start(tmp_path):
    stems = _stems(frames=1000)
    extra_frames = 300
    rng = np.random.default_rng(55)
    gt_stems = [
        np.concatenate(
            [
                stem,
                (rng.standard_normal((extra_frames, 2)) * 0.2).astype(np.float32),
            ],
            axis=0,
        )
        for stem in stems
    ]
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, stems)
    _write_gt(gt_dir, gt_stems)
    result = ground_truth.compare_dump_to_ground_truth(
        dump_dir, gt_dir, head_seconds=0.01
    )
    assert result["frames"] == 1000
    assert result["gt_frames"] == 1300
    for name in NI_ORDER:
        metrics = result["stems"][name]
        # Only the first 1000 GT frames are evaluated, all identical.
        for key in (
            "sdr_db",
            "si_snr_db",
            "head_sdr_db",
            "head_si_snr_db",
            "tail_sdr_db",
            "tail_si_snr_db",
        ):
            assert metrics[key] == pytest.approx(120.0)
    json.dumps(result, allow_nan=False)


def test_ground_truth_longer_with_mismatched_lengths_raises(tmp_path):
    stems = _stems(frames=1000)
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, stems)
    _write_gt(gt_dir, stems)
    longer = np.concatenate(
        [stems[0], np.zeros((10, 2), dtype=np.float32)], axis=0
    )
    _write_wav(gt_dir / "drums.wav", longer)
    with pytest.raises(ValueError, match="ground-truth stem frame count"):
        ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)


def test_ground_truth_shorter_than_dump_raises(tmp_path):
    stems = _stems(frames=1000)
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, stems)
    _write_gt(gt_dir, [stem[:-1] for stem in stems])
    with pytest.raises(ValueError, match="frame count mismatch"):
        ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)


def test_shifted_or_noisy_candidate_scores_below_cap(tmp_path):
    stems = _stems()
    rng = np.random.default_rng(99)
    noisy = [
        (stem + rng.standard_normal(stem.shape).astype(np.float32) * 0.01).astype(np.float32)
        for stem in stems
    ]
    shifted = [np.roll(stem, 5, axis=0) for stem in stems]
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, noisy)
    _write_gt(gt_dir, stems)
    result = ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)
    for name in NI_ORDER:
        metrics = result["stems"][name]
        assert metrics["sdr_db"] is not None
        assert math.isfinite(metrics["sdr_db"])
        assert metrics["sdr_db"] < 120.0
        assert metrics["si_snr_db"] < 120.0

    _write_dump(dump_dir, shifted)
    shifted_result = ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)
    for name in NI_ORDER:
        assert shifted_result["stems"][name]["sdr_db"] < 120.0
    json.dumps(shifted_result, allow_nan=False)


def test_head_and_tail_windows_use_exact_first_and_last_frames(tmp_path):
    frames = 1000
    stems = _stems(frames=frames)
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_gt(gt_dir, stems)
    head_seconds = 0.01
    window = int(head_seconds * RATE)
    assert 0 < window < frames // 2

    # Perturbing only the last frame of the head window must lower the head score
    # while leaving the tail (last `window` frames) untouched.
    head_candidate = [stem.copy() for stem in stems]
    head_candidate[0][window - 1] += 1.0
    _write_dump(dump_dir, head_candidate)
    result = ground_truth.compare_dump_to_ground_truth(
        dump_dir, gt_dir, head_seconds=head_seconds
    )
    drums = result["stems"]["drums"]
    assert drums["head_sdr_db"] < 120.0
    assert drums["tail_sdr_db"] == pytest.approx(120.0)
    assert drums["sdr_db"] < 120.0

    # Perturbing only the first frame of the tail window lowers the tail score
    # while leaving the head untouched.
    tail_candidate = [stem.copy() for stem in stems]
    tail_candidate[0][frames - window] += 1.0
    _write_dump(dump_dir, tail_candidate)
    result = ground_truth.compare_dump_to_ground_truth(
        dump_dir, gt_dir, head_seconds=head_seconds
    )
    drums = result["stems"]["drums"]
    assert drums["head_sdr_db"] == pytest.approx(120.0)
    assert drums["tail_sdr_db"] < 120.0

    # A frame just outside the head window does not affect the head score.
    outside_candidate = [stem.copy() for stem in stems]
    outside_candidate[0][window] += 1.0
    _write_dump(dump_dir, outside_candidate)
    result = ground_truth.compare_dump_to_ground_truth(
        dump_dir, gt_dir, head_seconds=head_seconds
    )
    drums = result["stems"]["drums"]
    assert drums["head_sdr_db"] == pytest.approx(120.0)
    assert drums["sdr_db"] < 120.0

    # head_seconds longer than the track clamps to the whole track.
    _write_dump(dump_dir, stems)
    result = ground_truth.compare_dump_to_ground_truth(
        dump_dir, gt_dir, head_seconds=11.0
    )
    drums = result["stems"]["drums"]
    assert drums["head_sdr_db"] == pytest.approx(120.0)
    assert drums["tail_sdr_db"] == pytest.approx(120.0)


def test_silent_ground_truth_stem_yields_null(tmp_path):
    stems = _stems()
    gt_stems = [stem.copy() for stem in stems]
    gt_stems[-1][:] = 0.0  # vocals silent
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, stems)
    _write_gt(gt_dir, gt_stems)
    result = ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)
    for key in (
        "sdr_db",
        "si_snr_db",
        "head_sdr_db",
        "head_si_snr_db",
        "tail_sdr_db",
        "tail_si_snr_db",
    ):
        assert result["stems"]["vocals"][key] is None
    assert result["stems"]["drums"]["sdr_db"] == pytest.approx(120.0)
    json.dumps(result, allow_nan=False)


def test_mismatched_frames_rate_or_missing_stem_raises(tmp_path):
    stems = _stems()
    dump_dir = tmp_path / "dump"
    gt_dir = tmp_path / "gt"
    _write_dump(dump_dir, stems)
    _write_gt(gt_dir, stems)

    _write_wav(gt_dir / "drums.wav", stems[0][:-1])
    with pytest.raises(ValueError, match="frame"):
        ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)

    _write_gt(gt_dir, stems)
    _write_wav(gt_dir / "bass.wav", stems[1], rate=48000)
    with pytest.raises(ValueError, match="rate"):
        ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)

    _write_gt(gt_dir, stems)
    (gt_dir / "vocals.wav").unlink()
    with pytest.raises(ValueError, match="vocals"):
        ground_truth.compare_dump_to_ground_truth(dump_dir, gt_dir)


@pytest.mark.parametrize("head_seconds", [0.0, -1.0, math.nan, math.inf, 1e-9])
def test_invalid_head_seconds_raises(fixture, head_seconds):
    dump_dir, gt_dir, _ = fixture
    with pytest.raises(ValueError, match="head_seconds"):
        ground_truth.compare_dump_to_ground_truth(
            dump_dir, gt_dir, head_seconds=head_seconds
        )


def test_cli_stdout_out_and_jsonl(fixture, tmp_path):
    dump_dir, gt_dir, _ = fixture
    base = [
        sys.executable,
        "-m",
        "stem_analysis.ground_truth",
        "--dump",
        str(dump_dir),
        "--gt-dir",
        str(gt_dir),
        "--head-seconds",
        "0.01",
        "--track",
        "Track A",
    ]
    stdout_run = subprocess.run(
        base, cwd=PROJECT_ROOT, capture_output=True, text=True, check=True
    )
    assert stdout_run.stderr == ""
    from_stdout = json.loads(stdout_run.stdout)
    assert from_stdout["track"] == "Track A"
    assert from_stdout["stems"]["drums"]["sdr_db"] == pytest.approx(120.0)

    out = tmp_path / "nested" / "result.json"
    out_result = subprocess.run(
        [*base, "--out", str(out)], cwd=PROJECT_ROOT, capture_output=True, text=True, check=True
    )
    assert out_result.stdout == ""
    assert json.loads(out.read_text()) == from_stdout
    # Atomic replacement overwrites an existing file.
    out.write_text("stale")
    subprocess.run(
        [*base, "--out", str(out)], cwd=PROJECT_ROOT, capture_output=True, text=True, check=True
    )
    assert json.loads(out.read_text()) == from_stdout

    jsonl = tmp_path / "rows.jsonl"
    for _ in range(2):
        subprocess.run(
            [*base, "--jsonl", str(jsonl)],
            cwd=PROJECT_ROOT,
            capture_output=True,
            text=True,
            check=True,
        )
    rows = [json.loads(line) for line in jsonl.read_text().splitlines()]
    assert len(rows) == 2
    assert rows[0] == from_stdout
    assert rows[1] == from_stdout


def test_cli_errors_exit_2_without_traceback_and_preserve_outputs(fixture, tmp_path):
    dump_dir, gt_dir, stems = fixture
    out = tmp_path / "out.json"
    original = b'{"previous": true}\n'
    out.write_bytes(original)
    (gt_dir / "bass.wav").unlink()
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--out",
            str(out),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "bass" in result.stderr
    assert "Traceback" not in result.stderr
    assert out.read_bytes() == original

    jsonl = tmp_path / "rows.jsonl"
    jsonl.write_bytes(b'{"keep": true}\n')
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--jsonl",
            str(jsonl),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "Traceback" not in result.stderr
    assert jsonl.read_bytes() == b'{"keep": true}\n'

    # Bad head-seconds is rejected by argparse with exit 2.
    for bad in ("0", "-1", "nan"):
        result = subprocess.run(
            [
                sys.executable,
                "-m",
                "stem_analysis.ground_truth",
                "--dump",
                str(dump_dir),
                "--gt-dir",
                str(gt_dir),
                "--head-seconds",
                bad,
            ],
            cwd=PROJECT_ROOT,
            capture_output=True,
            text=True,
        )
        assert result.returncode == 2
        assert "Traceback" not in result.stderr

    # Mutually exclusive output destinations.
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--out",
            str(out),
            "--jsonl",
            str(jsonl),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "not allowed with" in result.stderr or "one of the arguments" in result.stderr


@pytest.mark.parametrize(
    "target",
    ["dump_manifest", "dump_stem", "dump_sha256", "gt_wav", "gt_mixture"],
)
def test_cli_refuses_to_overwrite_dump_or_ground_truth(fixture, target):
    dump_dir, gt_dir, _ = fixture
    if target == "dump_manifest":
        protected = dump_dir / "manifest.json"
        flag = "--out"
    elif target == "dump_stem":
        protected = dump_dir / "stem0.f32"
        flag = "--out"
    elif target == "dump_sha256":
        protected = dump_dir / "sha256"
        flag = "--out"
    elif target == "gt_mixture":
        protected = gt_dir / "mixture.wav"
        flag = "--out"
    else:
        protected = gt_dir / "drums.wav"
        flag = "--out"
    before = protected.read_bytes()
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--head-seconds",
            "0.01",
            flag,
            str(protected),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "overwrite" in result.stderr
    assert "Traceback" not in result.stderr
    assert protected.read_bytes() == before


def test_cli_refuses_jsonl_overwrite_of_ground_truth(fixture):
    dump_dir, gt_dir, _ = fixture
    protected = gt_dir / "bass.wav"
    before = protected.read_bytes()
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--jsonl",
            str(protected),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "overwrite" in result.stderr
    assert "Traceback" not in result.stderr
    assert protected.read_bytes() == before


@pytest.mark.parametrize(
    ("flag", "source"),
    [
        ("--out", "dump_stem"),
        ("--out", "dump_sha256"),
        ("--jsonl", "gt_wav"),
        ("--jsonl", "gt_mixture"),
    ],
)
def test_cli_refuses_hardlink_overwrite_of_protected_input(fixture, tmp_path, flag, source):
    dump_dir, gt_dir, _ = fixture
    protected = (
        dump_dir / "stem0.f32"
        if source == "dump_stem"
        else dump_dir / "sha256"
        if source == "dump_sha256"
        else gt_dir / "drums.wav"
        if source == "gt_wav"
        else gt_dir / "mixture.wav"
    )
    linked = tmp_path / "linked-output"
    os.link(protected, linked)
    before = protected.read_bytes()
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--head-seconds",
            "0.01",
            flag,
            str(linked),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "overwrite" in result.stderr
    assert "Traceback" not in result.stderr
    assert protected.read_bytes() == before
    assert linked.read_bytes() == before


def test_cli_jsonl_append_preserves_separator_when_no_trailing_newline(fixture, tmp_path):
    dump_dir, gt_dir, _ = fixture
    jsonl = tmp_path / "rows.jsonl"
    jsonl.write_text('{"existing": true}', encoding="utf-8")
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--head-seconds",
            "0.01",
            "--jsonl",
            str(jsonl),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 0, result.stderr
    lines = jsonl.read_text(encoding="utf-8").splitlines()
    assert len(lines) == 2
    assert json.loads(lines[0]) == {"existing": True}
    assert json.loads(lines[1])["stems"]["drums"]["sdr_db"] == pytest.approx(120.0)


@pytest.mark.parametrize("track", ["", "   "])
def test_cli_rejects_empty_track(fixture, track):
    dump_dir, gt_dir, _ = fixture
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth",
            "--dump",
            str(dump_dir),
            "--gt-dir",
            str(gt_dir),
            "--head-seconds",
            "0.01",
            "--track",
            track,
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "Traceback" not in result.stderr
    assert "track" in result.stderr
