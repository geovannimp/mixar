import hashlib
import json
import math
import subprocess
import sys
from pathlib import Path

import numpy as np
import pytest

from stem_analysis import overlap_compare

RATE = 44100
PROJECT_ROOT = Path(__file__).resolve().parents[1]


def _write_dump(
    dump_dir: Path,
    stems: list[np.ndarray],
    *,
    overlap_percent: int = 75,
    model: str = "scnet_int8_v1",
    model_sha256: str = "b" * 64,
    ep: str = "cpu",
    mix: np.ndarray | None = None,
) -> None:
    if mix is None:
        mix = np.sum(stems, axis=0, dtype=np.float32)
    dump_dir.mkdir(parents=True, exist_ok=True)
    for index, stem in enumerate(stems):
        stem.astype("<f4", copy=False).tofile(dump_dir / f"stem{index}.f32")
    mix.astype("<f4", copy=False).tofile(dump_dir / "mix.f32")
    (dump_dir / "rate").write_text("44100\n")

    def digest(name):
        return hashlib.sha256((dump_dir / name).read_bytes()).hexdigest()

    manifest = {
        "schema": 1,
        "git_sha": "abc1234",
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
    (dump_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


def _fixture_stems(frames: int = 4000, seed: int = 11) -> list[np.ndarray]:
    rng = np.random.default_rng(seed)
    stems = []
    for index in range(4):
        mono = (rng.standard_normal(frames) * 0.05 + 0.1 * index).astype(np.float32)
        stems.append(np.stack([mono, mono * 0.9], axis=1).astype(np.float32))
    return stems


def _run_cli(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, "-m", "stem_analysis.overlap_compare", *args],
        check=False,
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )


def test_identical_dumps_cap_sdr_and_have_zero_boundary_delta(tmp_path):
    stems = _fixture_stems()
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, stems, overlap_percent=75)
    _write_dump(candidate, stems, overlap_percent=75)

    result = overlap_compare.compare_dumps(reference, candidate, head_seconds=0.05)
    # The report must serialize without NaN/Infinity.
    json.dumps(result, allow_nan=False)

    assert result["frames"] == len(stems[0])
    assert result["overlap_percent"] == 75
    assert result["model"] == "scnet_int8_v1"
    assert result["ep"] == "cpu"
    assert result["reference_manifest_sha256"] == hashlib.sha256(
        (reference / "manifest.json").read_bytes()
    ).hexdigest()
    assert result["candidate_manifest_sha256"] == hashlib.sha256(
        (candidate / "manifest.json").read_bytes()
    ).hexdigest()
    for name in ("drums", "bass", "other", "vocals"):
        stem = result["stems"][name]
        assert stem["sdr_db"] == 120.0
        assert stem["si_snr_db"] == 120.0
        assert stem["head_sdr_db"] == 120.0
        assert stem["tail_sdr_db"] == 120.0
        assert stem["boundary_max_delta"] == {"candidate": 0.0, "reference": 0.0}


def test_shifted_candidate_yields_finite_sdr_below_cap(tmp_path):
    reference_stems = _fixture_stems(seed=11)
    candidate_stems = []
    rng = np.random.default_rng(99)
    for stem in reference_stems:
        shifted = np.roll(stem, 17, axis=0) * 0.9
        noise = rng.standard_normal(stem.shape).astype(np.float32) * 0.002
        candidate_stems.append((shifted + noise).astype(np.float32))
    mix = np.sum(reference_stems, axis=0, dtype=np.float32)
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, reference_stems, overlap_percent=75, mix=mix)
    _write_dump(candidate, candidate_stems, overlap_percent=50, mix=mix)

    result = overlap_compare.compare_dumps(
        reference, candidate, head_seconds=0.05, chunk_frames=1000
    )
    assert result["overlap_percent"] == 50
    for stem in result["stems"].values():
        for key in ("sdr_db", "si_snr_db", "head_sdr_db", "tail_sdr_db"):
            assert stem[key] is not None
            assert math.isfinite(stem[key])
            assert stem[key] < 120.0


def test_boundary_delta_measures_same_windows_in_candidate_and_reference(tmp_path):
    frames = 1000
    reference_stems = [np.zeros((frames, 2), dtype=np.float32) for _ in range(4)]
    candidate_stems = [np.zeros((frames, 2), dtype=np.float32) for _ in range(4)]
    # Candidate stride with chunk_frames=1000 and overlap=50 is 500.
    # Put a spike in the candidate at 500+16 and in the reference at 500-16;
    # both are inside the +-32 window. A spike outside the window is ignored.
    candidate_stems[0][500 + 16, 0] = 0.5
    candidate_stems[0][500 + 40, 0] = 0.75
    candidate_stems[0][990, 0] = 1.0
    reference_stems[0][500 - 16, 1] = 0.25
    reference_stems[0][900, 0] = 0.75  # outside the candidate boundary window
    mix = np.zeros((frames, 2), dtype=np.float32)
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, reference_stems, overlap_percent=75, mix=mix)
    _write_dump(candidate, candidate_stems, overlap_percent=50, mix=mix)

    result = overlap_compare.compare_dumps(
        reference, candidate, head_seconds=0.001, chunk_frames=1000
    )
    boundary = result["stems"]["drums"]["boundary_max_delta"]
    assert boundary["candidate"] == pytest.approx(0.5)
    assert boundary["reference"] == pytest.approx(0.25)
    assert result["stems"]["bass"]["boundary_max_delta"] == {
        "candidate": 0.0,
        "reference": 0.0,
    }
    # Boundary 990 has a window ending past the track, so it is skipped even
    # though the candidate has a large spike there.
    skipped = overlap_compare.compare_dumps(
        reference, candidate, head_seconds=0.001, chunk_frames=1980
    )
    assert skipped["stems"]["drums"]["boundary_max_delta"] == {
        "candidate": 0.0,
        "reference": 0.0,
    }


def test_silent_stem_serializes_as_null(tmp_path):
    stems = _fixture_stems()
    stems[3] = np.zeros_like(stems[3])
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, stems)
    _write_dump(candidate, stems)
    result = overlap_compare.compare_dumps(
        reference, candidate, head_seconds=0.05, chunk_frames=1000
    )
    json.dumps(result, allow_nan=False)
    vocals = result["stems"]["vocals"]
    assert vocals["sdr_db"] is None
    assert vocals["si_snr_db"] is None
    assert vocals["head_sdr_db"] is None
    assert vocals["tail_sdr_db"] is None


def test_mismatched_frame_count_exits_two_without_traceback(tmp_path):
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, _fixture_stems(4000))
    _write_dump(candidate, _fixture_stems(4001))
    out = tmp_path / "out.json"
    out.write_bytes(b"sentinel report\n")
    result = _run_cli("--reference", str(reference), "--candidate", str(candidate), "--out", str(out))
    assert result.returncode == 2
    assert "frame" in result.stderr.lower()
    assert "Traceback" not in result.stderr
    assert out.read_bytes() == b"sentinel report\n"


def test_cli_prints_json_to_stdout_and_writes_out_file(tmp_path):
    stems = _fixture_stems()
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, stems)
    _write_dump(candidate, stems)
    out = tmp_path / "nested" / "out.json"
    args = [
        "--reference",
        str(reference),
        "--candidate",
        str(candidate),
        "--head-seconds",
        "0.05",
        "--chunk-frames",
        "1000",
    ]
    stdout_run = _run_cli(*args)
    assert stdout_run.returncode == 0, stdout_run.stderr
    parsed = json.loads(stdout_run.stdout)
    assert parsed["stems"]["drums"]["sdr_db"] == 120.0

    out_run = _run_cli(*args, "--out", str(out))
    assert out_run.returncode == 0, out_run.stderr
    assert out_run.stdout == ""
    assert json.loads(out.read_text())["stems"]["drums"]["sdr_db"] == 120.0


def test_load_error_exits_two_without_traceback(tmp_path):
    reference = tmp_path / "reference"
    _write_dump(reference, _fixture_stems())
    candidate = tmp_path / "missing"
    result = _run_cli("--reference", str(reference), "--candidate", str(candidate))
    assert result.returncode == 2
    assert "Traceback" not in result.stderr


def test_equal_length_dumps_with_different_mixture_are_rejected(tmp_path):
    reference_stems = _fixture_stems(frames=1000, seed=7)
    candidate_stems = [stem * 0.5 for stem in reference_stems]
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, reference_stems, overlap_percent=75)
    _write_dump(candidate, candidate_stems, overlap_percent=75)

    with pytest.raises(ValueError, match="mix_sha256"):
        overlap_compare.compare_dumps(
            reference, candidate, head_seconds=0.001, chunk_frames=1000
        )
    result = _run_cli(
        "--reference",
        str(reference),
        "--candidate",
        str(candidate),
        "--head-seconds",
        "0.001",
        "--chunk-frames",
        "1000",
    )
    assert result.returncode == 2
    assert "mix_sha256" in result.stderr
    assert "Traceback" not in result.stderr


def test_different_model_or_checkpoint_is_rejected(tmp_path):
    stems = _fixture_stems(frames=1000, seed=7)
    mix = np.sum(stems, axis=0, dtype=np.float32)
    reference = tmp_path / "reference"
    _write_dump(reference, stems, model="scnet_int8_v1", mix=mix)
    for label, kwargs in (
        ("model", {"model": "other_model"}),
        ("model_sha256", {"model_sha256": "c" * 64}),
    ):
        candidate = tmp_path / f"candidate-{label}"
        _write_dump(candidate, stems, mix=mix, **kwargs)
        with pytest.raises(ValueError, match=label):
            overlap_compare.compare_dumps(
                reference, candidate, head_seconds=0.001, chunk_frames=1000
            )


def test_padded_25_percent_boundary_uses_shifted_position(tmp_path):
    # chunk_frames=1000, overlap=25 -> stride=750, border=250.
    # frames=2000 > 2*border, so interior boundaries are offset-border:
    # 500 and 1250 (not the old multiples 750 and 1500).
    frames = 2000
    mix = np.zeros((frames, 2), dtype=np.float32)
    reference_stems = [np.zeros((frames, 2), dtype=np.float32) for _ in range(4)]
    candidate_stems = [np.zeros((frames, 2), dtype=np.float32) for _ in range(4)]
    candidate_stems[0][500, 0] = 0.5
    reference_stems[0][500 - 16, 1] = 0.25
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, reference_stems, overlap_percent=25, mix=mix)
    _write_dump(candidate, candidate_stems, overlap_percent=25, mix=mix)

    result = overlap_compare.compare_dumps(
        reference, candidate, head_seconds=0.001, chunk_frames=1000
    )
    boundary = result["stems"]["drums"]["boundary_max_delta"]
    assert boundary["candidate"] == pytest.approx(0.5)
    assert boundary["reference"] == pytest.approx(0.25)


def test_non_finite_boundary_sample_yields_null(tmp_path):
    frames = 1000
    mix = np.zeros((frames, 2), dtype=np.float32)
    reference_stems = [np.zeros((frames, 2), dtype=np.float32) for _ in range(4)]
    candidate_stems = [np.zeros((frames, 2), dtype=np.float32) for _ in range(4)]
    candidate_stems[0][500, 0] = np.nan
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, reference_stems, overlap_percent=50, mix=mix)
    _write_dump(candidate, candidate_stems, overlap_percent=50, mix=mix)

    result = overlap_compare.compare_dumps(
        reference, candidate, head_seconds=0.001, chunk_frames=1000
    )
    json.dumps(result, allow_nan=False)
    boundary = result["stems"]["drums"]["boundary_max_delta"]
    assert boundary["candidate"] is None
    assert boundary["reference"] == 0.0


def test_huge_head_seconds_clamps_and_distinguishes_head_tail_overall(tmp_path):
    frames = 4410  # 0.1 s at 44.1 kHz
    reference_stems = _fixture_stems(frames=frames, seed=21)
    candidate_stems = [stem.copy() for stem in reference_stems]
    rng = np.random.default_rng(5)
    candidate_stems[0][:500] += (rng.standard_normal((500, 2)) * 0.05).astype(
        np.float32
    )
    mix = np.sum(reference_stems, axis=0, dtype=np.float32)
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, reference_stems, overlap_percent=75, mix=mix)
    _write_dump(candidate, candidate_stems, overlap_percent=75, mix=mix)

    args = [
        "--reference",
        str(reference),
        "--candidate",
        str(candidate),
        "--chunk-frames",
        "1000",
    ]
    huge = _run_cli(*args, "--head-seconds", "1e308")
    assert huge.returncode == 0, huge.stderr
    assert "Traceback" not in huge.stderr
    clamped = json.loads(huge.stdout)
    drums = clamped["stems"]["drums"]
    assert drums["head_sdr_db"] == pytest.approx(drums["sdr_db"])
    assert drums["tail_sdr_db"] == pytest.approx(drums["sdr_db"])

    small = overlap_compare.compare_dumps(
        reference, candidate, head_seconds=0.02, chunk_frames=1000
    )
    drums = small["stems"]["drums"]
    assert drums["head_sdr_db"] < drums["sdr_db"] < drums["tail_sdr_db"]
    assert drums["tail_sdr_db"] == pytest.approx(120.0)


def test_out_rejects_dump_inputs_and_allows_report_replacement(tmp_path, capsys):
    stems = _fixture_stems(frames=1000, seed=5)
    mix = np.sum(stems, axis=0, dtype=np.float32)
    reference = tmp_path / "reference"
    candidate = tmp_path / "candidate"
    _write_dump(reference, stems, overlap_percent=75, mix=mix)
    _write_dump(candidate, stems, overlap_percent=75, mix=mix)
    base_args = [
        "--reference",
        str(reference),
        "--candidate",
        str(candidate),
        "--head-seconds",
        "0.001",
        "--chunk-frames",
        "1000",
    ]
    for dump in (reference, candidate):
        for name in overlap_compare.DUMP_INPUT_FILES:
            original = (dump / name).read_bytes()
            rc = overlap_compare.main([*base_args, "--out", str(dump / name)])
            assert rc == 2
            assert "--out" in capsys.readouterr().err
            assert (dump / name).read_bytes() == original

    tricky = candidate / "nested" / ".." / "mix.f32"
    rc = overlap_compare.main([*base_args, "--out", str(tricky)])
    assert rc == 2
    assert "--out" in capsys.readouterr().err

    report = tmp_path / "report.json"
    report.write_text("old report\n")
    out_run = _run_cli(*base_args, "--out", str(report))
    assert out_run.returncode == 0, out_run.stderr
    parsed = json.loads(report.read_text())
    assert parsed["frames"] == 1000
    assert parsed["stems"]["drums"]["sdr_db"] == pytest.approx(120.0)
