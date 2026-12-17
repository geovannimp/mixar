import json
import math
import subprocess
import sys
from pathlib import Path

import pytest

from stem_analysis import ground_truth_summary

PROJECT_ROOT = Path(__file__).resolve().parents[1]
NI_ORDER = ("drums", "bass", "other", "vocals")


def _row(
    track,
    overlap,
    sdr,
    *,
    si_snr=None,
    model="scnet",
    ep="cpu",
):
    if si_snr is None:
        si_snr = {
            name: (value + 10.0 if value is not None else None)
            for name, value in sdr.items()
        }
    stems = {}
    for name in NI_ORDER:
        sdr_value = sdr.get(name)
        si_value = si_snr.get(name)
        stems[name] = {
            "sdr_db": sdr_value,
            "si_snr_db": si_value,
            "head_sdr_db": sdr_value,
            "head_si_snr_db": si_value,
            "tail_sdr_db": sdr_value,
            "tail_si_snr_db": si_value,
        }
    return {
        "experiment": "E02.2",
        "dump": f"/tmp/{model}-{overlap}-{track}",
        "dump_manifest_sha256": "d" * 64,
        "track": track,
        "model": model,
        "model_sha256": "m" * 64,
        "ep": ep,
        "overlap_percent": overlap,
        "git_sha": "abc1234",
        "rate": 44100,
        "frames": 44100,
        "seconds": 1.0,
        "head_seconds": 11.0,
        "stems": stems,
    }


def test_summarize_groups_and_computes_medians_means_mins():
    rows = [
        _row("A", 75, {"drums": 10, "bass": 12, "other": 14, "vocals": 16}),
        _row("B", 75, {"drums": 12, "bass": 14, "other": 16, "vocals": 18}),
        _row("A", 50, {"drums": 9, "bass": 10, "other": 13.5, "vocals": 13}),
        _row("A", 75, {"drums": 0, "bass": 0, "other": 0, "vocals": 0}, model="other"),
    ]
    summary = ground_truth_summary.summarize_rows(rows)
    assert len(summary["groups"]) == 3
    group = next(
        g
        for g in summary["groups"]
        if (g["model"], g["ep"], g["overlap_percent"]) == ("scnet", "cpu", 75)
    )
    assert group["tracks"] == 2
    assert group["stems"]["drums"]["median_sdr_db"] == pytest.approx(11.0)
    assert group["stems"]["drums"]["mean_sdr_db"] == pytest.approx(11.0)
    assert group["stems"]["drums"]["min_sdr_db"] == pytest.approx(10.0)
    assert group["stems"]["drums"]["median_si_snr_db"] == pytest.approx(21.0)
    assert group["stems"]["vocals"]["median_sdr_db"] == pytest.approx(17.0)
    # Worst stem SDR per track: A=10, B=12 -> median 11.
    assert group["median_worst_stem_sdr_db"] == pytest.approx(11.0)

    group50 = next(
        g
        for g in summary["groups"]
        if (g["model"], g["ep"], g["overlap_percent"]) == ("scnet", "cpu", 50)
    )
    assert group50["tracks"] == 1
    assert group50["median_worst_stem_sdr_db"] == pytest.approx(9.0)

    other = next(g for g in summary["groups"] if g["model"] == "other")
    assert other["tracks"] == 1
    assert other["stems"]["drums"]["median_sdr_db"] == pytest.approx(0.0)
    json.dumps(summary, allow_nan=False)


def test_summarize_paired_deltas_50_vs_75_match_tracks_only():
    rows = [
        _row("A", 75, {"drums": 10, "bass": 12, "other": 14, "vocals": 16}),
        _row("B", 75, {"drums": 20, "bass": 22, "other": 24, "vocals": 26}),
        # Only track A exists at 50%; B is missing and must not be paired.
        _row("A", 50, {"drums": 9, "bass": 10, "other": 13.5, "vocals": 13}),
        _row("C", 0, {"drums": 5, "bass": 5, "other": 5, "vocals": 5}),
    ]
    summary = ground_truth_summary.summarize_rows(rows)
    assert len(summary["pairs"]) == 1
    pair = summary["pairs"][0]
    assert pair["model"] == "scnet"
    assert pair["ep"] == "cpu"
    assert pair["lower_overlap_percent"] == 50
    assert pair["higher_overlap_percent"] == 75
    assert pair["count_matched"] == 1
    assert pair["matched_tracks"] == ["A"]
    assert pair["stems"]["drums"]["median_delta_db"] == pytest.approx(-1.0)
    assert pair["stems"]["bass"]["median_delta_db"] == pytest.approx(-2.0)
    assert pair["stems"]["other"]["median_delta_db"] == pytest.approx(-0.5)
    assert pair["stems"]["vocals"]["median_delta_db"] == pytest.approx(-3.0)
    # Track A worst stem: 75 -> 10, 50 -> 9; worst-stem delta = -1.
    assert pair["median_worst_stem_delta_db"] == pytest.approx(-1.0)
    # Largest per-stem drop is vocals (16 -> 13), even though the worst-stem
    # score only moved by 1 dB.
    assert pair["max_drop_db"] == pytest.approx(3.0)
    json.dumps(summary, allow_nan=False)


def test_max_drop_db_is_largest_matched_stem_loss():
    rows = [
        _row("A", 75, {"drums": 10, "bass": 20, "other": 30, "vocals": 40}),
        _row("A", 50, {"drums": 9, "bass": 15, "other": 29, "vocals": 39}),
    ]
    (pair,) = ground_truth_summary.summarize_rows(rows)["pairs"]
    assert pair["median_worst_stem_delta_db"] == pytest.approx(-1.0)
    assert pair["max_drop_db"] == pytest.approx(5.0)
    json.dumps(pair, allow_nan=False)


def test_summarize_discards_non_finite_derived_deltas():
    high = {"drums": 1e308, "bass": 1e308, "other": 1e308, "vocals": 1e308}
    low = {"drums": -1e308, "bass": -1e308, "other": -1e308, "vocals": -1e308}
    rows = [_row("A", 75, high), _row("A", 50, low)]
    (pair,) = ground_truth_summary.summarize_rows(rows)["pairs"]
    assert pair["max_drop_db"] is None
    assert pair["median_worst_stem_delta_db"] is None
    assert all(
        stem["median_delta_db"] is None for stem in pair["stems"].values()
    )
    json.dumps(pair, allow_nan=False)


def test_summarize_paired_deltas_median_across_multiple_matched_tracks_and_max_drop():
    rows = [
        _row("A", 75, {"drums": 10, "bass": 12, "other": 14, "vocals": 16}),
        _row("B", 75, {"drums": 20, "bass": 22, "other": 24, "vocals": 26}),
        _row("A", 50, {"drums": 9, "bass": 10, "other": 13.5, "vocals": 13}),
        # B loses 5 dB on its worst stem (drums 20 -> 15, worst 20 -> 15).
        _row("B", 50, {"drums": 15, "bass": 19, "other": 21, "vocals": 23}),
    ]
    summary = ground_truth_summary.summarize_rows(rows)
    (pair,) = summary["pairs"]
    assert pair["count_matched"] == 2
    assert pair["matched_tracks"] == ["A", "B"]
    # drums deltas -1, -5 -> median -3; tail: bass -2,-3 -> -2.5
    assert pair["stems"]["drums"]["median_delta_db"] == pytest.approx(-3.0)
    assert pair["stems"]["bass"]["median_delta_db"] == pytest.approx(-2.5)
    # worst-stem deltas: A 9-10=-1, B 15-20=-5 -> median -3
    assert pair["median_worst_stem_delta_db"] == pytest.approx(-3.0)
    assert pair["max_drop_db"] == pytest.approx(5.0)


def test_summarize_separates_models_and_eps_and_skips_unmatched_pairs():
    rows = [
        _row("A", 75, {"drums": 10, "bass": 10, "other": 10, "vocals": 10}),
        _row("A", 50, {"drums": 8, "bass": 8, "other": 8, "vocals": 8}),
        _row("B", 75, {"drums": 30, "bass": 30, "other": 30, "vocals": 30}, model="htdemucs"),
        _row("C", 50, {"drums": 1, "bass": 1, "other": 1, "vocals": 1}, model="htdemucs"),
        _row("A", 75, {"drums": 5, "bass": 5, "other": 5, "vocals": 5}, ep="gpu"),
        _row("A", 50, {"drums": 4, "bass": 4, "other": 4, "vocals": 4}, ep="gpu"),
    ]
    summary = ground_truth_summary.summarize_rows(rows)
    assert len(summary["groups"]) == 6
    assert len(summary["pairs"]) == 2
    models = {(p["model"], p["ep"]) for p in summary["pairs"]}
    assert models == {("scnet", "cpu"), ("scnet", "gpu")}
    assert all(p["lower_overlap_percent"] == 50 for p in summary["pairs"])
    assert all(p["count_matched"] == 1 for p in summary["pairs"])


def test_summarize_accepts_null_overlap_and_pairs_only_integer_overlaps():
    rows = [
        _row("A", None, {"drums": 30, "bass": 30, "other": 30, "vocals": 30}),
        _row("B", None, {"drums": 40, "bass": 40, "other": 40, "vocals": 40}),
        _row("A", 75, {"drums": 10, "bass": 12, "other": 14, "vocals": 16}),
        _row("A", 50, {"drums": 9, "bass": 10, "other": 13.5, "vocals": 13}),
    ]
    summary = ground_truth_summary.summarize_rows(rows)
    assert len(summary["groups"]) == 3
    null_group = next(g for g in summary["groups"] if g["overlap_percent"] is None)
    assert null_group["tracks"] == 2
    assert null_group["stems"]["drums"]["median_sdr_db"] == pytest.approx(35.0)
    (pair,) = summary["pairs"]
    assert pair["lower_overlap_percent"] == 50
    assert pair["higher_overlap_percent"] == 75
    assert pair["count_matched"] == 1
    json.dumps(summary, allow_nan=False)


def test_summarize_handles_null_metrics_and_empty_rows():
    empty = ground_truth_summary.summarize_rows([])
    assert empty == {"groups": [], "pairs": []}

    rows = [
        _row("A", 75, {"drums": 10, "bass": None, "other": None, "vocals": None}),
        _row("B", 75, {"drums": 12, "bass": 14, "other": 16, "vocals": None}),
    ]
    summary = ground_truth_summary.summarize_rows(rows)
    (group,) = summary["groups"]
    assert group["tracks"] == 2
    assert group["stems"]["drums"]["median_sdr_db"] == pytest.approx(11.0)
    assert group["stems"]["bass"]["median_sdr_db"] == pytest.approx(14.0)
    assert group["stems"]["vocals"]["median_sdr_db"] is None
    assert group["stems"]["vocals"]["mean_sdr_db"] is None
    assert group["stems"]["vocals"]["min_sdr_db"] is None
    assert group["stems"]["vocals"]["median_si_snr_db"] is None
    # Track A worst available stem = 10, B = 12 -> median 11.
    assert group["median_worst_stem_sdr_db"] == pytest.approx(11.0)
    json.dumps(summary, allow_nan=False)


@pytest.mark.parametrize(
    "bad_row",
    [
        {},
        {"model": "m", "ep": "cpu", "overlap_percent": 75},
        {
            "model": "m",
            "ep": "cpu",
            "overlap_percent": 75,
            "track": "A",
            "stems": {},
        },
    ],
)
def test_summarize_rejects_malformed_rows(bad_row):
    with pytest.raises(ValueError):
        ground_truth_summary.summarize_rows([bad_row])


def _write_jsonl(path: Path, rows: list[dict]) -> None:
    path.write_text("".join(json.dumps(row) + "\n" for row in rows))


def test_cli_reads_multiple_jsonl_and_writes_stdout_or_atomic_out(tmp_path):
    rows_a = [
        _row("A", 75, {"drums": 10, "bass": 12, "other": 14, "vocals": 16}),
        _row("B", 75, {"drums": 20, "bass": 22, "other": 24, "vocals": 26}),
    ]
    rows_b = [
        _row("A", 50, {"drums": 9, "bass": 10, "other": 13.5, "vocals": 13}),
    ]
    first = tmp_path / "a.jsonl"
    second = tmp_path / "b.jsonl"
    _write_jsonl(first, rows_a)
    _write_jsonl(second, rows_b)
    base = [
        sys.executable,
        "-m",
        "stem_analysis.ground_truth_summary",
        "--jsonl",
        str(first),
        "--jsonl",
        str(second),
    ]
    stdout_run = subprocess.run(
        base, cwd=PROJECT_ROOT, capture_output=True, text=True, check=True
    )
    summary = json.loads(stdout_run.stdout)
    assert len(summary["groups"]) == 2
    assert len(summary["pairs"]) == 1
    assert summary["pairs"][0]["count_matched"] == 1

    out = tmp_path / "nested" / "summary.json"
    out_run = subprocess.run(
        [*base, "--out", str(out)],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    assert out_run.stdout == ""
    assert json.loads(out.read_text()) == summary
    out.write_text("stale")
    subprocess.run(
        [*base, "--out", str(out)],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    assert json.loads(out.read_text()) == summary


def test_cli_errors_exit_2_without_traceback_and_preserve_out(tmp_path):
    out = tmp_path / "out.json"
    original = b'{"previous": true}\n'
    out.write_bytes(original)
    missing = tmp_path / "missing.jsonl"
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth_summary",
            "--jsonl",
            str(missing),
            "--out",
            str(out),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "Traceback" not in result.stderr
    assert out.read_bytes() == original

    bad = tmp_path / "bad.jsonl"
    bad.write_text("{not json}\n")
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth_summary",
            "--jsonl",
            str(bad),
            "--out",
            str(out),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "Traceback" not in result.stderr
    assert out.read_bytes() == original

    malformed = tmp_path / "malformed.jsonl"
    malformed.write_text(json.dumps({"model": "m"}) + "\n")
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth_summary",
            "--jsonl",
            str(malformed),
            "--out",
            str(out),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "Traceback" not in result.stderr
    assert out.read_bytes() == original


@pytest.mark.parametrize("kind", ["huge-int", "aggregate-overflow"])
def test_cli_overflow_exits_2_and_preserves_out(tmp_path, kind):
    if kind == "huge-int":
        row = _row("A", 75, {"drums": 10, "bass": 12, "other": 14, "vocals": 16})
        row["stems"]["drums"]["sdr_db"] = 10**400
        rows = [row]
    else:
        rows = [
            _row("A", 75, {"drums": 1e308, "bass": 12, "other": 14, "vocals": 16}),
            _row("B", 75, {"drums": 1e308, "bass": 12, "other": 14, "vocals": 16}),
        ]
    src = tmp_path / "rows.jsonl"
    _write_jsonl(src, rows)
    out = tmp_path / "out.json"
    original = b'{"previous": true}\n'
    out.write_bytes(original)
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth_summary",
            "--jsonl",
            str(src),
            "--out",
            str(out),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "Traceback" not in result.stderr
    assert out.read_bytes() == original


def test_cli_rejects_out_overwriting_input_jsonl(tmp_path):
    src = tmp_path / "rows.jsonl"
    _write_jsonl(
        src,
        [_row("A", 75, {"drums": 10, "bass": 12, "other": 14, "vocals": 16})],
    )
    before = src.read_bytes()
    result = subprocess.run(
        [
            sys.executable,
            "-m",
            "stem_analysis.ground_truth_summary",
            "--jsonl",
            str(src),
            "--out",
            str(src),
        ],
        cwd=PROJECT_ROOT,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "overwrite" in result.stderr
    assert "Traceback" not in result.stderr
    assert src.read_bytes() == before
