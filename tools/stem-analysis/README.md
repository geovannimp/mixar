# stem-analysis

Python reference for the stem-separation research backlog (E06): a float
real-mask STFT analysis with no model inference, no audio decoding and no
production format. It reads a `bench_split --dump` directory, applies
ideal-ratio masks to the mixture STFT, optionally band-reduces, quantizes,
packs and compresses them, reconstructs four stems and scores them against the
teacher stems.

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
  manifest.json  # schema 1, teacher identity and SHA-256 hashes
```

All files are 44.1 kHz. Stem order is the Native Instruments order
`drums, bass, other, vocals`; `mix.f32` is the mixture the masks are built
from. The mixture and stems must contain the same non-zero number of
whole stereo frames. The `rate` file must contain `44100`.
The sweep requires a manifest with the frame count and SHA-256 of the mixture
and each stem. A mismatch rejects the dump. Regenerate dumps that lack a
manifest with `bench_split --dump`.

## E06 sweep matrix (E06.1–E06.6)

Each row is one point of the matrix `bands × bits × mask rate × compression`
(and mask exponent / mask mode), measured on the same dump:

| axis | values | default |
| --- | --- | --- |
| `--exponent` | `0 < P <= 16` | `1`, `2` |
| `--bands` | `full`, `32`, `64`, `128`, `256`, `512` | `full` |
| `--bits` | `0` (float32 reference), `2`, `4`, `6`, `8` | `0` |
| `--mask-rate` | `full`, `10`, `20`, `43`, `86` Hz | `full` |
| `--compress` | `raw`, `delta`, `zstd1`, `zstd3`, `zstd6` | `raw` |
| `--mask-mode` | `shared`, `stereo` | `shared` |

Every flag is repeatable and the sweep takes the Cartesian product. `--bands
full` keeps one value per STFT bin; a smaller band count sums the powered stems
inside geometric bands and re-normalizes there. `--bits 0` stores all four
float32 coefficient planes (the E06.1/E06.2 reference). A positive bit depth
quantizes the four simplex weights with a largest-remainder allocation. It
stores three coefficients and derives the fourth. `--mask-rate`
decimates the frame axis with `keep_every = max(1, round(frame_rate /
mask_rate))`, stores `ceil(frames / keep_every)` frames and linearly
interpolates back to the full frame count at decode, so it reduces the
transmitted payload. `--mask-mode shared` pools channels into a single mask,
`stereo` keeps a mask per channel.

At hop 1024, the STFT frame rate is about 43.07 Hz. Rates `86`, `43`,
and `full` store the same frames. Rate `20` stores about 21.53 Hz.
The hop must be positive and no larger than half the FFT size.

`--git-sha` (or `MIXAR_GIT_SHA`) records the experiment revision in
`experiment_git_sha`; the dump's `teacher_git_sha` stays the producer of the
teacher audio. Both are `null` when unset.

```bash
# E06.1/E06.2 float reference, stereo, both exponents
uv run python -m stem_analysis.sweep --dump /path/to/dump --out rows.jsonl \
  --mask-mode stereo

# E06.3–E06.6 banded, quantized and compressed sweep
uv run python -m stem_analysis.sweep --dump /path/to/dump --out packed.jsonl \
  --exponent 2 \
  --bands 32 --bands 64 --bands 128 --bands 256 --bands 512 \
  --bits 2 --bits 4 --bits 6 --bits 8 \
  --mask-rate full --mask-rate 10 --mask-rate 20 --mask-rate 43 --mask-rate 86 \
  --compress raw --compress delta --compress zstd1 --compress zstd3 --compress zstd6 \
  --mask-mode shared --mask-mode stereo
```

Payload format: each stored mask cell is a tile of three `bits`-wide
coefficients written most-significant bit first, so a packed payload is
`ceil(3 * bits * bands * stored_frames * channels / 8)` bytes, where
`stored_frames = ceil(frames / keep_every)`. The `--bits 0` row stores all
four float32 coefficients per cell instead (`16 * bands * stored_frames *
channels` bytes before compression). `zstdN` compresses the payload at level
`N`.
`delta` takes temporal differences per coefficient, band and channel
modulo `2**bits`, then packs the differences and uses zstd level 3. Float32
rows take differences of their 32-bit patterns to preserve the exact values.
The decoder decompresses the payload and reads the stored coefficients.
For `delta` it reverses the differences before reconstructing the masks.

Each row of the JSONL output has:

| field | meaning |
| --- | --- |
| `experiment` | `E06.6` |
| `dump` | dump directory |
| `dump_manifest_sha256` | SHA-256 of the exact `manifest.json` bytes |
| `teacher_model`, `teacher_model_sha256` | teacher model and artifact hash |
| `teacher_ep`, `teacher_git_sha` | teacher execution provider and explicitly set commit |
| `experiment_git_sha` | sweep revision (`--git-sha` or `MIXAR_GIT_SHA`), `null` when unset |
| `fft`, `hop` | STFT configuration |
| `exponent` | mask power exponent |
| `bands` | frequency bands (STFT bins for `full`) |
| `bits` | coefficient bits (`0` = float32 reference) |
| `mask_rate_hz` | requested mask rate in Hz, `null` for `full` |
| `effective_mask_rate_hz` | STFT frame rate divided by `keep_every` |
| `stored_frames` | frames actually packed, `ceil(frames / keep_every)` |
| `compress` | `raw`, `delta` or `zstd1`/`zstd3`/`zstd6` |
| `mask_mode` | `shared` or `stereo` |
| `audio_seconds` | mixture duration |
| `wall_seconds` | encode + decode + reconstruction time for this row |
| `payload_bytes` | size of the packed (pre-compression) payload |
| `compressed_bytes` | size after the selected compression |
| `mb_per_5min` | `compressed_bytes` extrapolated to 5 minutes of audio |
| `mix_stft_ms` | time for the one-off mixture STFT |
| `decode_ms` | `mix_stft_ms` plus payload decompression and reconstruction of all four stems |
| `decode_rtf` | `decode_ms / 1000 / audio_seconds` (below 1 is real-time) |
| `decode_rtf_per_stem` | `decode_rtf / 4` |
| `sdr_db_by_stem` | SDR per NI stem name |
| `si_snr_db_by_stem` | SI-SNR per NI stem name |
| `mixture_sdr_db` | SDR of the reconstructed mixture against `mix.f32` |
| `mixture_si_snr_db` | SI-SNR of the reconstructed mixture |
| `notes` | free-form run note |

Non-finite measurements are written as `null`, so the output is valid JSON.
Each successful run atomically replaces `--out` with its complete set of
rows. If a run fails, the existing output file stays unchanged.

## E02.2 overlap comparison

`overlap_compare` scores a candidate SCNet dump against a reference dump with
the same frame count, both validated by `sweep.load_dump`:

```bash
uv run python -m stem_analysis.overlap_compare \
  --reference /tmp/e02-75 --candidate /tmp/e02-50 \
  --out compare.json
```

Both manifests must carry an integer `overlap_percent` in `0..99`, and the two
dumps must have the same verified `mix_sha256`, `model` and `model_sha256`
(same mixture and checkpoint). The CLI reads each dump's `overlap_percent`;
the candidate value defines the stride `chunk_frames * (100 - overlap_percent)
/ 100` and reflect border `chunk_frames - stride` used for boundary analysis.
Defaults are `--head-seconds 11` (clamped to the track duration) and
`--chunk-frames 485100`.

The JSON report contains the reference and candidate manifest hashes, model,
execution provider, overlap percentages, frame count and per-stem results in
NI order (`drums`, `bass`, `other`, `vocals`). Each stem reports overall
`sdr_db` and `si_snr_db`, first-window `head_sdr_db`/`head_si_snr_db`
(`head_seconds * 44100` frames), last-window `tail_sdr_db`/`tail_si_snr_db`,
and `boundary_max_delta: {"candidate", "reference"}`: the maximum absolute
adjacent-sample difference inside ±32 frames of every candidate interior
boundary (`offset - border` when padded, otherwise multiples of the stride),
computed at the same frame timestamps for both dumps. Boundary windows that
fall outside the track are skipped; a track shorter than one stride reports
`0.0`, while a non-finite sample in a measured window reports `null`.
Non-finite scores are written as `null`, and output is serialized with
`allow_nan=False`. Without `--out` the JSON goes to stdout. `--out` may not
resolve to either dump's `manifest.json`, `rate`, `mix.f32` or `stem*.f32`.
Load, manifest, provenance, shape or invalid-output errors (including
mismatched frame counts, mixture, model or checkpoint) exit `2` with a message
on stderr and leave any existing `--out` file untouched.

## E05 Opus control

For `bench_cache`, `payload_bytes` is the total on-disk size of the four Ogg
Opus files. This size includes the Ogg headers. `lost_frames` stays `0` for
the fixed CELT path. The field can flag frame loss from other encoders.

## Tests

`uv run pytest -q` from this directory. Tests synthesise their own dump with a
disjoint-band mixture in `tmp_path`; no audio fixtures are committed and no
model is downloaded.
