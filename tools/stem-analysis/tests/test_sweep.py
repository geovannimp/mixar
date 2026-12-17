import hashlib
import json
import math
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import numpy as np
import pytest

from stem_analysis import sweep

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
    return _write_pcm_dump(dump_dir, stems)


def _write_pcm_dump(dump_dir: Path, stems: list[np.ndarray]) -> np.ndarray:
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
        "model": "fixture-model",
        "model_sha256": "b" * 64,
        "ep": "cpu",
        "overlap_percent": 75,
        "sample_rate": RATE,
        "frames": len(mix),
        "rate_file": "44100",
        "mix_sha256": digest("mix.f32"),
        "stems_sha256": [digest(f"stem{i}.f32") for i in range(len(stems))],
    }
    (dump_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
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


@pytest.fixture
def impulse_dump(tmp_path):
    # This impulse lands at the center of the middle FFT window, at unit weight.
    drums = np.zeros((8, 2), dtype=np.float32)
    drums[4] = 1.0
    silence = np.zeros_like(drums)
    dump_dir = tmp_path / "dump"
    _write_pcm_dump(dump_dir, [drums, 4 * drums, silence, silence])
    return dump_dir


def _small_sweep_args(dump_dir, out, *extra):
    return ["--dump", str(dump_dir), "--out", str(out), "--fft", "8", "--hop", "4", *extra]


def test_sweep_shared_stores_exponent_one_mask_ratios(impulse_dump, tmp_path, monkeypatch):
    payloads = []
    encode = sweep._encode_masks

    def capture_raw_payload(*args):
        result = encode(*args)
        payloads.append(result[1])
        return result

    monkeypatch.setattr(sweep, "_encode_masks", capture_raw_payload)
    args = _small_sweep_args(
        impulse_dump, tmp_path / "out.jsonl", "--mask-mode", "shared", "--exponent", "1"
    )
    assert sweep.main(args) == 0
    (payload,) = payloads
    stored = np.frombuffer(payload, dtype=np.float32).reshape(4, 5, 3, 1)
    np.testing.assert_allclose(stored[:2, 1, 1, 0], [0.2, 0.8], atol=1e-6, rtol=0)


@pytest.mark.parametrize(
    ("name", "contents", "message"),
    [
        ("stem3.f32", bytes(56), r"stem3\.f32.*frames"),
        ("rate", b"48000\n", "44100"),
        ("rate", None, "rate"),
        ("mix.f32", bytes(65), "interleaved stereo float32"),
    ],
    ids=["mismatched-stem", "wrong-rate", "missing-rate", "trailing-byte"],
)
def test_load_dump_rejects_unaligned_inputs(impulse_dump, name, contents, message):
    path = impulse_dump / name
    if contents is None:
        path.unlink()
    else:
        path.write_bytes(contents)
    with pytest.raises(ValueError, match=message):
        sweep.load_dump(impulse_dump)


@pytest.mark.parametrize("name", ["mix.f32", "stem3.f32"])
def test_load_dump_rejects_stale_hashes(impulse_dump, name):
    path = impulse_dump / name
    data = path.read_bytes()
    path.write_bytes(data[:-1] + bytes([data[-1] ^ 1]))
    with pytest.raises(ValueError, match=rf"{name[:-4]}\.f32.*SHA-256"):
        sweep.load_dump(impulse_dump)


@pytest.mark.parametrize(("field", "value"), [("schema", 2), ("sample_rate", 48000), ("frames", 1)])
def test_load_dump_rejects_mismatched_manifest_header(impulse_dump, field, value):
    path = impulse_dump / "manifest.json"
    manifest = json.loads(path.read_text())
    manifest[field] = value
    path.write_text(json.dumps(manifest))
    with pytest.raises(ValueError, match=field):
        sweep.load_dump(impulse_dump)


def test_sweep_decode_rtf_includes_decompression_and_reconstruction(
    impulse_dump, tmp_path, monkeypatch
):
    now = 0.0
    decompress = sweep.decompress
    reconstruct = sweep.reconstruct
    stft = sweep.stft

    def timed_stft(*args):
        nonlocal now
        spectrum = stft(*args)
        now += 0.0005
        return spectrum

    def timed_decompress(*args):
        nonlocal now
        mask_payload = decompress(*args)
        now += 0.001
        return mask_payload

    def timed_reconstruct(*args):
        nonlocal now
        estimates = reconstruct(*args)
        now += 0.002
        return estimates

    monkeypatch.setattr(sweep, "time", SimpleNamespace(perf_counter=lambda: now))
    monkeypatch.setattr(sweep, "stft", timed_stft)
    monkeypatch.setattr(sweep, "decompress", timed_decompress)
    monkeypatch.setattr(sweep, "reconstruct", timed_reconstruct)
    out = tmp_path / "out.jsonl"
    assert sweep.main(_small_sweep_args(impulse_dump, out, "--exponent", "1")) == 0
    row = json.loads(out.read_text())
    # The shared mixture STFT (0.5 ms) is part of every single-track decode.
    assert row["mix_stft_ms"] == pytest.approx(0.5)
    assert row["decode_ms"] == pytest.approx(3.5)
    assert row["decode_rtf"] == pytest.approx(19.29375)
    assert row["decode_rtf_per_stem"] == pytest.approx(4.8234375)


@pytest.mark.parametrize("invalid", ["hop", "rate", "manifest.json", "bands"])
def test_sweep_reports_input_errors_without_traceback(impulse_dump, tmp_path, invalid):
    out = tmp_path / "out.jsonl"
    args = _small_sweep_args(impulse_dump, out)
    if invalid == "hop":
        args += ["--hop", "8"]
    elif invalid == "rate":
        (impulse_dump / "rate").unlink()
    elif invalid == "manifest.json":
        (impulse_dump / "manifest.json").unlink()
    else:
        args += ["--fft", "256", "--bands", "full", "--bands", "512"]
    result = subprocess.run(
        [sys.executable, "-m", "stem_analysis.sweep", *args],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert invalid in result.stderr
    if invalid == "bands":
        assert "512 bands cannot cover 129 bins" in result.stderr
    assert "Traceback" not in result.stderr
    assert not out.exists()


@pytest.mark.parametrize("exponent", ["nan", "inf", "0", "-1", "128", "16.5"])
def test_sweep_rejects_invalid_exponent_without_touching_output(
    impulse_dump, tmp_path, capsys, exponent
):
    out = tmp_path / "out.jsonl"
    original = b'{"previous": true}\n'
    out.write_bytes(original)
    args = _small_sweep_args(impulse_dump, out, "--exponent", exponent)
    with pytest.raises(SystemExit) as exc:
        sweep.main(args)
    assert exc.value.code == 2
    assert "--exponent" in capsys.readouterr().err
    assert out.read_bytes() == original


@pytest.mark.parametrize("bits", ["0", "4"])
def test_sweep_exponent_two_decodes_finite_masks(impulse_dump, tmp_path, monkeypatch, bits):
    masks = []
    decode = sweep._decode_masks

    def capture_decoded_masks(*args):
        result = decode(*args)
        masks.append(result)
        return result

    monkeypatch.setattr(sweep, "_decode_masks", capture_decoded_masks)
    out = tmp_path / "out.jsonl"
    args = _small_sweep_args(
        impulse_dump, out, "--exponent", "2", "--bits", bits, "--compress", "delta"
    )
    assert sweep.main(args) == 0
    (decoded,) = masks
    assert np.isfinite(decoded).all()


def test_sweep_successful_rerun_replaces_output(impulse_dump, tmp_path):
    out = tmp_path / "out.jsonl"
    assert sweep.main(_small_sweep_args(impulse_dump, out, "--exponent", "2")) == 0
    assert json.loads(out.read_text())["exponent"] == 2.0
    assert sweep.main(_small_sweep_args(impulse_dump, out, "--exponent", "1")) == 0
    assert json.loads(out.read_text())["exponent"] == 1.0


def test_write_rows_preserves_output_if_later_row_cannot_serialize(tmp_path):
    out = tmp_path / "out.jsonl"
    original = b'{"previous": true}\n'
    out.write_bytes(original)
    with pytest.raises(ValueError):
        sweep.write_rows(out, [{"valid": True}, {"invalid": math.nan}])
    assert out.read_bytes() == original


def test_sweep_writes_one_row_per_exponent(tmp_path):
    dump_dir = tmp_path / "dump"
    mix = _write_dump(dump_dir)
    rows = _run_sweep(dump_dir, tmp_path / "out.jsonl", "--mask-mode", "stereo")

    assert len(rows) == 2
    assert {row["exponent"] for row in rows} == {1.0, 2.0}

    frames = 1 + math.ceil(len(mix) / 1024)
    bins = 4096 // 2 + 1
    manifest_digest = hashlib.sha256((dump_dir / "manifest.json").read_bytes()).hexdigest()
    for row in rows:
        assert row["experiment"]
        assert row["dump"] == str(dump_dir)
        assert row["dump_manifest_sha256"] == manifest_digest
        assert row["teacher_model"] == "fixture-model"
        assert row["teacher_model_sha256"] == "b" * 64
        assert row["teacher_ep"] == "cpu"
        assert row["teacher_git_sha"] == "abc1234"
        assert row["fft"] == 4096
        assert row["hop"] == 1024
        assert row["bands"] == bins
        assert row["bits"] == 0
        assert row["mask_rate_hz"] is None
        assert row["stored_frames"] == frames
        assert row["compress"] == "raw"
        assert row["mask_mode"] == "stereo"
        assert row["payload_bytes"] == frames * bins * 2 * 4 * 4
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


@pytest.mark.parametrize("bits", ["0", "4"])
def test_sweep_delta_zstd_row_reconstructs_same_masks_as_raw(
    impulse_dump, tmp_path, monkeypatch, bits
):
    payloads = []
    masks = []
    encode = sweep._encode_masks
    reconstruct = sweep.reconstruct

    def save_payload(*args):
        result = encode(*args)
        payloads.append(result[1])
        return result

    def save_masks(mix_spec, decoded, *args):
        masks.append(decoded)
        return reconstruct(mix_spec, decoded, *args)

    monkeypatch.setattr(sweep, "_encode_masks", save_payload)
    monkeypatch.setattr(sweep, "reconstruct", save_masks)
    out = tmp_path / "delta.jsonl"
    args = _small_sweep_args(
        impulse_dump,
        out,
        "--bits", bits,
        "--exponent", "1",
        "--compress", "raw",
        "--compress", "delta",
    )
    assert sweep.main(args) == 0
    raw, delta = (json.loads(line) for line in out.read_text().splitlines())
    assert (raw["compress"], delta["compress"]) == ("raw", "delta")
    assert delta["payload_bytes"] == raw["payload_bytes"]
    assert payloads[1].startswith(bytes.fromhex("28b52ffd"))  # zstd frame magic
    assert sweep.decompress(payloads[1], 3) != payloads[0]
    np.testing.assert_array_equal(masks[0], masks[1])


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
        "--mask-rate",
        "43",
        "--mask-rate",
        "86",
    )

    assert len(rows) == 4
    by_rate = {row["mask_rate_hz"]: row for row in rows}
    full = by_rate[None]
    decimated = by_rate[20.0]
    frames = 1 + math.ceil(len(mix) / 1024)

    keep_every = max(1, round(44100 / 1024 / 20))
    stored_frames = math.ceil(frames / keep_every)
    assert keep_every == 2
    assert full["stored_frames"] == frames
    assert full["effective_mask_rate_hz"] == pytest.approx(43.06640625)
    for requested in (43.0, 86.0):
        assert by_rate[requested]["effective_mask_rate_hz"] == full["effective_mask_rate_hz"]
        assert by_rate[requested]["stored_frames"] == frames
        assert by_rate[requested]["payload_bytes"] == full["payload_bytes"]
    assert decimated["effective_mask_rate_hz"] == pytest.approx(21.533203125)
    assert decimated["stored_frames"] == stored_frames
    assert decimated["payload_bytes"] == math.ceil(3 * 4 * 64 * stored_frames / 8)
    assert decimated["payload_bytes"] < full["payload_bytes"]
    assert decimated["compressed_bytes"] == decimated["payload_bytes"]
    assert decimated["mixture_sdr_db"] > 0.0


def test_float_reference_transmits_all_four_planes():
    # A 1e-4 vocal ratio at exponent 2 becomes 1e-8 after normalization. The
    # float reference must carry it as a stored plane instead of deriving
    # vocals as 1 - sum(first three), which rounds it away in float32.
    masks = np.zeros((4, 1, 1, 1), dtype=np.float32)
    masks[0] = 1.0
    masks[3] = 1e-8
    masks /= masks.sum(axis=0, keepdims=True)
    assert masks[3, 0, 0, 0] == np.float32(1e-8)
    edges = np.array([0, 1])
    stored_shape = (1, 1, 1)

    for compression in ("raw", "delta"):
        payload, blob, level, delta = sweep._encode_masks(masks, 0, 1, compression)
        assert len(payload) == 4 * masks[0].size * 4  # four float32 planes
        decoded = sweep._decode_masks(blob, stored_shape, 1, 1, edges, 1, 0, level, delta)
        assert decoded.shape == (4, 1, 1, 1)
        assert decoded[3, 0, 0, 0] == pytest.approx(1e-8, rel=1e-6)

    # Quantization still packs three coefficients and implies the fourth.
    payload, blob, level, delta = sweep._encode_masks(masks, 4, 1, "raw")
    assert len(payload) == math.ceil(3 * 4 / 8)
    coeffs = sweep.unpack_masks(sweep.decompress(blob, level), 1, 4)
    np.testing.assert_array_equal(coeffs[:, 0], [15, 0, 0])
    decoded = sweep._decode_masks(blob, stored_shape, 1, 1, edges, 1, 4, level, delta)
    assert decoded[3, 0, 0, 0] == 0.0


def test_sweep_records_experiment_git_sha_separately(impulse_dump, tmp_path, monkeypatch):
    monkeypatch.setenv("MIXAR_GIT_SHA", "env777")
    out = tmp_path / "env.jsonl"
    assert sweep.main(_small_sweep_args(impulse_dump, out, "--exponent", "1")) == 0
    row = json.loads(out.read_text())
    assert row["teacher_git_sha"] == "abc1234"
    assert row["experiment_git_sha"] == "env777"

    out = tmp_path / "flag.jsonl"
    args = _small_sweep_args(impulse_dump, out, "--exponent", "1", "--git-sha", "flag123")
    assert sweep.main(args) == 0
    row = json.loads(out.read_text())
    assert row["teacher_git_sha"] == "abc1234"
    assert row["experiment_git_sha"] == "flag123"
    assert row["experiment_git_sha"] != row["teacher_git_sha"]


def test_sweep_git_sha_is_null_when_unset(impulse_dump, tmp_path, monkeypatch):
    monkeypatch.delenv("MIXAR_GIT_SHA", raising=False)
    out = tmp_path / "unset.jsonl"
    assert sweep.main(_small_sweep_args(impulse_dump, out, "--exponent", "1")) == 0
    row = json.loads(out.read_text())
    assert row["experiment_git_sha"] is None
    assert row["teacher_git_sha"] == "abc1234"
