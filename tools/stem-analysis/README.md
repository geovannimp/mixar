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
```

All files are 44.1 kHz. Stem order is the Native Instruments order
`drums, bass, other, vocals`; `mix.f32` is the mixture the masks are built
from. Teacher stems must have the same frame count as `mix.f32`; the sweep
rejects a mismatched dump instead of silently trimming it.

## E06 sweep matrix (E06.1–E06.6)

Each row is one point of the matrix `bands × bits × mask rate × compression`
(and mask exponent / mask mode), measured on the same dump:

| axis | values | default |
| --- | --- | --- |
| `--exponent` | any positive float | `1`, `2` |
| `--bands` | `full`, `32`, `64`, `128`, `256`, `512` | `full` |
| `--bits` | `0` (float32 reference), `2`, `4`, `6`, `8` | `0` |
| `--mask-rate` | `full`, `10`, `20`, `43`, `86` Hz | `full` |
| `--compress` | `raw`, `delta`, `zstd1`, `zstd3`, `zstd6` | `raw` |
| `--mask-mode` | `shared`, `stereo` | `shared` |

Every flag is repeatable and the sweep takes the Cartesian product. `--bands
full` keeps one value per STFT bin; a smaller band count sums the powered stems
inside geometric bands and re-normalizes there. `--bits 0` transmits full
float32 coefficients (the E06.1/E06.2 reference); a positive bit depth
quantizes the four simplex weights with a largest-remainder allocation,
stores three coefficients and derives the fourth. `--mask-rate` keeps every
`round(frame_rate / mask_rate)`-th frame and linearly interpolates back
before packing, so it changes mask entropy rather than payload size.
`--mask-mode shared` pools channels into a single mask, `stereo` keeps a mask
per channel.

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

Payload format: each mask cell is a tile of three `bits`-wide coefficients
written most-significant bit first, so a packed payload is
`ceil(3 * bits * bands * frames * channels / 8)` bytes. `delta` applies a
byte-wise delta filter before writing; `zstdN` wraps the payload in zstd at
level `N`. Decoding unpacks the tiles, dequantizes, interpolates bands back to
bins and applies the masks.

Each row of the JSONL output has:

| field | meaning |
| --- | --- |
| `experiment` | `E06.6` |
| `dump` | dump directory |
| `fft`, `hop` | STFT configuration |
| `exponent` | mask power exponent |
| `bands` | frequency bands (STFT bins for `full`) |
| `bits` | coefficient bits (`0` = float32 reference) |
| `mask_rate` | mask rate in Hz, `null` for `full` |
| `compress` | `raw`, `delta` or `zstd1`/`zstd3`/`zstd6` |
| `mask_mode` | `shared` or `stereo` |
| `audio_seconds` | mixture duration |
| `wall_seconds` | encode + decode + reconstruction time for this row |
| `payload_bytes` | size of the packed (pre-compression) payload |
| `compressed_bytes` | size after the selected compression |
| `mb_per_5min` | `compressed_bytes` extrapolated to 5 minutes of audio |
| `decode_ms` | payload decode + band interpolation time |
| `decode_rtf` | `decode_seconds / audio_seconds` (below 1 is real-time) |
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
