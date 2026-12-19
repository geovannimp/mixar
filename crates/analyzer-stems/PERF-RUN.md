# stems-live-separation — run record

> **Historical:** this record covers the earlier HTDemucs live path. The
> shipped Realtime Stems filter is StemgenRT on the CPU EP (XNNPACK measured
> within noise but is not selected) and is opt-in; see the stems overview and
> the Android section at the end for current behavior.

Branch `geovannimp/rust-optimization`, base `d85d3a99`, feature commit
`51eeb256`, docs `62c87989`. Crates: `analyzer-stems`, `audio-core`,
`engine-dsp`, `engine-core`, `host-flutter`.

Machine: Ryzen 7 5700X (8 cores / 16 logical CPUs), x86-64, RTX 3060 Ti, Linux. Release mode. Model
`htdemucs_mixxx_v1-db37d131.onnx` (sha256 `db37d131…752d`). Audio: first 120 s
of `samples/Z8phyR - Nameless Elegy (Second Mix) (Mastered with Aurora at
57pct).wav` (44.1 kHz stereo). Runs are serial; WebGPU EP unless marked CPU.

Instrument: `crates/analyzer-stems/examples/bench_split.rs` (added this run).
`--dump` writes raw f32 stems plus a `sha256` file for byte parity;
`--live [--preload]` measures the producer instead of the offline split.

## Baseline (B0), before any code change

Commit `d85d3a99`, 2026-10-20, same host/model/audio.

| scenario | command | result |
|---|---|---|
| offline 120 s | `bench_split --seconds 120` | 22 834 ms, 5.255× RT, 21 chunks, chunk p50 940 ms |
| offline 30 s (cold) | `--seconds 30` | 9 851 ms, 3.045× RT (includes the 4–5 s session load) |
| offline 30 s CPU | `MIXAR_STEMS_ORT_EP=cpu --seconds 30` | 23 635 ms, 1.269× RT, chunk p50 3 271 ms |
| stem hashes 30 s | `--dump` | `499a7d70…`, `bf52feb2…`, `e2436947…`, `c989a623…` |
| live path | — | none; pads ready only after a full generate + mux (~57 s for a 5 min track at 5.3×) |

Baseline suite: `cargo test -p analyzer-stems` at `d85d3a99` — see Gates.

## Scoreboard vs B0

| scenario | B0 | final | relative |
|---|---|---|---|
| offline 120 s, cold | 22 834 ms / 5.255× | 22 372 ms / 5.364× | −2.0% |
| offline 120 s, warm | not measured | 18 933 ms / 6.338× | — |
| offline 90 s synthetic A/B, warm | 15 297 ms median / 5.89× | 14 964 ms median / 6.02× | −2.2% (noise) |
| chunk cadence | 940 ms p50 | 898 ms p50 | −4.5% (noise) |
| live first window, session preloaded | n/a | **861 ms** | new |
| live first window, cold session | n/a | 4 475 ms | new |
| live 120 s sustained | n/a | 18 711 ms / **6.413×** | new |
| live window cadence | n/a | 890 ms p50 | new |
| disk written per live track | full 5-stream `.stem.mp4` | **0 bytes** | −cache size |

Noise: the 90 s offline A/B alternates base and head commits in separate
worktrees. The head is 2.2% faster, inside the ±3% host band; the offline code
path is unchanged. The headline is the new live path.

## Parity and quality

- Offline output is byte-identical to B0: the 30 s dumps match all four
  `sha256` lines above after the final change.
- Live output is byte-identical to offline, frame by frame, for the initial
  epoch and after a mid-track seek on the offline chunk grid:
  `tests/live_split_matches_offline.rs` (2 ignored real-model tests) passes.
- Live stems are f32; the cached path is 160 kbps Opus per stream. Live is
  therefore equal (same model math) or better (no lossy encode) in quality.

## Kept changes

| commit | change | evidence |
|---|---|---|
| `51eeb256` | SPSC `LiveStemRing` (2^20 frames, frame-major); live producer; grid-aligned epochs + context chunk; deck live branch + 5 ms crossfade; engine attach/readiness event; host start + session preload + lifecycle stops; docs; benchmark; ignored parity tests | scoreboard, parity tests, clippy/fmt/tests |
| `62c87989` | docs wording: finalizer mirrors offline; post-seek verification | no behavior |

Offline also acquires the ORT session per chunk instead of per track so a live
producer can interleave. Output is unchanged (hashes above).

## Removed/replaced code

- No stem-cache code removed; the cache remains authoritative when present.
- `Deck::stems` changed from `Option<[Arc<LoadedAudio>; 4]>` to
  `DeckStems::{Buffers, Live}`; `mix_at_position` takes `&mut self` for the
  blend/coverage state.
- Feature diff: 22 files, +1617 / −52. Of that, `bench_split` is +364 (the
  instrument), the live producer/ring/parity tests are +713, and the docs
  commit is +12.

## Tried and rejected

| change | why | numbers |
|---|---|---|
| FP16 ONNX (`onnxconverter-common` / `onnxruntime.transformers`) | 3× faster per chunk, but the converted graph is invalid: Level3 load fails on fp16 `Range`/`Cast`; Level1 loads but emits NaN on real input | fp16 WebGPU chunk warm 308 ms vs fp32 908 ms; output NaN |
| dynamic batch (header-only `dim_param`) | WebGPU rejects batch>1 with a Softmax bind-group validation error; CPU batch scales linearly | CPU ORT 1/2/3 chunks: 2 955 / 6 350 / 9 271 ms |
| full-track RAM stems | 4 × 6 min f32 ≈ 2 GB per track, no seek support | arithmetic |
| per-chunk resample | resetting resampler state at every boundary injects edge transients | quality risk; whole-track resample kept |
| cache without mixdown (4 streams) | saves ~20% disk but still duplicates; superseded by live | not pursued |
| separate live/generate locks | per-chunk session acquisition is simpler and lets them interleave | offline unchanged in A/B |

## Decisions made alone

1. **That HTDemucs version was opportunistic**: it started only when the model
   artifact was already cached (no download) and a non-CPU EP was compiled.
   CPU-only builds skipped it so separation could not compete with audio
   rendering.
2. **That version started live for every uncached deck load** (no setting).
   Cached stems stayed authoritative; an explicit Generate still wrote a
   persistent cache.
3. **Ring = 2^20 frames (23.8 s, 32 MiB/deck)** with a two-stride lead. The
   producer derives its lead from the ring capacity, so a smaller ring cannot
   wrap onto the reader (`pacing_never_crosses_capacity`).
4. **Session preload at engine start** when the model is cached: first live
   window 4.5 s → 0.86 s for a 3.5 s one-time background load.
5. **Grid-aligned epochs** plus one context chunk after a seek. Costs ~1 s of
   extra separation after a seek; preserves bit-identity with the cached grid.
6. **5 ms crossfade**, main-mix fallback outside coverage. The four stems sum
   back to the mix, so the transition is nearly transparent.

## Review findings and fixes

- **Ring capacity vs lead (P0)**: `MIN_CAPACITY_FRAMES` allowed a lead plus
  window larger than the ring. Fixed with `max_ahead_frames(capacity)` and a
  unit test.
- **Post-seek parity (P1)**: a re-epoch at an arbitrary frame used a different
  chunk grid. Fixed by anchoring to `frame - frame % CHUNK_STRIDE` and
  computing the context chunk; the ignored seek test asserts equality.
- **Producer lifecycle (P0/P1)**: the previous separator is stopped before
  every successful load; `attach_stems` closes a live ring; unload and restart
  drop the host handle. No overlapping rings or orphan threads.
- **Per-sample cost (P1)**: frame-major ring (one or two cache lines per frame),
  hoisted `floor`, per-block coverage snapshot, `blend == 1` early-out.

## Unverified items

- Flutter UI was not run on hardware; `stems_ready` reaches it through the
  existing tick `Updated` event. Engine, ring, producer, and host paths are
  covered by tests.
- Two decks simultaneously live was not benchmarked (GPU serializes; 32 MiB per
  deck).
- macOS/Windows execution providers were not exercised.
- CPU live is intentionally gated off; CPU offline was not re-measured (path
  unchanged).
- Non-44.1 kHz live tracks hold a full 44.1 kHz resampled copy (~85 MB/4 min,
  ~212 MB/10 min). Most tracks are 44.1/48 kHz.

## Gates

- `cargo fmt --check`: clean.
- `cargo clippy -D warnings` for `audio-core`, `analyzer-stems`, `engine-dsp`,
  `engine-core`, `host_flutter` (all targets): clean.
- Tests: 22 audio-core, 28 analyzer-stems unit (+1 ignored smoke), 153
  engine-dsp, engine-core suites, 52 host-flutter; all pass.
- Real-model ignored tests: 2/2 live parity pass (initial epoch + post-seek).
- `pnpm --dir apps/website build`: 46 pages built.
- Baseline suite at `d85d3a99`: `cargo test -p analyzer-stems` → 28 passed,
  0 failed, 1 ignored (the model-download smoke).

## Reproduce

```bash
cd crates
cargo build --release -p analyzer-stems --example bench_split

# offline, 120 s, cold + warm in one process
LD_LIBRARY_PATH=target/release:target/release/examples \
  ./target/release/examples/bench_split \
  --audio "../samples/Z8phyR - Nameless Elegy (Second Mix) (Mastered with Aurora at 57pct).wav" \
  --seconds 120 --models-root /tmp/mixar-stems-bench/models --repeat 2

# live, preloaded session
LD_LIBRARY_PATH=target/release:target/release/examples \
  ./target/release/examples/bench_split ... --live --preload

# parity (needs the model on disk)
MIXAR_STEMS_MODEL_DIR=/tmp/mixar-stems-bench/models MIXAR_STEMS_ORT_EP=webgpu \
  LD_LIBRARY_PATH=target/release \
  cargo test --release -p analyzer-stems --test live_split_matches_offline -- --ignored
```

## Android devices: StemgenRT execution providers (2026-11-06)

ONNX Runtime 1.31 from `com.microsoft.onnxruntime:onnxruntime-android` loaded
through `ort`'s `load-dynamic`. Instrument: `examples/live_ep_bench.rs`
(release; mirrors the live session's thread settings), 300 hops of
`stemgenrt.onnx` (sha256 `0a49388d…`), 10-hop warm-up, zeroed input. Budget per
hop is 128 / 44 100 = 2.90 ms.

### Android build prerequisites and push layout (2026-12-15)

Before the first build, run `mise run rust-patch` (the task in `mise.toml`)
or `bash scripts/patch-crates.sh` from the repository root. Run it again after
`cargo clean` to restore the patched CPAL source.

The Android examples build against Android NDK 28.2.13676358
(`ANDROID_HOME`, defaulting to `$HOME/Android/sdk`) with the API 29 aarch64
clang linker and C/AR toolchain:

```bash
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/sdk}"
export NDK_BIN="$ANDROID_HOME/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin"
export CC_aarch64_linux_android="$NDK_BIN/aarch64-linux-android29-clang"
export AR_aarch64_linux_android="$NDK_BIN/llvm-ar"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$NDK_BIN/aarch64-linux-android29-clang"
```

Set these before the `cargo build --target aarch64-linux-android` commands
below. The `bench_split_new` run also pushed the fixture audio, model, and
ONNX Runtime library alongside the binary:

```bash
adb push crates/target/aarch64-linux-android/release/examples/bench_split /data/local/tmp/bench_split_new
adb push /path/to/bench30.wav /data/local/tmp/bench30.wav
adb shell mkdir -p /data/local/tmp/models
adb push ~/.local/share/top.mixar.app/models/scnet_int8_v1-98228931.onnx /data/local/tmp/models/
adb push /path/to/libonnxruntime.so /data/local/tmp/libonnxruntime.so
```

| device | NNAPI | XNNPACK | CPU |
|---|---|---|---|
| Samsung Galaxy Tab S6 Lite (LTE) (`SM-P619`; serial `RX2W6001FBF`) | 219.61 ms · 0.01× | 10.97 ms · 0.26× | 11.30 ms · 0.26× |
| Galaxy S23 (`SM-S911B`) | 64.8–71.4 ms · 0.04× | 3.2–3.9 ms · 0.74–0.91× | 3.2–3.7 ms · 0.78–0.90× |

The earlier "unknown Galaxy (`RX2W6001FBF`)" is identified (2026-12-15) as
Samsung Galaxy Tab S6 Lite (LTE) (`SM-P619`): Android 14 / API 34,
`arm64-v8a`, SoC `SM7125`, product `gta4xlvexx`, device `gta4xlve`, build
`UP1A.231005.007.P619XXSACYE1`.

### Current-head rerun on the SM-P619 (2026-12-15)

Release `live_ep_bench` built from the Wave 4 head and pushed as
`live_ep_bench_new`; 300 timed hops after 10-hop warm-up, zeroed input, local
`libonnxruntime.so` (sha256 `8005a741…`) and `stemgenrt.onnx` (sha256
`0a49388dd2a47986ab9a161c8764c22853b4d601c188ac052eb530f076d513c7`).
`threads` is the live-path thread count the bench chose for that EP.

| EP | threads | avg ms | p50 ms | p95 ms | realtime (avg) |
|---|---:|---:|---:|---:|---:|
| NNAPI | 3 | 212.42 | 211.49 | 241.43 | 0.01× |
| XNNPACK | 1 | 10.19 | 10.18 | 10.39 | 0.28× |
| CPU | 3 | 11.01 | 10.85 | 12.07 | 0.26× |

This reproduces the 2026-11-06 row within noise: CPU/XNNPACK remain ~10–11 ms
per hop (0.26–0.28× realtime), far below the 1× budget; reaching the
single-deck 1.5× target would require roughly 5–6× the observed CPU/XNNPACK
throughput. NNAPI is ~20× slower at 212 ms (0.01×). The live cascade remains
CPU-only.

Reproduce:

```bash
cd crates
cargo build --release -p analyzer-stems --target aarch64-linux-android --example live_ep_bench
adb push target/aarch64-linux-android/release/examples/live_ep_bench /data/local/tmp/live_ep_bench_new
adb shell 'chmod +x /data/local/tmp/live_ep_bench_new; \
  ORT_DYLIB_PATH=/data/local/tmp/libonnxruntime.so \
  /data/local/tmp/live_ep_bench_new /data/local/tmp/stemgenrt.onnx 300'
```

### SCNet int8 offline CPU on the SM-P619 (2026-12-15)

Current-head `bench_split` pushed as `bench_split_new`, one rep each on
`/data/local/tmp/bench30.wav` (30 s, sha256 `2109c9cb…`), local
`scnet_int8_v1-98228931.onnx` (sha256
`98228931494151762a1c4ab1ec7899a894b1f81fd4a509921a9d2f9bacc50845`),
`--threads 4`, CPU EP. Chunk latencies are printed `chunk_ms`.

| overlap | chunks | wall s | speed | chunk p50 s | chunk p95 s |
|---:|---:|---:|---:|---:|---:|
| 75% | 17 | 242.45 | 0.124× | 14.23 | 16.28 |
| 50% | 8 | 108.85 | 0.276× | 13.43 | 14.72 |

50% is 2.23× faster than 75% on device too (matching the ~2× desktop stride
gain), but both are far below live demand: even 0.276× is 3.6× slower than
1× realtime and ~11× short of the 3× two-deck demand. SCNet stays offline-only
on this device; no live SCNet producer is justified here.

Reproduce:

```bash
adb shell 'ORT_DYLIB_PATH=/data/local/tmp/libonnxruntime.so \
  /data/local/tmp/bench_split_new --audio /data/local/tmp/bench30.wav \
  --seconds 30 --models-root /data/local/tmp/models --model scnet_int8_v1 \
  --scnet-overlap 75 --experiment E02.6 --label android-sm-p619-75 \
  --device SM-P619 --threads 4'
# repeat with --scnet-overlap 50 --label android-sm-p619-50
```

Steady state on the S23 after repeated runs: CPU ≈ 3.6 ms (0.80×), XNNPACK
≈ 3.9 ms (0.74×). CPU thread sweep there (300 hops): 1 → 4.48 ms, 2 → 4.23,
3 → 4.05, 4 → 4.20, 6 → 4.23, 8 → 8.98; the live path's half-cores-clamped-to-4
is the right preset.

Probing every EP type against the Microsoft AAR (`live_ep_bench` prints each
one): `nnapi`, `xnnpack` and `cpu` are `available=true`; `acl`, `qnn`, `tvm`
and `azure` are `available=false` — that binary does not contain them. The
bench harness probes at runtime, so dropping in a custom ONNX Runtime build
makes those rows run without code changes. QNN needs the Qualcomm AI Engine
Direct SDK, TVM needs a built TVM runtime, and Azure needs an Azure ML endpoint;
ACL is the only one buildable from open sources alone.

NNAPI partitions almost nothing of this graph and pays per-hop copy cost, so it
is ~18–20× slower than CPU on both devices, and QNN ranges from 4× to 24×
slower; the live producer therefore uses CPU only. Android stem generation
(offline) is CPU-only too, by product decision: the same accelerators are the
only alternatives and none measured faster. A forced EP still works for
experiments via `MIXAR_STEMS_ORT_EP` or the `debug.mixar.stems_ep` system
property. Even at 0.8–0.98× the producer cannot sustain playback: the pacing
window is ~11.9 s, so a fully pre-buffered start covers roughly a minute of
playback before the deck falls back to the dry mix. The producer logs
`StemgenRT live: producer is slower than realtime ep=… avg_hop_ms=… realtime=…`
when that happens.

Reproduce:

```bash
cd crates
cargo build --release -p analyzer-stems --target aarch64-linux-android --example live_ep_bench
adb push target/aarch64-linux-android/release/examples/live_ep_bench /data/local/tmp/
adb push libonnxruntime.so stemgenrt.onnx /data/local/tmp/
adb shell ORT_DYLIB_PATH=/data/local/tmp/libonnxruntime.so \
  /data/local/tmp/live_ep_bench /data/local/tmp/stemgenrt.onnx 300
# optional thread override: ... /data/local/tmp/stemgenrt.onnx 300 4
```

## QNN (Qualcomm HTP) on the S23 (2026-11-07)

Built ONNX Runtime v1.31.0 for Android arm64 with
`--use_qnn=static_lib --qnn_home <QAIRT 2.51.0.260929> --use_xnnpack`, loaded
through `ort`'s `load-dynamic`. NNAPI had to be dropped from that build: its
provider archive and QNN's both define `NodeAttrHelper`, so the shared library
fails to link with duplicate symbols.

| EP | avg hop | realtime factor |
|---|---|---|
| QNN, default options | 71.46 ms | 0.04× |
| QNN, `MIXAR_QNN_PERF=burst` | 13.34 ms | 0.22× |
| QNN, fp16 + high performance | 42.43 ms | 0.07× |
| XNNPACK (same lib) | 3.17 ms | 0.91× |
| CPU (same lib) | 2.96–3.00 ms | 0.96–0.98× |

QNN/HTP is 4–24× slower than CPU here, depending on performance mode: the
streaming graph partitions poorly and per-hop dispatch dominates, so HTP is not
in the live cascade. Offline conv-heavy models (HTDemucs/SCNet) were not
measured on HTP. Runtime wiring: `LD_LIBRARY_PATH` and `ADSP_LIBRARY_PATH` must
contain the QNN libraries and `libQnnHtpV73Skel.so`; the app declares
`libcdsprpc.so` via `<uses-native-library>` and sets `ADSP_LIBRARY_PATH` to its
native library dir.

Reproduce:

```bash
# QAIRT 2.51 unpacked at /path/qairt/2.51.0.260929, ORT v1.31.0 checkout
./build.sh --android --config Release --android_abi arm64-v8a --android_api 29 \
  --build_shared_lib --parallel --skip_tests --cmake_generator Ninja \
  --android_ndk_path "$ANDROID_NDK" \
  --use_qnn=static_lib --qnn_home /path/qairt/2.51.0.260929 --use_xnnpack
adb push libonnxruntime.so libQnnHtp.so libQnnHtpPrepare.so libQnnSystem.so \
  libQnnHtpV73Stub.so libQnnHtpV73Skel.so stemgenrt.onnx live_ep_bench /data/local/tmp/
adb shell "cd /data/local/tmp && LD_LIBRARY_PATH=/data/local/tmp \
  ADSP_LIBRARY_PATH=/data/local/tmp ORT_DYLIB_PATH=/data/local/tmp/libonnxruntime.so \
  ./live_ep_bench ./stemgenrt.onnx 300"
```

## E09 desktop HTDemucs live/offline CPU vs WebGPU (2026-12-15)

Host: Ryzen 7 5700X, 8 cores / 16 logical CPUs, x86-64, RTX 3060 Ti 8 GB
(driver 595.112.07), Linux, ONNX
Runtime 1.31.0 via `ort` 2.0.0-rc.14, release `bench_split` built with
`--features webgpu`. Model `htdemucs_mixxx_v1` (sha256
`db37d1314ac1e1051e7978d25ef45b3f1d3f43c837678752f592c0f2deca752d`); audio:
first 30 s of the Z8phyR sample (source sha256
`ff13781587abef482efaea08b53ddbe5bd545c33921617ef477f394edaea4aac`). Live
command: `--live --preload`, one deck, `MIXAR_STEMS_ORT_EP=cpu|webgpu`,
`--model htdemucs_mixxx_v1`.

### Live producer, 3 reps (`--live --preload`)

| rep | EP | speed | preload ms | first_ready ms | peak RSS MiB |
|---:|---|---:|---:|---:|---:|
| 1 | cpu | 1.02× | 6447 | 5152 | 3015 |
| 2 | cpu | 1.01× | 5798 | 4959 | 3097 |
| 3 | cpu | 1.01× | 6380 | 5067 | 3020 |
| 1 | webgpu | 4.71× | 4472 | 1140 | 903 |
| 2 | webgpu | 4.60× | 4357 | 1168 | 933 |
| 3 | webgpu | 4.73× | 5072 | 1007 | 913 |

WebGPU sustains 4.60–4.73× live (about 4.6× CPU's 1.01–1.02×), preloads in
4.36–5.07 s, and publishes its first live window in 1.01–1.17 s; CPU's first
window is 4.96–5.15 s (preload 5.8–6.4 s). The first exploratory single rep
measured CPU 1.58× / first 3.10 s and WebGPU 4.98× / first 0.97 s, same
direction; the 3-rep values above are the recorded baseline. The live
benchmark measures ring coverage and timing only, not NaN/Inf; all live runs
completed the 30 s track. WebGPU also cut peak RSS from ~3.0 GiB to ~0.9 GiB.

### Offline baseline, single rep (`--seconds 30`)

| EP | wall s | speed | chunks | chunk p50 ms | chunk p95 ms |
|---|---:|---:|---:|---:|---:|
| cpu | 20.21 | 1.484× | 6 | 3290 | 3629 |
| webgpu | 5.92 | 5.071× | 6 | 966 | 1031 |

### CPU vs WebGPU output parity and qualification decision

A 10 s offline CPU/WebGPU dump comparison (`--dump`, same model/audio) gave
finite outputs with identical peaks to 4 decimals; max absolute sample
difference was 9.4e-6 / 1.4e-6 / 6.8e-6 / 1.7e-6 across the four stems, and
the per-stem SHA-256 hashes differ (CPU `stem0 cea827f1…` vs WebGPU
`21fbfab1…`). These finite and sample-difference observations apply only to
those 10 s offline dumps, not the live runs; do not claim byte parity between
CPU and WebGPU or extrapolate the offline comparison to live output.

**E09 qualification: candidate optional desktop GPU live path; no app wiring
this wave.** WebGPU meets sustained live throughput with a ~4.6× speedup over
CPU and a plausible memory footprint. All three WebGPU first-window
measurements missed the proposed ≤1 s warm target (1.01–1.17 s across 3 reps),
and CPU (~5 s, ~1×) does not qualify as a live path. This is desktop-only
evidence: it does not
change the Android CPU-only cascade, and enabling a desktop GPU path in the
app requires a live-model/EP selector and product decision in a later wave.

Reproduce:

```bash
cd crates
cargo build --release -p analyzer-stems --features webgpu --example bench_split
WAV="../samples/Z8phyR - Nameless Elegy (Second Mix) (Mastered with Aurora at 57pct).wav"
for rep in 1 2 3; do for ep in cpu webgpu; do
  MIXAR_STEMS_ORT_EP=$ep LD_LIBRARY_PATH=target/release:target/release/examples \
    target/release/examples/bench_split --audio "$WAV" --seconds 30 \
    --model htdemucs_mixxx_v1 --live --preload --repeat 1 \
    --jsonl /tmp/e09-live.jsonl --experiment E09 --label "live-$ep-$rep"
done; done
for ep in cpu webgpu; do
  MIXAR_STEMS_ORT_EP=$ep LD_LIBRARY_PATH=target/release:target/release/examples \
    target/release/examples/bench_split --audio "$WAV" --seconds 30 \
    --model htdemucs_mixxx_v1 --repeat 1 \
    --jsonl /tmp/e09-offline.jsonl --experiment E09 --label "offline-$ep"
done
```

## E12 desktop CPU sweep and decision (2026-12-14)

Host: Linux x64, ONNX Runtime 1.31.0 via `ort` 2.0.0-rc.14, local
`stemgenrt_v1-0a49388d.onnx` (sha256
`0a49388dd2a47986ab9a161c8764c22853b4d601c188ac052eb530f076d513c7`), release
build (`opt-level=3`, LTO, shared target). Run of 1000 timed hops after 10
warm-up hops, 3 reps per thread count. The desktop live cascade on this host
reports `["cpu"]` only, so `cpu` is the only EP label swept (no Android device
or non-CPU EP available here). Budget per hop is 128 / 44 100 = 2.90 ms.
`p50`/`p95` are hop latencies; `realtime` is 2.90 ms divided by latency.

### Desktop final sweep — `live_ep_bench <model> 1000 <threads>` (pin `e389b309`)

| threads | rep | avg ms | p50 ms | p95 ms | realtime (avg) | realtime p50 | realtime p95 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 1 | 2.85 | 2.79 | 3.57 | 1.02 | 1.04 | 0.81 |
| 1 | 2 | 2.84 | 2.75 | 3.53 | 1.02 | 1.05 | 0.82 |
| 1 | 3 | 2.74 | 2.72 | 3.22 | 1.06 | 1.07 | 0.90 |
| 2 | 1 | 2.72 | 2.68 | 3.20 | 1.07 | 1.08 | 0.91 |
| 2 | 2 | 2.73 | 2.67 | 3.23 | 1.07 | 1.09 | 0.90 |
| 2 | 3 | 2.74 | 2.70 | 3.22 | 1.06 | 1.07 | 0.90 |
| 4 | 1 | 2.68 | 2.65 | 3.15 | 1.08 | 1.10 | 0.92 |
| 4 | 2 | 2.75 | 2.67 | 3.34 | 1.06 | 1.09 | 0.87 |
| 4 | 3 | 2.68 | 2.64 | 3.17 | 1.08 | 1.10 | 0.91 |

Median p95 across reps: 3.53 ms (1 thread), 3.22 ms (2 threads),
3.17 ms (4 threads). Two threads trails four by ~1.6% on median p95 (and ~1%;
three reps overlap), well inside the ±3% host noise and far below the >5%
threshold; four is already the `live_intra_threads()` default on this
8-core/16-thread host (half cores clamped to 4). Four improves median p95 over one thread by
~10% (3.53 → 3.17 ms), but no count beats the four-thread default by >5%, so
`live_intra_threads()` is left unchanged.

### Final stage breakdown summary — `--profile` (pin `e389b309`)

Full production hop via shared `LiveHopSession::run_profiled` plus scratch-ring
publish, per-hop averages in ms (3 reps; ranges shown because run-to-run host
noise dominates the sub-0.01 ms stages). Same host, ONNX Runtime 1.31.0, model
sha256 `0a49388d…`, release build as above; threads 1, 2, 4:

| threads | construct | run (ORT) | extract | copy | publish | p50 ms | p95 ms |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 0.003 | 2.705–2.812 | 0.000 | 0.005–0.006 | 0.006 | 2.70–2.77 | 3.19–3.43 |
| 2 | 0.002–0.003 | 2.676–2.765 | 0.000 | 0.006 | 0.006 | 2.65–2.72 | 3.15–3.32 |
| 4 | 0.003 | 2.674–2.700 | 0.000 | 0.006 | 0.006 | 2.64–2.69 | 3.19–3.20 |

### Pre-change full-hop stage profile — `--profile` (pin `a205739d`)

Comparable pre-change measurement: the then-current owned-clone/`format!` hop
driven through a temporary mirror profiler in the example (same host, ONNX
Runtime 1.31.0, model sha256 `0a49388d…`, 1000 timed hops after 10 warm-up,
zeroed input, scratch-ring publish timed around the hop). Per-hop averages in
ms, 3 reps; threads 1 and 4 only were profiled pre-change:

| threads | construct | run (ORT) | extract | copy | publish | p50 ms | p95 ms |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 0.010–0.013 | 2.733–3.193 | 0.000 | 0.008–0.010 | 0.006–0.007 | 2.70–2.93 | 3.34–5.06 |
| 4 | 0.010–0.011 | 2.637–2.845 | 0.000 | 0.008 | 0.006–0.007 | 2.59–2.79 | 3.13–3.75 |

ORT `Session::run` is ~97–99% of the hop. The Task 1 borrowing/precomputed-name
optimization reduced the typical (median-rep) non-`run` stages from ~0.024 to
~0.014–0.015 ms/hop; across the table ranges, construct 0.010–0.013→0.002–0.003,
copy 0.008–0.010→0.005–0.006, publish 0.006–0.007→0.006, extract 0.000. This
does not move end-to-end latency beyond noise.

### Final hop cost and E12 decision

**Final hop cost: ~2.7 ms p50 / ~3.2 ms p95 per 128-frame hop on desktop CPU.
Measured realtime (avg) is 1.02–1.08× (p50 1.04–1.10×). Workload is one session
fed synthetic silence (zeroed input) — no deck or engine workload.**

**Single-deck 1.5× target: REJECTED on this host.** The measured 1.02–1.08×
realtime supports rejecting the spec's 1.5× single-deck target here. Both
before and after the Task 1 optimization, the hop remains ORT-CPU dominated
(~97–99% in `Session::run`), and global constraints forbid changing the
model/graph, adding dependencies, or enabling an EP outside the cascade (there
is none on this host beyond `cpu`). The optimization is kept as a small,
correct overhead reduction; the throughput goal is rejected on this host rather
than claimed.

**4× two-deck/engine aggregate gate: NOT MEASURED / NOT QUALIFIED here.** This
bench runs a single session fed synthetic silence with no deck/engine workload,
so this sweep makes no claim about the aggregate gate.

Reproduce (from the repo root, release build of the example):

```bash
# Materialize the CPAL [patch.crates-io] tree (needs cargo-patch-crate; mise install provides it).
bash scripts/patch-crates.sh

cd crates
export CARGO_TARGET_DIR=/path/to/shared/target
RUSTC_WRAPPER= cargo build --release -p analyzer-stems --example live_ep_bench
for t in 1 2 4; do
  for rep in 1 2 3; do
    "$CARGO_TARGET_DIR/release/examples/live_ep_bench" \
      ~/.local/share/top.mixar.app/models/stemgenrt_v1-0a49388d.onnx 1000 "$t"
    "$CARGO_TARGET_DIR/release/examples/live_ep_bench" \
      ~/.local/share/top.mixar.app/models/stemgenrt_v1-0a49388d.onnx 1000 "$t" --profile
  done
done
```

## E02.2 MUSDB18-HQ ground-truth evaluation (2026-12-15)

Host: Ryzen 7 5700X (`host-5700x`), 8 cores / 16 logical CPUs, x86-64, CPU EP,
ONNX Runtime 1.31.0 via `ort` 2.0.0-rc.14. Models: SCNet int8 `scnet_int8_v1` sha256
`98228931494151762a1c4ab1ec7899a894b1f81fd4a509921a9d2f9bacc50845`;
HTDemucs `htdemucs_mixxx_v1` sha256
`db37d1314ac1e1051e7978d25ef45b3f1d3f43c837678752f592c0f2deca752d`.
Evaluation audio: 10 MUSDB18-HQ test tracks, first 60 s of each mixture
(`~/.cache/musdb18hq/test`), 44.1 kHz stereo. The MUSDB18-HQ test split is
research-only and local-only: no audio, stems, dumps, or per-track local paths
are committed; only aggregate metrics and track names are reported here.
Head/tail windows are the first/last 11 s of each 60 s excerpt.

Per-track SDR (dB, overall 60 s), drums/bass/other/vocals:

| Track | SCNet 75 | SCNet 50 | HTDemucs |
|---|---|---|---|
| AM Contra - Heart Peripheral | 13.70 / -2.17 / 1.22 / 13.05 | 13.54 / -2.19 / 1.21 / 12.99 | 11.20 / -3.04 / 0.47 / 11.86 |
| Al James - Schoolboy Facination | 6.31 / 10.27 / 5.38 / 9.20 | 6.27 / 10.20 / 5.32 / 9.30 | 7.55 / 9.92 / 4.86 / 9.06 |
| Angels In Amplifiers - I'm Alright | 8.87 / 10.61 / 9.14 / 13.05 | 8.86 / 10.56 / 9.06 / 12.94 | 8.04 / 11.47 / 8.63 / 12.04 |
| Arise - Run Run Run | 0.59 / 8.47 / 3.64 / 15.61 | 0.23 / 8.88 / 3.60 / 15.49 | -4.04 / 12.78 / 0.92 / 11.98 |
| BKS - Bulldozer | 17.55 / 14.45 / 7.33 / 14.64 | 17.46 / 14.30 / 7.25 / 14.62 | 16.17 / 12.47 / 5.03 / 13.81 |
| BKS - Too Much | 11.75 / 15.10 / 7.25 / 14.67 | 11.68 / 14.99 / 7.19 / 14.62 | 11.61 / 15.04 / 6.58 / 13.69 |
| Ben Carrigan - We'll Talk About It All Tonight | 10.39 / 13.16 / 7.32 / 8.57 | 10.39 / 13.08 / 7.28 / 8.47 | 10.05 / 14.57 / 6.63 / 7.34 |
| Bobby Nobody - Stitch Up | 9.25 / 8.73 / 8.41 / 12.14 | 9.18 / 8.65 / 8.35 / 12.06 | 7.59 / 7.06 / 6.69 / 10.40 |
| Buitraker - Revo X | 18.07 / 14.65 / 7.77 / 10.24 | 18.17 / 14.48 / 7.81 / 10.28 | 17.26 / 14.26 / 7.08 / 8.98 |
| Carlos Gonzalez - A Place For Us | 12.02 / 11.79 / 10.65 / 11.92 | 11.79 / 11.39 / 10.55 / 11.82 | 10.16 / 9.05 / 9.73 / 11.20 |

Per-stem median SDR (dB), 10 tracks:

| Model | drums | bass | other | vocals |
|---|---:|---:|---:|---:|
| HTDemucs | 10.10 | 11.97 | 6.61 | 11.53 |
| SCNet 75% | 11.07 | 11.20 | 7.33 | 12.59 |
| SCNet 50% | 11.03 | 10.98 | 7.27 | 12.50 |

Paired 50-vs-75 deltas (`50 - 75`, matched 10 tracks): medians drums
-0.06 dB, bass -0.08 dB, other -0.06 dB, vocals -0.07 dB; median worst-stem
delta -0.06 dB. The summary's `max_drop_db` is the largest per-track/stem
loss (~0.4 dB, bass on Carlos Gonzalez; rounded table values differ by 0.40).
Worst single-track drops: drums -0.36 dB (Arise), bass -0.39 dB (Carlos
Gonzalez), other -0.10 dB (Carlos Gonzalez), vocals -0.12 dB (Arise). Zero
tracks had any stem drop worse than -1 dB.

Head/tail (11 s) medians were similar between SCNet 50% and 75%: drums head
11.20 vs 11.14, tail 9.65 vs 9.65; bass head 4.27 vs 3.71, tail 11.70 vs 11.52;
other head 11.28 vs 11.33, tail 6.10 vs 6.18; vocals head -10.12 vs -9.91,
tail 11.42 vs 11.51 dB. HTDemucs head/tail medians: drums 10.55/8.58, bass
6.78/11.55, other 10.70/4.63, vocals 0.77/10.16 dB.

**Gate decision: PASS → Fast (50%) becomes the SCNet default.** Every stem's
paired median SDR loss is well under 1 dB (worst -0.08 dB), worst single-track
loss is documented at -0.39 dB, and no track/stem drops ≤ -1 dB. The cache
identity rule keeps the 75% legacy backend id `scnet_int8_v1` (existing 75%
caches stay valid) and uses `scnet_int8_v1@50` for the new 50% default.

Exact commands used (run from repo root; `$MUSDB` is
`~/.cache/musdb18hq/test`, models are under
`~/.local/share/top.mixar.app/models`, and outputs go to a fresh directory).
The recorded rows carry `git_sha: null` because no revision was passed; the
commands below pass `--git-sha "$(git rev-parse HEAD)"` so future runs record
the build revision. `MIXAR_STEMS_ORT_EP=cpu` forces the CPU EP explicitly.

```bash
MUSDB="$HOME/.cache/musdb18hq/test"
OUT="$(mktemp -d /tmp/musdb-eval.XXXXXX)"
export MIXAR_STEMS_ORT_EP=cpu
(cd crates && cargo build --release -p analyzer-stems --example bench_split)

for track_dir in "$MUSDB"/*; do
  [ -d "$track_dir" ] || continue
  track="${track_dir##*/}"
  for variant in scnet75 scnet50 htdemucs; do
    case "$variant" in
      scnet75) model=scnet_int8_v1; overlap=(--scnet-overlap 75) ;;
      scnet50) model=scnet_int8_v1; overlap=(--scnet-overlap 50) ;;
      htdemucs) model=htdemucs_mixxx_v1; overlap=() ;;
    esac
    LD_LIBRARY_PATH=crates/target/release:crates/target/release/examples \
      crates/target/release/examples/bench_split \
      --audio "$MUSDB/$track/mixture.wav" --seconds 60 \
      --models-root "$HOME/.local/share/top.mixar.app/models" \
      --model "$model" "${overlap[@]}" \
      --git-sha "$(git rev-parse HEAD)" \
      --dump "$OUT/dumps/$variant/$track" \
      --jsonl "$OUT/bench.jsonl" --experiment E02.2 \
      --label "$variant-$track"
  done

  # Ground-truth comparison (per dump/track):
  for variant in scnet75 scnet50 htdemucs; do
    (cd tools/stem-analysis && uv run python -m stem_analysis.ground_truth \
      --dump "$OUT/dumps/$variant/$track" \
      --gt-dir "$MUSDB/$track" --head-seconds 11 \
      --track "$track" --jsonl "$OUT/gt.jsonl")
  done
done

# Summary and paired deltas:
(cd tools/stem-analysis && uv run python -m stem_analysis.ground_truth_summary \
  --jsonl "$OUT/gt.jsonl" --out "$OUT/summary.json")

# Head/tail medians and worst per-track/stem drop (summary only reports
# overall SDR/SI-SNR):
(cd tools/stem-analysis && uv run python - "$OUT/gt.jsonl" <<'PY'
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path

NI = ("drums", "bass", "other", "vocals")
rows = [
    json.loads(line)
    for line in Path(sys.argv[1]).read_text().splitlines()
    if line.strip()
]


def median(values):
    values = [value for value in values if value is not None]
    return None if not values else round(statistics.median(values), 3)


groups = defaultdict(list)
for row in rows:
    groups[(row["model"], row["overlap_percent"])].append(row)
for (model, overlap), group in sorted(
    groups.items(), key=lambda item: (str(item[0][0]), item[0][1] or -1)
):
    for name in NI:
        head = median([row["stems"][name].get("head_sdr_db") for row in group])
        tail = median([row["stems"][name].get("tail_sdr_db") for row in group])
        print(f"{model} overlap={overlap} {name} head={head} tail={tail}")

by_track = defaultdict(dict)
for row in rows:
    if row.get("overlap_percent") is not None:
        by_track[(row["model"], row["ep"], row["track"])][row["overlap_percent"]] = row
losses = []
for (model, ep, track), overlaps in by_track.items():
    if 50 in overlaps and 75 in overlaps:
        low, high = overlaps[50]["stems"], overlaps[75]["stems"]
        for name in NI:
            low_value, high_value = low[name]["sdr_db"], high[name]["sdr_db"]
            if low_value is not None and high_value is not None:
                losses.append((high_value - low_value, model, ep, track, name))
if losses:
    print("worst per-track/stem drop (75-50):", max(losses))
PY
)
```

## E13 StemgenRT multi-hop unroll block-size sweep and decision (2026-12-16)

Host: Ryzen 7 5700X, 8 cores / 16 logical CPUs, x86-64, Linux, ONNX Runtime
1.31.0 via `ort` 2.0.0-rc.14, release `live_ep_bench` built from the Wave 5
head plus the final-review fixes (dependency-free wire-level ONNX transform).
Model `stemgenrt_v1-0a49388d.onnx` (sha256
`0a49388dd2a47986ab9a161c8764c22853b4d601c188ac052eb530f076d513c7`), zeroed
input, 1000 requested timed hops after a requested 10-hop warm-up, 4 intra-op
threads on desktop CPU. Budget per hop is 128 / 44 100 = 2.90 ms. `--block-hops
N` unrolls the pinned graph in memory at session load into a static N-hop graph
(same weights, no derived artifact); per-hop cost is `block_ms / N`.

The runner rounds warm-up and timed hops up to whole blocks, so executed timed
hops are `ceil(1000 / N) * N`: 1000 for N=1/4/8, 1008 for N=16, and 1024 for
N=32/64 (warm-up likewise rounds to blocks: 10/12 hops for N=1/4, 16–64 hops for
N≥8). Tables below report per-hop averages from those executed hops; p50/p95
are per-block times divided by N, **not** time to first ready block. Every row
is a single sweep with no run-to-run noise band, so small differences are
tentative.

### Desktop sweep — `live_ep_bench model 1000 4 --block-hops N`

| N hops/block | avg ms/hop | p50 ms | p95 ms | realtime p50 | realtime p95 | realtime (avg) |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 2.66 | 2.70 | 3.09 | 1.07× | 0.94× | 1.09× |
| 4 | 2.65 | 2.67 | 3.08 | 1.09× | 0.94× | 1.09× |
| 8 | 2.39 | 2.43 | 2.55 | 1.20× | 1.14× | 1.22× |
| 16 | 2.42 | 2.44 | 2.68 | 1.19× | 1.08× | 1.20× |
| 32 | 2.35 | 2.30 | 2.67 | 1.26× | 1.09× | 1.23× |
| 64 | 2.30 | 2.31 | 2.57 | 1.26× | 1.13× | 1.26× |

N=8 cuts per-hop cost ~10% versus N=1 and tightens p95 (3.09 → 2.55 ms) in
this single sweep. Beyond N=8, larger blocks did not improve desktop p95 over
N=8: N=16/32 measured 2.68/2.67 ms and N=64 2.57 ms versus N=8's 2.55 ms, while
per-hop average stays flat within single-sweep variation; the ~10% desktop CPU
gain at N=8 is the meaningful step. No noise band was measured.

### SM-P619 (Galaxy Tab S6 Lite LTE) sweep — default threads

Device `SM-P619`, Android 14 / API 34, `arm64-v8a`, local `libonnxruntime.so`
(sha256 `8005a741…`) and `stemgenrt.onnx` (sha256 `0a49388d…`), 300 requested
timed hops after warm-up, zeroed input. `avg ms` is per hop; realtime is p50/p95
where shown, otherwise avg. N=16/32 were not completed (the sweep timed out
after 600 s while N=16 was running) and N=64 was not run. Each row is labeled by
the requested provider from the production `execution_provider(label)` factory
(registration failures now surface via `error_on_failure` instead of silently
running CPU); node placement is not independently verified, and CPU is the
production live default (`preferred_live_ep_cascade` is CPU-only).

| N | EP | avg ms | p50 ms | p95 ms | realtime |
|---:|---|---:|---:|---:|---:|
| 1 | XNNPACK | 10.18 | 10.15 | 10.42 | 0.29× / 0.28× (p50/p95) |
| 1 | CPU | 10.89 | — | — | 0.27× / 0.26× (p50/p95) |
| 1 | NNAPI | 222.36 | — | — | 0.01× |
| 4 | XNNPACK | 9.60 | 9.51 | 10.12 | 0.31× / 0.29× (p50/p95) |
| 4 | CPU | 16.59 | — | — | noisy (not meaningful) |
| 4 | NNAPI | 207.48 | — | — | 0.01× |
| 8 | XNNPACK | 9.60 | 9.48 | 10.53 | 0.31× / 0.28× (p50/p95) |
| 8 | CPU | 9.82 | 9.78 | 10.04 | 0.30× / 0.29× (p50/p95) |
| 8 | NNAPI | 260.03 | — | — | 0.01× |

On device XNNPACK is the useful label: N=8 improves average hop latency ~6%
over N=1 (10.18 → 9.60 ms) but matches N=4's average (9.60 ms) and has worse
p95 than both N=1 (10.42 → 10.53 ms) and N=4 (10.12 ms); all stay at ~0.30×
realtime, still far below 1×. NNAPI remains ~20× slower; CPU N=4 was noisy.
Device N=16/32/64 were not measured (N=16 hit the 600 s sweep timeout, N=32
not reached, N=64 not run).

### Cold load and peak RSS (desktop, N=1 vs N=8)

Three fresh processes per N, `/usr/bin/time -f 'rss_kb=%M wall=%e'` around
`live_ep_bench <model> 10 4 --block-hops N` — process wall and peak RSS include
model read, in-memory unroll, ORT session build, and 10 timed hops, so this is
cold short-run cost, not an isolated incremental graph-build measurement.

| N hops/block | wall (10 hops, 3 runs) | peak RSS (3 runs) |
|---:|---:|---:|
| 1 | 0.31, 0.32, 0.31 s | 144 844–145 500 KiB (~142 MiB) |
| 8 | 1.46, 1.71, 1.57 s | 188 336–189 204 KiB (~184 MiB) |

N=8 adds ~1.15–1.40 s wall and ~42–43 MiB peak RSS over N=1 in this short run;
this load cost recurs on every session load (deck load / producer start).
Superseded loads now check the stop flag before/during unroll and ORT load and
drop the base ONNX bytes before committing the session. Android load/RSS were
not measured (no Android startup/RSS claim here; device qualification is
desktop-only for these load/RSS figures and unverified on Android).

### Graph build and session load cost (desktop, 10-hop wall, 4 threads)

| N hops/block | wall (10 hops) |
|---:|---:|
| 1 | 0.31 s |
| 8 | 1.69 s |
| 16 | 3.83 s |
| 32 | 10.24 s |

These are desktop short-run wall times for a 10-hop process (including model
read, in-memory unroll and ORT session build), not isolated incremental graph
cost. The earlier 1.69 s N=8 figure is comparable to 0.31 s at N=1 (the 3-run
cold measurement above likewise ranged 1.46–1.71 s vs 0.31–0.32 s), and the cost
recurs per session. N=64 was measured only in a separate full 1000-hop process
(~75 s, startup/load dominated), not as a 10-hop wall time.
The unroll is in memory from the downloaded base ONNX through a dependency-free
wire-level transform; no derived artifact is downloaded or stored. First-load
cost grows with N: N=8 adds over a second at session start, while N=16/32 add
multi-second load cost for no measured desktop p95 improvement over N=8.

### Parity, tests, and command

Runtime unroll parity: model-gated `multi_hop_parity_matches_sequential_single_hop_through_reset`
compares N=8 multi-hop execution against sequential single-hop over 24 hops
and after `reset()`, asserting output and state parity within ≤1e-6 on the
tested pinned model (not bitwise exact); the ignored model tests pass (7
passed). Fast parity/performance gates run with
`MIXAR_STEMGEN_MODEL=/path/to/stemgenrt.onnx` set for the model-gated ignored
tests; without it those tests return early, and the performance measurements
require the pinned model. `DEFAULT_STEMGEN_BLOCK_HOPS` remains 8 — no code
change.

Desktop reproduce:

```bash
cd crates
cargo build --release -p analyzer-stems --example live_ep_bench
for n in 1 4 8 16 32 64; do
  target/release/examples/live_ep_bench \
    "$HOME/.local/share/top.mixar.app/models/stemgenrt_v1-0a49388d.onnx" \
    1000 4 --block-hops "$n"
done
MIXAR_STEMGEN_MODEL="$HOME/.local/share/top.mixar.app/models/stemgenrt_v1-0a49388d.onnx" \
  cargo nextest run -p analyzer-stems --run-ignored=only
```

Android NDK build, push, and run:

```bash
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$HOME/Android/sdk/ndk/28.2.13676358}"
export NDK_BIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin"
export CC_aarch64_linux_android="$NDK_BIN/aarch64-linux-android29-clang"
export AR_aarch64_linux_android="$NDK_BIN/llvm-ar"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$NDK_BIN/aarch64-linux-android29-clang"
cd crates
cargo build --release -p analyzer-stems --target aarch64-linux-android --example live_ep_bench
adb push target/aarch64-linux-android/release/examples/live_ep_bench /data/local/tmp/live_ep_bench_new
adb push libonnxruntime.so stemgenrt.onnx /data/local/tmp/
# Only N=1/4/8 completed in the recorded sweep: N=16 timed out after 600 s,
# N=32 was not reached, and N=64 was not run. Android load/RSS were not measured.
for n in 1 4 8; do
  adb shell "ORT_DYLIB_PATH=/data/local/tmp/libonnxruntime.so \
    /data/local/tmp/live_ep_bench_new /data/local/tmp/stemgenrt.onnx 300 \
    --block-hops $n"
done
```

### Decision

**Keep `DEFAULT_STEMGEN_BLOCK_HOPS = 8`** (constant already 8; no runtime or
UI/env change). Desktop evidence supports N=8: in single sweeps without a noise
band it gives ~10% lower CPU average hop time than N=1, parity within ≤1e-6 on
the tested pinned model, and ~1.5–1.7 s desktop short-run wall (~0.31 s at
N=1; load cost recurs per session). Larger blocks did not improve desktop p95
over N=8; N=16/32 add multi-second startup/graph-session load (N=64's ~75 s
full-process run was startup dominated) with no justified throughput gain, and
device N=16/32/64 were not measured. On the SM-P619 XNNPACK sweep, N=8's
average matches N=4 and its p95 (10.53 ms) is worse than both N=1 (10.42 ms)
and N=4 (10.12 ms), so the device result does not show an N=8 p95 gain; the
keep decision is based on desktop results. Desktop load/RSS are measured;
Android load/RSS remain unverified. The unroll is transparent: dependency-free
in-memory wire-level transform, same weights, no manifest or storage change.

## Wave 6 — Android device matrix (2026-12-17)

Measure one- and two-deck StemgenRT throughput, a seek inference proxy, and
optional thermal behavior on an ARM64 device. Apply the CPAL patch described
above before you build. On the host, install `adb`, `flock`, and `python3`.
The driver builds the release `live_ep_bench` example with Android NDK
`28.2.13676358`. Set `ANDROID_HOME` (or `ANDROID_SDK_ROOT`) to the Android SDK
containing that NDK.

`ORT_DYLIB` can name a host library or a file on the device. The default
device path is `/data/local/tmp/libonnxruntime.so`. Pass the adb serial as
`[device]` or attach just one device. The driver locks the host output
directory and stages each run in its own `/data/local/tmp/mixar-matrix-*`
directory.

```bash
scripts/android-stem-matrix.sh <model.onnx> [device]
# Optional 20-minute thermal soak (wall-clock seconds, sampled every 30 s):
MIXAR_THERMAL_SECONDS=1200 scripts/android-stem-matrix.sh <model.onnx> [device]
```

The driver validates each scenario's single JSONL row before it appends the row
to `target/android-matrix/matrix.jsonl`. If transfer or validation fails, the
run stops and the uncollected row stays on the device. The bench rejects
invalid flags and unavailable requested EPs before it reads the model.

Scenario list (`--experiment E01.6`):

- CPU, 1 deck: threads 1/2/4 × block 1/8, 6000 hops each.
- XNNPACK, 1 deck: block 8, default threads, 6000 hops.
- CPU, 2 decks: threads 2/4 × block 8, 6000 hops per deck.
- XNNPACK, 2 decks: block 8, default threads, 6000 hops per deck.
- CPU, 1 deck seek proxy: threads 4, block 8, 2000 hops, 3 probes.
- Thermal: CPU, 2 decks, block 8, threads 4, `--seconds` with no hop cap.
  Set `MIXAR_THERMAL_SECONDS` to a value in `1..=3600`. The driver samples at
  launch and every 30 s while the bench runs. It writes
  `target/android-matrix/thermal-cpu-2deck-b8-t4-<seconds>s-<run-id>.csv`.
  Each thermal zone, battery reading and CPU frequency has its own column.
  `NA` means a reading is unavailable. A thermal row must have
  `stop_reason: "duration"` to be appended.

For direct benchmark runs, pass a hop count or let it default to 300.
With `--seconds`, the benchmark has no hop cap unless you pass one.
Use `--threads N` to set threads without a positional hop count.
`requested_hops` is the hop limit before rounding up to whole blocks, or
`null` when uncapped. `requested_seconds` is `null` for a hop-only run.
The benchmark lets an in-flight block finish at the deadline. The row reports
`stop_reason: "hops"` if any deck reaches its cap before the deadline.

The timed window starts after all decks warm up and ends when the last deck
stops timing. The top-level latency and realtime fields report the worst deck
for each metric. `timed_hops` is the minimum completed hop count across decks.
See `per_deck` for exact counts. `aggregate_realtime` divides the total source
seconds processed across all decks by this shared wall time.

The benchmark uses synthetic input and does not measure audio-callback
underruns. `realtime_p50` and `realtime_p95` are source seconds processed per
wall second. Compare them with the requested `source_speed` of 1.0 or 1.5.
`deadline_misses`, `deadline_misses_1_0x` and `deadline_misses_1_5x` count
timed blocks over the requested, 1.0× and 1.5× budgets, respectively. All
three counts use the same unpaced samples and sum misses across decks.

The single-deck `reset_replay_block_proxy` measures the model reset, the
production 2 s replay window rounded up to whole blocks, and one more block.
It omits the production ring reset and publication, so it does not measure
full seek recovery.

Each row records `experiment`, `device`, `git_sha`, and the SHA-256 of the
original model bytes in `model_sha256`. `ort_dylib_sha256` identifies the
Android runtime file from `ORT_DYLIB_PATH` if it is readable. `threads` and
`per_deck[].threads` report ORT intra-op threads per deck (one for XNNPACK).
`peak_rss_mib` is the process high-water mark. Use one EP per process for
memory comparisons. Do not commit audio or model artifacts.

### SM-P619 device matrix results (2026-12-17)

Device: Samsung Galaxy Tab S6 Lite (LTE), `SM-P619`, Android 14, `arm64-v8a`,
8 cores, 3.6 GB RAM (serial `RX2W6001FBF`). Model:
`stemgenrt_v1-0a49388d.onnx` (sha256 `0a49388d…`); ORT Android AAR runtime
sha256 `8005a741…`; commit `e418af37`. All rows use CPU unless marked
XNNPACK; `realtime_p95` and `aggregate_realtime` are source seconds per wall
second. All timed blocks missed both the 1.0× and 1.5× budgets in every row
(`deadline_misses == deadline_misses_1_0x == deadline_misses_1_5x`).

| scenario | block | timed hops | avg ms/hop | p95 ms/hop | realtime p95 | aggregate RT | peak RSS MiB |
|---|---:|---:|---:|---:|---:|---:|---:|
| CPU 1 deck, t1 | 1 | 6000 | 10.07 | 10.41 | 0.28× | 0.29× | 145 |
| CPU 1 deck, t1 | 8 | 6000 | 9.14 | 9.26 | 0.31× | 0.32× | 166 |
| CPU 1 deck, t2 | 1 | 6000 | 9.79 | 9.98 | 0.29× | 0.30× | 145 |
| CPU 1 deck, t2 | 8 | 6000 | 9.21 | 9.31 | 0.31× | 0.32× | 166 |
| CPU 1 deck, t4 | 1 | 6000 | 10.33 | 11.08 | 0.26× | 0.28× | 146 |
| CPU 1 deck, t4 | 8 | 6000 | 10.78 | 11.15 | 0.26× | 0.27× | 166 |
| XNNPACK 1 deck, t1 | 8 | 6000 | 10.62 | 10.79 | 0.27× | 0.27× | 345 |
| CPU 2 decks, t2 | 8 | 6000/deck | 17.60 (worst) | 33.91 | 0.086× | 0.33× | 238 |
| CPU 2 decks, t4 | 8 | 6000/deck | 21.56 (worst) | 26.84 | 0.108× | 0.27× | 238 |
| XNNPACK 2 decks, t1 | 8 | 6000/deck | 12.39 (worst) | 12.71 | 0.23× | 0.47× | 600 |

- **Qualification: not viable for live stems on this device.** One deck is
  ~0.26–0.32× realtime at 1× (and lower at 1.5×); two decks aggregate at most
  0.47×, far below the ≥4× gate. Peak process RSS is 145–600 MiB depending on
  EP/decks. Audio-callback underruns were not measured.
- **Seek proxy** (CPU 1 deck, t4, block 8, 3 probes, reset + production 2 s
  replay + one block; omits ring reset/publication): p50 **15 180 ms**, p95
  **19 199 ms**, versus the 2 s target. This is a proxy, not production seek
  recovery.
- **Thermal soak** (CPU 2 decks, block 8, t4, `MIXAR_THERMAL_SECONDS=1200`):
  the trace has 35 samples at 0–1151 s. Hottest thermal zones rose to
  **83.5 °C**; battery temperature 34.0 → 36.1 °C, current −209 → −991 mA,
  voltage 3.624 → 3.426 V; CPU `scaling_cur_freq` stayed at 1.843 GHz for the
  two big cores and 1.805 GHz for the rest. **No completed thermal JSONL row**:
  adb lost the device at 1151 s of 1200 s, before the row could be fetched; the
  trace is partial and `thermal.csv` was not appended to `matrix.jsonl`.
- **Offline SCNet** (prior same-device run, 2026-12-15, 30 s WAV, `--threads 4`,
  `scnet_int8_v1`, unchanged by Waves 5–6): 75 % overlap 242.45 s / **0.124×**,
  50 % overlap 108.85 s / **0.276×**; chunk p50 14.23 s / 13.43 s. SCNet stays
  offline-only on this device.
- Raw artifacts (not committed): `target/android-matrix/matrix.jsonl` and
  `target/android-matrix/thermal-cpu-2deck-b8-t4-1200s-kQvMxn8O.csv`.

## E09 desktop HTDemucs GPU live profile (2026-12-16)

Optional desktop WebGPU Realtime Stems backend wired behind the per-model
setting and benchmark gate. StemgenRT remains the default CPU live model and
the Android cascade unchanged; offline HTDemucs/SCNet generation, cache
identity, and `.stem.mp4` format are untouched.

Environment: Linux x86-64, Ryzen 7 5700X, RTX 3060 Ti, local cached model
`htdemucs_mixxx_v1-db37d131.onnx` (304,413,278 bytes) under
`/home/geovanni/.local/share/top.mixar.app/models`, ORT 2.0.0-rc.14 WebGPU EP,
`RUSTC_WRAPPER=''`, `scripts/patch-crates.sh` applied. `MIXAR_STEMS_ORT_EP=webgpu`
was set for the bench; `--features webgpu` was used for analyzer-stems tests.
The only runtime chatter besides test output was WebGPU's
`maxDynamicUniformBuffersPerPipelineLayout` / `maxDynamicStorageBuffersPerPipelineLayout`
clamp warnings. All runs below passed; no CPU fallback was timed or used.

### Real-model ignored tests

```bash
MIXAR_STEMS_MODEL_DIR=/home/geovanni/.local/share/top.mixar.app/models \
RUSTC_WRAPPER='' cargo nextest run -p analyzer-stems \
  --manifest-path crates/Cargo.toml --features webgpu \
  --test htdemucs_live_probe --run-ignored=only --no-capture

MIXAR_STEMS_MODEL_DIR=/home/geovanni/.local/share/top.mixar.app/models \
RUSTC_WRAPPER='' cargo nextest run -p analyzer-stems \
  --manifest-path crates/Cargo.toml --features webgpu \
  --test live_split_matches_offline --run-ignored=only --no-capture
```

| test | result | wall |
|---|---|---|
| `htdemucs_live_probe_reports_webgpu` | pass (EP asserted `webgpu`, finite positive timings) | 5.45 s |
| `live_windows_match_offline_split` | pass (live ring bit-identical to offline, initial window) | 9.54 s |
| `live_seek_uses_offline_chunk_grid` | pass (post-seek epoch bit-identical to offline) | 19.31 s |

The probe test asserts invariants without printing timings; the same
`benchmark_htdemucs_live(weights, 4, None)` measured with a throwaway example
(removed after the run):

```text
ep=webgpu windows=4 first_ready_ms=917.4 avg_window_ms=914.3 realtime_x=6.398
```

### Sustained live benchmark (release, session preloaded)

```bash
cd crates && cargo build --release -p analyzer-stems --manifest-path Cargo.toml \
  --features webgpu --example bench_split
LD_LIBRARY_PATH=target/release:target/release/examples MIXAR_STEMS_ORT_EP=webgpu \
  ./target/release/examples/bench_split \
  --audio "../samples/Z8phyR - Nameless Elegy (Second Mix) (Mastered with Aurora at 57pct).wav" \
  --models-root /home/geovanni/.local/share/top.mixar.app/models \
  --live --preload --seconds 120 --experiment E09 \
  --label e09-htdemucs-webgpu-live --device "RTX 3060 Ti"
```

```text
audio=... duration_s=120.00 rate=44100 frames=5292000 ep=Some("webgpu")
preload ep=webgpu ms=2612
live coverage_poll_ms count=20 min=879.8 p50=905.1 p95=910.3 max=920.5
live first_window_ms=910 total_ms=18971 audio_s=120.00 realtime_x=6.325 model_end_frames=5292000
```

| measurement | value |
|---|---|
| EP | `webgpu` |
| session preload (excluded from live timer) | 2 612 ms |
| first live window after preload | 910 ms (probe: 917.4 ms) |
| sustained 120 s live | 18 971 ms, **6.325× RT** (probe 4 windows: 6.398×) |
| window cadence | p50 905.1 ms |

Compared with the historical run above (preloaded first window 861 ms, 120 s
live 18 711 ms / 6.413×), this is within host noise. First-window caveat: these
figures exclude session load; a cold session load adds ~2.6 s on this host, so
the host preloads a cached HTDemucs session in the background at engine
start/restart when the setting is enabled and HTDemucs is selected. Deck load
never downloads the ~304 MB model; a missing model or non-WebGPU EP leaves the
deck on the dry mix.

Gates run on the same head (2026-12-16):

- `cargo fmt --manifest-path crates/Cargo.toml --all -- --check`: clean.
- `cargo clippy --manifest-path crates/Cargo.toml -p analyzer-stems -p host_flutter --all-targets -- -D warnings`: clean (only the existing future-incompat notice for `proc-macro-error2`).
- `cargo nextest run --manifest-path crates/Cargo.toml -p analyzer-stems -p host_flutter`: 292 passed, 9 skipped (ignored real-model/smoke tests).
- Flutter: `flutter analyze` 0 errors/warnings (204 pre-existing infos); `dart format --output=none --set-exit-if-changed lib test` 0 changed; full `flutter test` 1495 passed.

### E09 final review: guarded WebGPU probe, parity, seek, and cancellation

Run on an NVIDIA GeForce RTX 3060 Ti (driver `595.112.07`) with the cached
304,413,278-byte HTDemucs model. From the repository root:

```sh
MIXAR_STEMS_MODEL_DIR=/home/geovanni/.local/share/top.mixar.app/models \
MIXAR_STEMS_ORT_EP=webgpu RUSTC_WRAPPER='' \
cargo nextest run --manifest-path crates/Cargo.toml --release -p analyzer-stems \
  --features webgpu --run-ignored=only --no-capture --test-threads 1 \
  -E 'test(htdemucs_live_probe_reports_webgpu) + test(live_windows_match_offline_split) + test(live_seek_uses_offline_chunk_grid) + test(guarded_htdemucs_measures_seek_and_inflight_cancel)'
```

Output excerpt:

```text
Warning: maxDynamicUniformBuffersPerPipelineLayout artificially reduced from 507904 to 16 to fit dynamic offset allocation limit.
Warning: maxDynamicStorageBuffersPerPipelineLayout artificially reduced from 507904 to 16 to fit dynamic offset allocation limit.
ep=webgpu seek_to_coverage_ms=4675.7 inflight_stop_to_join_ms=1555.5
        PASS [  14.022s] (1/4) analyzer-stems session::tests::guarded_htdemucs_measures_seek_and_inflight_cancel
ep=webgpu windows=4 first_ready_ms=1563.8 avg_window_ms=1562.9 realtime_x=3.743
        PASS [  10.603s] (2/4) analyzer-stems::htdemucs_live_probe htdemucs_live_probe_reports_webgpu
offline and guarded live session EP: webgpu
        PASS [  17.840s] (3/4) analyzer-stems::live_split_matches_offline live_seek_uses_offline_chunk_grid
offline and guarded live session EP: webgpu
        PASS [   7.351s] (4/4) analyzer-stems::live_split_matches_offline live_windows_match_offline_split
     Summary [  49.820s] 4 tests run: 4 passed, 103 skipped
```

Both parity tests assert WebGPU when it is forced and use the guarded separator
for live inference.

The seek test times a forward jump of five strides plus 2,000 frames until the
ring covers both frames needed for interpolation. This includes any previous
in-flight chunk, seek context, and the first post-seek window. It then seeks
backward, waits for an in-flight session lease after the ring resets, and
measures `stop()` through worker join. The ring is closed with no stale
coverage when join returns.

The four-window probe cleared the 1.1× sustained realtime gate. Its 1.56 s
first window missed the roughly 1 s target, and this run's 3.743× was lower
than the earlier 6.398× measurement above. These are single-run observations,
not a controlled performance comparison. They qualify one producer only; the
tests did not measure concurrent decks or concurrent offline generation.
