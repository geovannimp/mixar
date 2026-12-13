# stem-analysis

Python reference for the stem-separation research backlog (E06): a float
real-mask STFT analysis with no model inference, no audio decoding and no
production format. It reads a `bench_split --dump` directory, applies
ideal-ratio masks to the mixture STFT, reconstructs four stems and scores them
against the teacher stems.

## Setup

```bash
cd tools/stem-analysis
uv run pytest -q
```

`numpy` and `zstandard` are runtime dependencies, `pytest` is the dev
dependency. The project is a normal uv workspace member; `uv.lock` is
committed.

## Dump layout

```
dump/
  mix.f32        # interleaved stereo float32, little endian
  stem0.f32      # drums
  stem1.f32      # bass
  stem2.f32      # other
  stem3.f32      # vocals
  rate           # text, "44100"
```

All files are 44.1 kHz. Stem order is the Native Instruments order
`drums, bass, other, vocals`; `mix.f32` is the mixture the masks are built
from. Teacher stems must have the same frame count as `mix.f32`; the sweep
rejects a mismatched dump instead of silently trimming it.

## Sweep

```bash
uv run python -m stem_analysis.sweep \
  --dump /path/to/dump --out rows.jsonl \
  --fft 4096 --hop 1024 --exponent 1 --exponent 2
```

* `--fft` / `--hop` default to `4096` / `1024`.
* `--exponent` is repeatable and defaults to `1` and `2`.
* Masks are real ideal-ratio masks (`p / sum(p)` with `p = |S|^exponent`).
  Bins with zero stem energy put all mass on `other`.
* `mask_mode` is `stereo`: each channel keeps its own mask.
* `payload_bytes` is the float-mask upper bound,
  `frames * bins * channels * 4 * 3` bytes.

Each row of the JSONL output has:

| field | meaning |
| --- | --- |
| `experiment` | `E06.1` |
| `dump` | dump directory |
| `fft`, `hop` | STFT configuration |
| `exponent` | mask power exponent |
| `mask_mode` | `stereo` |
| `audio_seconds` | mixture duration |
| `wall_seconds` | mask + reconstruction time for this row |
| `payload_bytes` | float-mask upper bound |
| `sdr_db_by_stem` | SDR per NI stem name |
| `si_snr_db_by_stem` | SI-SNR per NI stem name |
| `mixture_sdr_db` | SDR of the reconstructed mixture against `mix.f32` |
| `mixture_si_snr_db` | SI-SNR of the reconstructed mixture |
| `notes` | free-form run note |

Non-finite measurements are written as `null`, so the output is valid JSON.

## Tests

`uv run pytest -q` from this directory. Tests synthesise their own dump with a
disjoint-band mixture in `tmp_path`; no audio fixtures are committed and no
model is downloaded.
