//! StemgenRT live throughput per execution provider (on-device benchmark).
//!
//! ```text
//! cargo build -p analyzer-stems --target aarch64-linux-android --example live_ep_bench
//! adb push target/aarch64-linux-android/debug/examples/live_ep_bench /data/local/tmp/
//! adb push libonnxruntime.so model.onnx /data/local/tmp/
//! adb shell ORT_DYLIB_PATH=/data/local/tmp/libonnxruntime.so \
//!   /data/local/tmp/live_ep_bench /data/local/tmp/model.onnx 300
//! ```
//!
//! Prints `avg_hop_ms` and the realtime factor per provider; below 1.0 the
//! producer cannot stay ahead of playback.
//!
//! Scenario flags (`--decks`, `--seeks`, `--seconds`, `--threads`, `--ep`,
//! `--jsonl`, `--label`, `--source-speed`, `--device`, `--experiment`) run
//! the device matrix scenarios and append one JSONL row per measured provider.

use std::ffi::{OsStr, OsString};
use std::fs::OpenOptions;
use std::io::Write;
use std::path::{Component, Path, PathBuf};
use std::sync::{Barrier, LazyLock};
use std::time::{Duration, Instant};

use analyzer_stems::preferred_ep_labels;
#[cfg(target_os = "android")]
use analyzer_stems::ANDROID_ORT_DYLIB;
use analyzer_stems::{
    detect_git_sha, intra_threads_for, latency_stats, parse_vm_hwm_kib, publish_stems_range,
    sha256_file_hex, unroll_stemgen_model, HopProfile, MultiHopSession, DEFAULT_STEMGEN_BLOCK_HOPS,
    LIVE_SEEK_WARMUP_FRAMES, MAX_STEMGEN_BLOCK_HOPS, ORT_DYLIB_PATH_ENV, XNNPACK_EP_LABEL,
};
use anyhow::{anyhow, bail, Context, Result};
use ort::environment::Environment;
use ort::ep::ExecutionProviderDispatch;
use ort::session::builder::{GraphOptimizationLevel, SessionBuilder};
use ort::session::Session;
use serde::Serialize;
use sha2::{Digest, Sha256};

/// StemgenRT hop (samples per channel).
const HOP: usize = 128;
const SAMPLE_RATE: f64 = 44_100.0;
const HOP_SECONDS: f64 = HOP as f64 / SAMPLE_RATE;
const HOP_MS: f64 = HOP_SECONDS * 1000.0;
const WARMUP: usize = 10;
const DEFAULT_HOPS: usize = 300;
/// Upper bound on an explicit hop cap.
const MAX_HOPS: usize = 1_000_000;
const MAX_DECKS: usize = 2;
const MAX_SEEKS: usize = 10;
const MAX_SECONDS: u64 = 3600;
const DEFAULT_EXPERIMENT: &str = "E12";

/// Validate the hop count before any model/session work.
fn validate_hops(hops: usize) -> Result<usize> {
    if hops == 0 {
        bail!("live_ep_bench needs at least one timed hop");
    }
    if hops > MAX_HOPS {
        bail!("hop count {hops} exceeds maximum {MAX_HOPS}");
    }
    Ok(hops)
}

/// Validate the block size before any model/session work.
fn validate_block_hops(block_hops: usize) -> Result<usize> {
    if !(1..=MAX_STEMGEN_BLOCK_HOPS).contains(&block_hops) {
        bail!("block hops {block_hops} must be in 1..={MAX_STEMGEN_BLOCK_HOPS}");
    }
    Ok(block_hops)
}

fn validate_decks(decks: usize) -> Result<usize> {
    if !(1..=MAX_DECKS).contains(&decks) {
        bail!("--decks must be in 1..={MAX_DECKS} (got {decks})");
    }
    Ok(decks)
}

fn validate_seeks(seeks: usize) -> Result<usize> {
    if seeks > MAX_SEEKS {
        bail!("--seeks {seeks} exceeds maximum {MAX_SEEKS}");
    }
    Ok(seeks)
}

fn validate_seconds(seconds: u64) -> Result<u64> {
    if !(1..=MAX_SECONDS).contains(&seconds) {
        bail!("--seconds {seconds} must be in 1..={MAX_SECONDS}");
    }
    Ok(seconds)
}

fn validate_source_speed(speed: f64) -> Result<f64> {
    if speed == 1.0 || speed == 1.5 {
        Ok(speed)
    } else {
        bail!("--source-speed {speed} must be 1.0 or 1.5");
    }
}

fn validate_ep(raw: &str) -> Result<Vec<String>> {
    if raw.trim().is_empty() {
        bail!("--ep needs at least one label");
    }
    let mut labels = Vec::new();
    for part in raw.split(',') {
        let label = part.trim().to_ascii_lowercase();
        if label.is_empty() {
            bail!("--ep contains an empty label: '{raw}'");
        }
        if !labels.contains(&label) {
            labels.push(label);
        }
    }
    Ok(labels)
}

struct BenchArgs {
    model: PathBuf,
    hops: Option<usize>,
    threads: Option<usize>,
    block_hops: usize,
    profile: bool,
    decks: usize,
    seeks: usize,
    seconds: Option<u64>,
    ep: Vec<String>,
    jsonl: Option<PathBuf>,
    label: String,
    source_speed: f64,
    device: Option<String>,
    experiment: String,
    /// True when any scenario flag was supplied; the no-flag path stays legacy.
    scenario: bool,
}

#[derive(Clone, Copy)]
struct RunOptions {
    hops: usize,
    threads: Option<usize>,
    block_hops: usize,
    profile: bool,
}

const USAGE: &str = "usage: live_ep_bench <model.onnx> [hops] [threads] [--threads N] [--block-hops N] [--profile] [--decks 1|2] [--seeks N] [--seconds N] [--ep LABEL[,LABEL]] [--jsonl PATH] [--label TEXT] [--source-speed 1.0|1.5] [--device TEXT] [--experiment TEXT]";

fn resolved_path(path: &Path) -> std::io::Result<PathBuf> {
    if let Ok(path) = path.canonicalize() {
        return Ok(path);
    }
    let mut normalized = PathBuf::new();
    for component in std::path::absolute(path)?.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                normalized.pop();
            }
            _ => normalized.push(component.as_os_str()),
        }
    }
    Ok(normalized)
}

fn validate_jsonl_path(model: &Path, jsonl: &Path) -> Result<()> {
    let same_path = resolved_path(model)? == resolved_path(jsonl)?;
    #[cfg(unix)]
    let same_path = same_path || {
        use std::os::unix::fs::MetadataExt;

        match (model.metadata(), jsonl.metadata()) {
            (Ok(model), Ok(jsonl)) => model.dev() == jsonl.dev() && model.ino() == jsonl.ino(),
            _ => false,
        }
    };
    if same_path {
        bail!(
            "--jsonl must not refer to the input model: {}",
            model.display()
        );
    }
    Ok(())
}

fn parse_args(args: impl IntoIterator<Item = impl Into<OsString>>) -> Result<BenchArgs> {
    let mut positionals = Vec::new();
    let mut profile = false;
    let mut block_hops = DEFAULT_STEMGEN_BLOCK_HOPS;
    let mut decks = 1usize;
    let mut seeks = 0usize;
    let mut seconds = None;
    let mut threads = None;
    let mut ep = Vec::new();
    let mut jsonl = None;
    let mut label = String::new();
    let mut source_speed = 1.0f64;
    let mut device = None;
    let mut experiment = DEFAULT_EXPERIMENT.to_string();
    let mut scenario = false;
    let mut args = args.into_iter().map(Into::into);
    while let Some(arg) = args.next() {
        let bytes = arg.as_encoded_bytes();
        if !bytes.starts_with(b"--") {
            positionals.push(arg);
            continue;
        }

        let (name, inline) = match bytes.iter().position(|&byte| byte == b'=') {
            Some(split) => {
                // SAFETY: These bytes came from `OsStr` and the ASCII `=` is a
                // valid encoding boundary, so the suffix is also a valid `OsStr`.
                let value = unsafe { OsStr::from_encoded_bytes_unchecked(&bytes[split + 1..]) };
                (&bytes[..split], Some(value))
            }
            None => (bytes, None),
        };
        let name = std::str::from_utf8(name).context("flag name must be UTF-8")?;
        if name == "--profile" && inline.is_none() {
            profile = true;
            continue;
        }
        let separated;
        let value = match inline {
            Some(value) => value,
            None => {
                separated = args
                    .next()
                    .filter(|value| !value.as_encoded_bytes().starts_with(b"--"))
                    .with_context(|| format!("{name} needs a value"))?;
                separated.as_os_str()
            }
        };
        if value.is_empty() {
            bail!("{name} needs a value");
        }
        scenario |= name != "--block-hops";
        if name == "--jsonl" {
            jsonl = Some(PathBuf::from(value));
            continue;
        }
        let raw = value
            .to_str()
            .with_context(|| format!("{name} value must be UTF-8"))?;
        match name {
            "--block-hops" => block_hops = raw.parse().context("--block-hops value")?,
            "--decks" => decks = raw.parse().context("--decks value")?,
            "--seeks" => seeks = raw.parse().context("--seeks value")?,
            "--seconds" => seconds = Some(raw.parse().context("--seconds value")?),
            "--threads" => threads = Some(raw.parse().context("--threads value")?),
            "--ep" => ep = validate_ep(raw)?,
            "--label" => label = raw.to_owned(),
            "--source-speed" => source_speed = raw.parse().context("--source-speed value")?,
            "--device" => device = Some(raw.to_owned()),
            "--experiment" => experiment = raw.to_owned(),
            _ => bail!("unknown flag {name}; {USAGE}"),
        }
    }
    let block_hops = validate_block_hops(block_hops)?;
    let decks = validate_decks(decks)?;
    let seeks = validate_seeks(seeks)?;
    let seconds = seconds.map(validate_seconds).transpose()?;
    let source_speed = validate_source_speed(source_speed)?;
    if profile && decks > 1 {
        bail!("--profile cannot be combined with --decks {decks}");
    }
    if seeks > 0 && decks > 1 {
        bail!("--seeks cannot be combined with --decks {decks}");
    }
    let mut positionals = positionals.into_iter();
    let model = PathBuf::from(positionals.next().context(USAGE)?);
    let hops = positionals
        .next()
        .map(|raw| {
            validate_hops(
                raw.to_str()
                    .context("hops value must be UTF-8")?
                    .parse()
                    .context("hops value")?,
            )
        })
        .transpose()?
        .or_else(|| seconds.is_none().then_some(DEFAULT_HOPS));
    if let Some(raw) = positionals.next() {
        if threads.is_some() {
            bail!("supply threads as either a positional value or --threads, not both");
        }
        threads = Some(
            raw.to_str()
                .context("threads value must be UTF-8")?
                .parse()
                .context("threads value")?,
        );
    }
    if positionals.next().is_some() {
        bail!("too many positional arguments; {USAGE}");
    }
    if scenario && threads.is_some_and(|count| count == 0 || count > i32::MAX as usize) {
        bail!("threads must be in 1..={}", i32::MAX);
    }
    if ep.iter().any(|label| label == XNNPACK_EP_LABEL) {
        intra_threads_for(XNNPACK_EP_LABEL, threads)?;
    }
    if let Some(path) = &jsonl {
        validate_jsonl_path(&model, path)?;
    }
    Ok(BenchArgs {
        model,
        hops,
        threads,
        block_hops,
        profile,
        decks,
        seeks,
        seconds,
        ep,
        jsonl,
        label,
        source_speed,
        device,
        experiment,
        scenario,
    })
}

fn init_ort_env() -> Result<Environment> {
    #[cfg(target_os = "android")]
    let builder = {
        let path = std::env::var_os(ORT_DYLIB_PATH_ENV).unwrap_or_else(|| ANDROID_ORT_DYLIB.into());
        let path = Path::new(&path);
        ort::init_from(path).with_context(|| format!("load {}", path.display()))?
    };
    #[cfg(not(target_os = "android"))]
    let builder = ort::init();
    builder.build().context("ort environment")
}

fn read_model(path: &Path) -> Result<Vec<u8>> {
    std::fs::read(path).with_context(|| format!("read {}", path.display()))
}

fn main() -> Result<()> {
    let args = parse_args(std::env::args_os().skip(1))?;
    if !args.scenario {
        let model_bytes = read_model(&args.model)?;
        let unrolled = unroll_stemgen_model(&model_bytes, args.block_hops)?;
        return run_legacy(&init_ort_env()?, &args, &unrolled);
    }

    let env = init_ort_env()?;
    let selected = select_candidates(&env, &args)?;
    let (model_sha256, unrolled) = {
        let bytes = read_model(&args.model)?;
        let hash = hex::encode(Sha256::digest(&bytes));
        (hash, unroll_stemgen_model(&bytes, args.block_hops)?)
    };
    let provenance = Provenance {
        git_sha: detect_git_sha(),
        model_sha256,
        ort_dylib_sha256: if cfg!(target_os = "android") {
            std::env::var_os(ORT_DYLIB_PATH_ENV)
                .and_then(|path| sha256_file_hex(Path::new(&path)).ok())
        } else {
            None
        },
    };
    println!(
        "model={} hops={:?} block_hops={} threads={:?} cascade={:?} decks={} seeks={} seconds={:?} source_speed={} ep_filter={:?}",
        args.model.display(),
        args.hops,
        args.block_hops,
        args.threads,
        preferred_ep_labels(),
        args.decks,
        args.seeks,
        args.seconds,
        args.source_speed,
        args.ep
    );
    println!(
        "attribution=requested-provider; node placement not verified; CPU is the production live default"
    );

    for ep in selected {
        let label = ep.label;
        let result = run_scenario_ep(&args, &unrolled, ep, &provenance)
            .with_context(|| format!("scenario ep={label}"));
        if let Err(error) = result {
            if !args.ep.is_empty() {
                return Err(error);
            }
            println!("ep={label} available=true failed: {error:#}");
        }
    }
    Ok(())
}

/// Keep the legacy no-flag output unchanged.
fn run_legacy(env: &Environment, args: &BenchArgs, unrolled: &[u8]) -> Result<()> {
    let hops = args.hops.expect("legacy path always has a hop limit");
    println!(
        "model={} hops={} block_hops={} threads={:?} cascade={:?}",
        args.model.display(),
        hops,
        args.block_hops,
        args.threads,
        preferred_ep_labels()
    );
    println!(
        "attribution=requested-provider; node placement not verified; CPU is the production live default"
    );

    for (label, ep) in candidates() {
        let Some(ep) = ep else {
            println!("ep={label} available=false");
            continue;
        };
        match run_ep(
            env,
            &args.model,
            unrolled,
            label,
            ep,
            RunOptions {
                hops,
                threads: args.threads,
                block_hops: args.block_hops,
                profile: args.profile,
            },
        ) {
            Ok((avg_ms, threads_used)) => {
                let budget_ms = HOP as f64 / SAMPLE_RATE * 1000.0;
                println!(
                    "ep={label} threads={threads_used} available=true avg_hop_ms={avg_ms:.2} realtime={:.2}",
                    budget_ms / avg_ms
                );
            }
            Err(err) => println!("ep={label} available=true failed: {err:#}"),
        }
    }
    Ok(())
}

/// Every execution provider this build can name. On Android all candidates are
/// probed with ORT's `is_available()`; app-forceable providers are built through
/// the production factory (`execution_provider`) so registration failures are
/// surfaced instead of silently falling back to CPU. Probe-only providers
/// (ACL/TVM/Azure) are built directly for benchmark measurements and are never
/// forceable through the app cascade. Entries the loaded runtime lacks print
/// `available=false`. Desktop keeps the regular cascade (WebGPU/CPU).
fn candidates() -> Vec<(&'static str, Option<ExecutionProviderDispatch>)> {
    #[cfg(target_os = "android")]
    {
        use ort::ep::ExecutionProvider as _;

        macro_rules! probe {
            ($ty:ident, $label:expr) => {{
                let available = ort::ep::$ty::is_available().unwrap_or(false);
                ($label, available.then(|| ort::ep::$ty::default().build()))
            }};
        }

        let from_factory = |label: &'static str, available: bool| {
            (
                label,
                available
                    .then(|| analyzer_stems::execution_provider(label))
                    .flatten(),
            )
        };

        vec![
            from_factory(
                analyzer_stems::NNAPI_EP_LABEL,
                ort::ep::NNAPI::is_available().unwrap_or(false),
            ),
            from_factory(
                analyzer_stems::XNNPACK_EP_LABEL,
                ort::ep::XNNPACK::is_available().unwrap_or(false),
            ),
            probe!(ACL, analyzer_stems::ACL_EP_LABEL),
            from_factory(
                analyzer_stems::QNN_EP_LABEL,
                ort::ep::QNN::is_available().unwrap_or(false),
            ),
            probe!(TVM, analyzer_stems::TVM_EP_LABEL),
            probe!(Azure, analyzer_stems::AZURE_EP_LABEL),
            (
                analyzer_stems::CPU_EP_LABEL,
                analyzer_stems::execution_provider(analyzer_stems::CPU_EP_LABEL),
            ),
        ]
    }
    #[cfg(not(target_os = "android"))]
    {
        preferred_ep_labels()
            .into_iter()
            .map(|label| (label, analyzer_stems::execution_provider(label)))
            .collect()
    }
}

struct PreparedEp {
    label: &'static str,
    threads: usize,
    builder: SessionBuilder,
}

fn select_candidates(env: &Environment, args: &BenchArgs) -> Result<Vec<PreparedEp>> {
    let mut candidates = candidates();
    let required = !args.ep.is_empty();
    if required {
        let known: Vec<_> = candidates.iter().map(|(label, _)| *label).collect();
        candidates = args
            .ep
            .iter()
            .map(|wanted| {
                candidates
                    .iter()
                    .find(|(label, _)| *label == wanted.as_str())
                    .cloned()
                    .with_context(|| {
                        format!(
                            "unknown --ep label '{wanted}'; known labels: {}",
                            known.join(", ")
                        )
                    })
            })
            .collect::<Result<_>>()?;
    }

    let mut selected = Vec::with_capacity(candidates.len());
    for (label, ep) in candidates {
        // Register against the loaded runtime without reading the graph. Constructing
        // a dispatch alone only proves the Rust build can name the provider.
        let prepared = (|| -> Result<PreparedEp> {
            let ep = ep
                .context("provider is not in this build")?
                .error_on_failure();
            let threads = intra_threads_for(label, args.threads)?;
            let builder = session_builder(env, ep, threads)?;
            Ok(PreparedEp {
                label,
                threads,
                builder,
            })
        })();
        match prepared {
            Ok(ep) => selected.push(ep),
            Err(error) if required => {
                return Err(error).with_context(|| format!("--ep label '{label}' is unavailable"))
            }
            Err(error) => println!("ep={label} available=false: {error:#}"),
        }
    }
    Ok(selected)
}

fn session_builder(
    env: &Environment,
    ep: ExecutionProviderDispatch,
    intra_threads: usize,
) -> Result<SessionBuilder> {
    let builder = Session::builder(env)
        .context("session builder")?
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(|err| anyhow!("optimization level: {err}"))?
        .with_intra_threads(intra_threads)
        .map_err(|err| anyhow!("intra threads: {err}"))?;
    builder
        .with_inter_threads(1)
        .map_err(|err| anyhow!("inter threads: {err}"))?
        .with_execution_providers([ep])
        .map_err(|err| anyhow!("register EP: {err}"))
}

fn commit_session(
    builder: &mut SessionBuilder,
    model: &Path,
    unrolled: &[u8],
    block_hops: usize,
) -> Result<MultiHopSession> {
    let session = builder
        .commit_from_memory(unrolled)
        .with_context(|| format!("load {}", model.display()))?;
    MultiHopSession::new(session, block_hops)
}

fn run_ep(
    env: &Environment,
    model: &Path,
    unrolled: &[u8],
    label: &str,
    ep: ExecutionProviderDispatch,
    options: RunOptions,
) -> Result<(f64, usize)> {
    let RunOptions {
        hops,
        threads,
        block_hops,
        profile,
    } = options;
    // Shared with `stemgen::commit_session`, so the benchmark measures the
    // same thread policy production runs.
    let intra_threads = analyzer_stems::intra_threads_for(label, threads)?;
    let mut hop = commit_session(
        &mut session_builder(env, ep, intra_threads)?,
        model,
        unrolled,
        block_hops,
    )?;

    let block_frames = block_hops * HOP;
    let audio = vec![0.0f32; 2 * block_frames];
    let warmup_blocks = WARMUP.div_ceil(block_hops);
    let timed_blocks = hops.div_ceil(block_hops);
    let timed_hops = timed_blocks * block_hops;

    if profile {
        return run_profiled(&mut hop, &audio, timed_blocks, block_hops, intra_threads);
    }

    for _ in 0..warmup_blocks {
        hop.run_block(&audio)?;
    }
    let mut samples_ms = Vec::with_capacity(timed_blocks);
    let started = Instant::now();
    for _ in 0..timed_blocks {
        let block_started = Instant::now();
        hop.run_block(&audio)?;
        samples_ms.push(block_started.elapsed().as_secs_f64() * 1000.0 / block_hops as f64);
    }
    let elapsed_ms = started.elapsed().as_secs_f64() * 1000.0;
    if let Some(stats) = latency_stats(&samples_ms) {
        let budget_ms = HOP as f64 / SAMPLE_RATE * 1000.0;
        println!(
            "  avg_hop_ms={:.2} p50_ms={:.2} p95_ms={:.2} realtime_p50={:.2} realtime_p95={:.2}",
            elapsed_ms / timed_hops as f64,
            stats.p50_ms,
            stats.p95_ms,
            budget_ms / stats.p50_ms,
            budget_ms / stats.p95_ms
        );
    }
    Ok((elapsed_ms / timed_hops as f64, intra_threads))
}

fn add_profile(total: &mut HopProfile, sample: HopProfile) {
    total.construct_ms += sample.construct_ms;
    total.run_ms += sample.run_ms;
    total.extract_ms += sample.extract_ms;
    total.copy_ms += sample.copy_ms;
    total.publish_ms += sample.publish_ms;
}

/// Full live-hop profiling loop: the shared production hop plus ring publish
/// into a scratch ring so every stage has a measured cost.
fn run_profiled(
    hop: &mut MultiHopSession,
    audio: &[f32],
    timed_blocks: usize,
    block_hops: usize,
    intra_threads: usize,
) -> Result<(f64, usize)> {
    let ring = audio_core::LiveStemRing::new(SAMPLE_RATE as u32, 1 << 19);
    let mut publish_at = 0u64;
    let warmup_blocks = WARMUP.div_ceil(block_hops);
    let block_frames = block_hops * HOP;
    let timed_hops = timed_blocks * block_hops;
    for _ in 0..warmup_blocks {
        hop.run_block(audio)?;
    }
    let mut samples_ms = Vec::with_capacity(timed_blocks);
    let mut total = HopProfile::default();
    let started = Instant::now();
    for _ in 0..timed_blocks {
        let hop_started = Instant::now();
        let mut sample = HopProfile::default();
        let out = hop.run_block_profiled(audio, &mut sample)?;

        let publish_started = Instant::now();
        publish_stems_range(&ring, &out, 0, publish_at, block_frames);
        publish_at += block_frames as u64;
        sample.publish_ms += publish_started.elapsed().as_secs_f64() * 1000.0;

        add_profile(&mut total, sample);
        samples_ms.push(hop_started.elapsed().as_secs_f64() * 1000.0 / block_hops as f64);
    }
    let elapsed_ms = started.elapsed().as_secs_f64() * 1000.0;
    let inv = 1.0 / timed_hops as f64;
    println!(
        "  profile_ms construct={:.3} run={:.3} extract={:.3} copy={:.3} publish={:.3}",
        total.construct_ms * inv,
        total.run_ms * inv,
        total.extract_ms * inv,
        total.copy_ms * inv,
        total.publish_ms * inv
    );
    if let Some(stats) = latency_stats(&samples_ms) {
        let budget_ms = HOP as f64 / SAMPLE_RATE * 1000.0;
        println!(
            "  avg_hop_ms={:.2} p50_ms={:.2} p95_ms={:.2} realtime_p50={:.2} realtime_p95={:.2}",
            elapsed_ms / timed_hops as f64,
            stats.p50_ms,
            stats.p95_ms,
            budget_ms / stats.p50_ms,
            budget_ms / stats.p95_ms
        );
    }
    Ok((elapsed_ms / timed_hops as f64, intra_threads))
}

/// Blocks of replay needed to cover the production seek warm-up window.
fn seek_warmup_blocks(block_hops: usize, warmup_frames: usize) -> usize {
    warmup_frames.div_ceil(block_hops * HOP)
}

fn peak_rss_mib() -> Option<f64> {
    let status = std::fs::read_to_string("/proc/self/status").ok()?;
    let kib = parse_vm_hwm_kib(&status)?;
    Some(kib as f64 / 1024.0)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
enum StopReason {
    Duration,
    Hops,
}

#[derive(Clone, Copy, Serialize)]
struct HopMetrics {
    avg_hop_ms: f64,
    p50_hop_ms: f64,
    p95_hop_ms: f64,
    realtime_p50: f64,
    realtime_p95: f64,
    deadline_misses: usize,
    deadline_misses_1_0x: usize,
    deadline_misses_1_5x: usize,
}

#[derive(Clone, Copy, Default, Serialize)]
struct SeekProxy {
    seek_kind: Option<&'static str>,
    seek_count: usize,
    seek_p50_ms: Option<f64>,
    seek_p95_ms: Option<f64>,
}

#[derive(Serialize)]
struct DeckRecord {
    deck: usize,
    threads: usize,
    timed_hops: usize,
    wall_seconds: f64,
    stop_reason: StopReason,
    #[serde(flatten)]
    hops: HopMetrics,
    #[serde(flatten)]
    seek: SeekProxy,
}

#[derive(Serialize)]
struct ScenarioTiming {
    timed_hops: usize,
    wall_seconds: f64,
    stop_reason: StopReason,
    aggregate_realtime: f64,
    #[serde(flatten)]
    hops: HopMetrics,
    per_deck: Vec<DeckRecord>,
}

#[derive(Serialize)]
struct Provenance {
    git_sha: Option<String>,
    model_sha256: String,
    ort_dylib_sha256: Option<String>,
}

#[derive(Serialize)]
struct ScenarioRecord<'a> {
    experiment: &'a str,
    #[serde(flatten)]
    provenance: &'a Provenance,
    device: Option<&'a str>,
    ep: &'static str,
    threads: usize,
    block_hops: usize,
    decks: usize,
    source_speed: f64,
    requested_hops: Option<usize>,
    requested_seconds: Option<u64>,
    #[serde(flatten)]
    timing: ScenarioTiming,
    #[serde(flatten)]
    seek: SeekProxy,
    peak_rss_mib: Option<f64>,
    notes: String,
}

struct TimedBlocks {
    started: Instant,
    finished: Instant,
    samples_ms: Vec<f64>,
    stop_reason: StopReason,
}

fn time_blocks(
    args: &BenchArgs,
    sync_start: impl FnOnce() -> Instant,
    mut now: impl FnMut() -> Instant,
    mut run_block: impl FnMut() -> Result<()>,
) -> Result<TimedBlocks> {
    let block_limit = args.hops.map(|hops| hops.div_ceil(args.block_hops));
    let mut samples_ms = if args.seconds.is_none() {
        Vec::with_capacity(block_limit.expect("hop limit for fixed-length run"))
    } else {
        Vec::new()
    };
    let shared_start = sync_start();
    let deadline = args
        .seconds
        .map(|secs| shared_start + Duration::from_secs(secs));
    let started = now();
    let mut block_started = started;
    let (finished, stop_reason) = loop {
        if deadline.is_some_and(|deadline| block_started >= deadline) {
            break (block_started, StopReason::Duration);
        }
        run_block()?;
        let finished = now();
        samples_ms.push(
            finished.duration_since(block_started).as_secs_f64() * 1000.0 / args.block_hops as f64,
        );
        if block_limit == Some(samples_ms.len()) {
            // A block that crosses the deadline finishes, even if it is also the last capped block.
            let reason = if deadline.is_some_and(|deadline| finished >= deadline) {
                StopReason::Duration
            } else {
                StopReason::Hops
            };
            break (finished, reason);
        }
        block_started = now();
    };
    Ok(TimedBlocks {
        started,
        finished,
        samples_ms,
        stop_reason,
    })
}

fn run_deck(
    hop: &mut MultiHopSession,
    audio: &[f32],
    args: &BenchArgs,
    deck: usize,
    sync_start: impl FnOnce() -> Instant,
) -> Result<TimedBlocks> {
    if !args.profile {
        return time_blocks(args, sync_start, Instant::now, || {
            hop.run_block(audio)?;
            Ok(())
        });
    }

    let ring = audio_core::LiveStemRing::new(SAMPLE_RATE as u32, 1 << 19);
    let block_frames = args.block_hops * HOP;
    let mut publish_at = 0u64;
    let mut total = HopProfile::default();
    let run = time_blocks(args, sync_start, Instant::now, || {
        let mut sample = HopProfile::default();
        let out = hop.run_block_profiled(audio, &mut sample)?;
        let publish_started = Instant::now();
        publish_stems_range(&ring, &out, 0, publish_at, block_frames);
        publish_at += block_frames as u64;
        sample.publish_ms += publish_started.elapsed().as_secs_f64() * 1000.0;
        add_profile(&mut total, sample);
        Ok(())
    })?;
    let timed_hops = run.samples_ms.len() * args.block_hops;
    if timed_hops > 0 {
        let inv = 1.0 / timed_hops as f64;
        println!(
            "  deck={deck} profile_ms construct={:.3} run={:.3} extract={:.3} copy={:.3} publish={:.3}",
            total.construct_ms * inv,
            total.run_ms * inv,
            total.extract_ms * inv,
            total.copy_ms * inv,
            total.publish_ms * inv
        );
    }
    Ok(run)
}

fn warm_up_deck(hop: &mut MultiHopSession, audio: &[f32], block_hops: usize) -> Result<()> {
    for _ in 0..WARMUP.div_ceil(block_hops) {
        hop.run_block(audio)?;
    }
    Ok(())
}

fn seek_proxy(hop: &mut MultiHopSession, audio: &[f32], args: &BenchArgs) -> Result<SeekProxy> {
    let replay_blocks = seek_warmup_blocks(args.block_hops, LIVE_SEEK_WARMUP_FRAMES);
    let mut seek_ms = Vec::with_capacity(args.seeks);
    for _ in 0..args.seeks {
        let started = Instant::now();
        hop.reset();
        for _ in 0..=replay_blocks {
            hop.run_block(audio)?;
        }
        seek_ms.push(started.elapsed().as_secs_f64() * 1000.0);
    }
    let Some(stats) = latency_stats(&seek_ms) else {
        return Ok(SeekProxy::default());
    };
    Ok(SeekProxy {
        seek_kind: Some("reset_replay_block_proxy"),
        seek_count: stats.count,
        seek_p50_ms: Some(stats.p50_ms),
        seek_p95_ms: Some(stats.p95_ms),
    })
}

fn summarize_decks(
    shared_start: Instant,
    runs: Vec<TimedBlocks>,
    block_hops: usize,
    threads: usize,
    source_speed: f64,
) -> ScenarioTiming {
    let mut finished = shared_start;
    let mut total_hops = 0;
    let mut min_hops = usize::MAX;
    let mut stop_reason = StopReason::Duration;
    let per_deck: Vec<_> = runs
        .into_iter()
        .enumerate()
        .map(|(deck, run)| {
            finished = finished.max(run.finished);
            let timed_hops = run.samples_ms.len() * block_hops;
            total_hops += timed_hops;
            min_hops = min_hops.min(timed_hops);
            if run.stop_reason == StopReason::Hops {
                stop_reason = StopReason::Hops;
            }
            let wall_seconds = run.finished.duration_since(run.started).as_secs_f64();
            let stats = latency_stats(&run.samples_ms);
            let mut misses_1_0x = 0;
            let mut misses_1_5x = 0;
            for ms in run.samples_ms {
                misses_1_0x += usize::from(ms > HOP_MS);
                misses_1_5x += usize::from(ms > HOP_MS / 1.5);
            }
            DeckRecord {
                deck,
                threads,
                timed_hops,
                wall_seconds,
                stop_reason: run.stop_reason,
                hops: HopMetrics {
                    avg_hop_ms: if timed_hops == 0 {
                        0.0
                    } else {
                        wall_seconds * 1000.0 / timed_hops as f64
                    },
                    p50_hop_ms: stats.map_or(0.0, |stats| stats.p50_ms),
                    p95_hop_ms: stats.map_or(0.0, |stats| stats.p95_ms),
                    realtime_p50: stats
                        .filter(|stats| stats.p50_ms > 0.0)
                        .map_or(0.0, |stats| HOP_MS / stats.p50_ms),
                    realtime_p95: stats
                        .filter(|stats| stats.p95_ms > 0.0)
                        .map_or(0.0, |stats| HOP_MS / stats.p95_ms),
                    deadline_misses: if source_speed == 1.5 {
                        misses_1_5x
                    } else {
                        misses_1_0x
                    },
                    deadline_misses_1_0x: misses_1_0x,
                    deadline_misses_1_5x: misses_1_5x,
                },
                seek: SeekProxy::default(),
            }
        })
        .collect();
    let mut hops = per_deck[0].hops;
    for deck in &per_deck[1..] {
        hops.avg_hop_ms = hops.avg_hop_ms.max(deck.hops.avg_hop_ms);
        hops.p50_hop_ms = hops.p50_hop_ms.max(deck.hops.p50_hop_ms);
        hops.p95_hop_ms = hops.p95_hop_ms.max(deck.hops.p95_hop_ms);
        hops.realtime_p50 = hops.realtime_p50.min(deck.hops.realtime_p50);
        hops.realtime_p95 = hops.realtime_p95.min(deck.hops.realtime_p95);
        hops.deadline_misses += deck.hops.deadline_misses;
        hops.deadline_misses_1_0x += deck.hops.deadline_misses_1_0x;
        hops.deadline_misses_1_5x += deck.hops.deadline_misses_1_5x;
    }
    let wall_seconds = finished.duration_since(shared_start).as_secs_f64();
    ScenarioTiming {
        timed_hops: min_hops,
        wall_seconds,
        stop_reason,
        aggregate_realtime: if wall_seconds > 0.0 {
            total_hops as f64 * HOP_SECONDS / wall_seconds
        } else {
            0.0
        },
        hops,
        per_deck,
    }
}

fn scenario_notes(label: &str, profile: bool) -> String {
    let mut notes = String::from(
        "deadline_misses count timed blocks whose per-hop cost exceeds budget; not audio underruns",
    );
    if profile {
        notes.push_str("; profiled");
    }
    if !label.is_empty() {
        notes.push_str(&format!("; label={label}"));
    }
    notes
}

fn format_opt_ms(value: Option<f64>) -> String {
    value.map_or_else(|| "null".to_string(), |ms| format!("{ms:.2}"))
}

fn run_scenario_ep(
    args: &BenchArgs,
    unrolled: &[u8],
    ep: PreparedEp,
    provenance: &Provenance,
) -> Result<()> {
    let PreparedEp {
        label,
        threads,
        mut builder,
    } = ep;
    let mut first = commit_session(&mut builder, &args.model, unrolled, args.block_hops)?;
    let mut second = if args.decks > 1 {
        Some(commit_session(
            &mut builder,
            &args.model,
            unrolled,
            args.block_hops,
        )?)
    } else {
        None
    };
    drop(builder);
    let audio = vec![0.0f32; 2 * args.block_hops * HOP];
    let barrier = Barrier::new(args.decks);
    let started = LazyLock::new(Instant::now);
    let sync_start = || {
        barrier.wait();
        *started
    };
    let runs = if let Some(second) = second.as_mut() {
        std::thread::scope(|scope| -> Result<_> {
            // The rendezvous is fallible so neither deck enters the barrier
            // unless both have warmed up on their own timing thread.
            let (ready_tx, ready_rx) = std::sync::mpsc::sync_channel(0);
            let audio = audio.as_slice();
            let worker = scope.spawn(move || {
                warm_up_deck(second, audio, args.block_hops)?;
                ready_tx.send(()).context("first deck did not warm up")?;
                run_deck(second, audio, args, 1, sync_start)
            });
            let warmup = warm_up_deck(&mut first, audio, args.block_hops);
            let first = if warmup.is_ok() && ready_rx.recv().is_ok() {
                Some(run_deck(&mut first, audio, args, 0, sync_start))
            } else {
                None
            };
            drop(ready_rx);
            let second = worker.join();
            warmup?;
            let second = second.map_err(|_| anyhow!("deck thread panicked"))??;
            Ok(vec![first.expect("both decks warmed up")?, second])
        })?
    } else {
        warm_up_deck(&mut first, &audio, args.block_hops)?;
        vec![run_deck(&mut first, &audio, args, 0, sync_start)?]
    };
    let mut timing = summarize_decks(*started, runs, args.block_hops, threads, args.source_speed);
    let seek = seek_proxy(&mut first, &audio, args)?;
    timing.per_deck[0].seek = seek;
    let record = ScenarioRecord {
        experiment: &args.experiment,
        provenance,
        device: args.device.as_deref(),
        ep: label,
        threads,
        block_hops: args.block_hops,
        decks: args.decks,
        source_speed: args.source_speed,
        requested_hops: args.hops,
        requested_seconds: args.seconds,
        timing,
        seek,
        peak_rss_mib: peak_rss_mib(),
        notes: scenario_notes(&args.label, args.profile),
    };

    let timing = &record.timing;
    let hops = timing.hops;
    println!(
        "ep={label} threads={threads} decks={} requested_hops={:?} requested_seconds={:?} stop_reason={:?} timed_hops={} wall_seconds={:.2} aggregate_realtime={:.2} avg_hop_ms={:.2} p50_ms={:.2} p95_ms={:.2} realtime_p50={:.2} realtime_p95={:.2} deadline_misses={} deadline_misses_1_0x={} deadline_misses_1_5x={} seek_kind={} seek_count={} seek_p50_ms={} seek_p95_ms={} peak_rss_mib={}",
        record.decks,
        record.requested_hops,
        record.requested_seconds,
        timing.stop_reason,
        timing.timed_hops,
        timing.wall_seconds,
        timing.aggregate_realtime,
        hops.avg_hop_ms,
        hops.p50_hop_ms,
        hops.p95_hop_ms,
        hops.realtime_p50,
        hops.realtime_p95,
        hops.deadline_misses,
        hops.deadline_misses_1_0x,
        hops.deadline_misses_1_5x,
        seek.seek_kind.unwrap_or("null"),
        seek.seek_count,
        format_opt_ms(seek.seek_p50_ms),
        format_opt_ms(seek.seek_p95_ms),
        format_opt_ms(record.peak_rss_mib),
    );
    for deck in &timing.per_deck {
        println!(
            "  deck={} threads={} timed_hops={} wall_seconds={:.2} avg_hop_ms={:.2} p50_ms={:.2} p95_ms={:.2} deadline_misses={}",
            deck.deck,
            deck.threads,
            deck.timed_hops,
            deck.wall_seconds,
            deck.hops.avg_hop_ms,
            deck.hops.p50_hop_ms,
            deck.hops.p95_hop_ms,
            deck.hops.deadline_misses,
        );
    }

    if let Some(path) = &args.jsonl {
        let mut line = serde_json::to_vec(&record).context("serialize scenario record")?;
        line.push(b'\n');
        let mut file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(path)
            .with_context(|| format!("open {}", path.display()))?;
        file.write_all(&line)
            .with_context(|| format!("write {}", path.display()))?;
        file.flush()
            .with_context(|| format!("flush {}", path.display()))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validate_hops_rejects_zero_and_unbounded_counts() {
        assert_eq!(validate_hops(1).expect("one hop"), 1);
        assert_eq!(validate_hops(MAX_HOPS).expect("max hops"), MAX_HOPS);

        let zero = validate_hops(0).expect_err("zero hops").to_string();
        assert!(zero.contains("at least one"), "{zero}");
        let huge = validate_hops(MAX_HOPS + 1)
            .expect_err("above max hops")
            .to_string();
        assert!(huge.contains("exceeds"), "{huge}");
        assert!(validate_hops(usize::MAX).is_err());
    }

    #[test]
    fn validate_block_hops_accepts_one_through_max_and_rejects_others() {
        assert_eq!(validate_block_hops(1).expect("one"), 1);
        assert_eq!(
            validate_block_hops(MAX_STEMGEN_BLOCK_HOPS).expect("max"),
            MAX_STEMGEN_BLOCK_HOPS
        );
        for bad in [0, MAX_STEMGEN_BLOCK_HOPS + 1] {
            let error = validate_block_hops(bad).expect_err("out of range");
            let expected = format!("1..={MAX_STEMGEN_BLOCK_HOPS}");
            assert!(error.to_string().contains(&expected), "{error}");
        }
    }

    #[test]
    fn parse_args_defaults_to_production_block_and_accepts_flag() {
        let default = parse_args(["model.onnx".to_owned()]).expect("defaults");
        assert_eq!(default.model, PathBuf::from("model.onnx"));
        assert_eq!(default.hops, Some(300));
        assert_eq!(default.threads, None);
        assert_eq!(default.block_hops, DEFAULT_STEMGEN_BLOCK_HOPS);
        assert!(!default.profile);
        assert!(!default.scenario);
        assert_eq!(default.decks, 1);
        assert_eq!(default.seeks, 0);
        assert_eq!(default.seconds, None);
        assert!(default.ep.is_empty());
        assert_eq!(default.source_speed, 1.0);

        let seeded = parse_args([
            "model.onnx".to_owned(),
            "100".to_owned(),
            "2".to_owned(),
            "--block-hops".to_owned(),
            "4".to_owned(),
            "--profile".to_owned(),
        ])
        .expect("flags");
        assert_eq!(seeded.hops, Some(100));
        assert_eq!(seeded.threads, Some(2));
        assert_eq!(seeded.block_hops, 4);
        assert!(seeded.profile);
        assert!(!seeded.scenario);

        let equals = parse_args(["model.onnx".to_owned(), "--block-hops=16".to_owned()])
            .expect("equals flag");
        assert_eq!(equals.block_hops, 16);

        assert!(parse_args(["model.onnx".to_owned(), "--block-hops".to_owned()]).is_err());
        assert!(parse_args([
            "model.onnx".to_owned(),
            "--block-hops".to_owned(),
            "0".to_owned(),
        ])
        .is_err());
        assert!(parse_args([
            "model.onnx".to_owned(),
            "--block-hops".to_owned(),
            "65".to_owned(),
        ])
        .is_err());
    }

    #[test]
    fn parse_args_accepts_scenario_flags() {
        let args = parse_args(
            [
                "model.onnx",
                "--decks",
                "1",
                "--seeks",
                "3",
                "--seconds",
                "60",
                "--ep",
                "cpu,xnnpack",
                "--jsonl",
                "/tmp/x.jsonl",
                "--label",
                "soak",
                "--source-speed",
                "1.5",
                "--device",
                "SM-P619",
                "--experiment",
                "E12",
            ]
            .map(str::to_owned),
        )
        .expect("scenario flags");
        assert_eq!(args.model, PathBuf::from("model.onnx"));
        assert_eq!(args.decks, 1);
        assert_eq!(args.seeks, 3);
        assert_eq!(args.seconds, Some(60));
        assert_eq!(args.ep, vec!["cpu".to_string(), "xnnpack".to_string()]);
        assert_eq!(args.jsonl, Some(PathBuf::from("/tmp/x.jsonl")));
        assert_eq!(args.label, "soak");
        assert_eq!(args.source_speed, 1.5);
        assert_eq!(args.device.as_deref(), Some("SM-P619"));
        assert_eq!(args.experiment, "E12");
        assert!(args.scenario);
    }

    #[test]
    fn parse_args_rejects_invalid_scenario_values() {
        let bad_cases: &[&[&str]] = &[
            &["model.onnx", "--decks", "0"],
            &["model.onnx", "--decks", "3"],
            &["model.onnx", "--seeks", "11"],
            &["model.onnx", "--seconds", "0"],
            &["model.onnx", "--seconds", "3601"],
            &["model.onnx", "--source-speed", "1.2"],
            &["model.onnx", "--ep", ""],
            &["model.onnx", "--ep="],
            &["model.onnx", "--profile", "--decks", "2"],
            &["model.onnx", "--decks", "2", "--seeks", "1"],
            &["model.onnx", "--jsonl", "--profile"],
            &["model.onnx", "--jsonl="],
            &["model.onnx", "--label", ""],
            &["model.onnx", "--device="],
            &["model.onnx", "100", "2", "--ep=xnnpack"],
            &["model.onnx", "--seconds=1", "--threads=0"],
            &["model.onnx", "100", "2", "--threads=4"],
        ];
        for case in bad_cases {
            let result = parse_args(case.iter().map(|arg| (*arg).to_owned()));
            assert!(result.is_err(), "expected rejection for {case:?}");
        }
    }

    #[cfg(unix)]
    #[test]
    fn parse_args_keeps_non_utf8_paths() {
        use std::os::unix::ffi::OsStringExt;

        let dir = tempfile::tempdir().expect("temp directory");
        let model = dir
            .path()
            .join(OsString::from_vec(b"model-\xff.onnx".to_vec()));
        let path = dir
            .path()
            .join(OsString::from_vec(b"row-\xfe.jsonl".to_vec()));
        let mut output = OsString::from("--jsonl=");
        output.push(&path);
        let args = parse_args([model.clone().into_os_string(), output]).expect("non-UTF-8 paths");
        assert_eq!(args.model, model);
        assert_eq!(args.jsonl, Some(path));
    }

    #[test]
    fn jsonl_rejects_the_input_model_through_a_path_alias() {
        let dir = tempfile::tempdir().expect("temp directory");
        let model = dir.path().join("model.onnx");
        let subdir = dir.path().join("subdir");
        std::fs::create_dir(&subdir).expect("create subdirectory");
        std::fs::write(&model, b"model contents").expect("write model");
        let alias = subdir.join("../model.onnx");

        for output in [alias, model.clone()] {
            let result = parse_args([model.as_os_str(), OsStr::new("--jsonl"), output.as_os_str()]);
            assert!(result.is_err(), "--jsonl would append to the model");
        }
        #[cfg(unix)]
        {
            let link = dir.path().join("link.jsonl");
            std::os::unix::fs::symlink(&model, &link).expect("link to model");
            let hardlink = dir.path().join("hardlink.jsonl");
            std::fs::hard_link(&model, &hardlink).expect("hardlink to model");
            for path in [link, hardlink] {
                assert!(validate_jsonl_path(&model, &path).is_err());
            }
        }
        let missing = dir.path().join("not-created");
        assert!(validate_jsonl_path(&model, &missing).is_ok());
        assert!(validate_jsonl_path(&missing, &subdir.join("../not-created")).is_err());
    }

    #[test]
    fn duration_only_runs_past_the_old_implicit_hop_cap() {
        use std::cell::Cell;

        let start = Instant::now();
        let clock = Cell::new(start);
        let args = parse_args(["model.onnx", "--block-hops=1", "--seconds=1", "--threads=4"])
            .expect("duration-only arguments");
        let run = time_blocks(
            &args,
            || start,
            || clock.get(),
            || {
                clock.set(clock.get() + Duration::from_millis(1));
                Ok(())
            },
        )
        .expect("timed run");

        assert_eq!(args.hops, None);
        assert_eq!(args.threads, Some(4));
        assert_eq!(run.samples_ms.len(), 1000);
        assert_eq!(run.stop_reason, StopReason::Duration);
    }

    #[test]
    fn duration_with_an_explicit_cap_stops_at_the_cap() {
        use std::cell::Cell;

        let start = Instant::now();
        let clock = Cell::new(start);
        let args = parse_args(["model.onnx", "17", "--seconds=1", "--block-hops=8"])
            .expect("capped duration arguments");
        let run = time_blocks(
            &args,
            || start,
            || clock.get(),
            || {
                clock.set(clock.get() + Duration::from_millis(1));
                Ok(())
            },
        )
        .expect("timed run");

        assert_eq!(run.samples_ms.len(), 3, "cap rounds up to a whole block");
        assert_eq!(run.stop_reason, StopReason::Hops);
    }

    #[test]
    fn delayed_deck_only_runs_for_the_remaining_shared_duration() {
        use std::cell::Cell;

        let start = Instant::now();
        let clock = Cell::new(start + Duration::from_millis(750));
        let args = parse_args(["model.onnx", "10", "--seconds=1", "--block-hops=1"])
            .expect("capped duration arguments");
        let run = time_blocks(
            &args,
            || start,
            || clock.get(),
            || {
                clock.set(clock.get() + Duration::from_millis(100));
                Ok(())
            },
        )
        .expect("timed run");

        assert_eq!(run.samples_ms.len(), 3);
        assert_eq!(run.finished - start, Duration::from_millis(1050));
        assert_eq!(run.stop_reason, StopReason::Duration);
    }

    #[test]
    fn staggered_decks_use_the_shared_window_and_worst_latencies() {
        let start = Instant::now();
        let timing = summarize_decks(
            start,
            vec![
                TimedBlocks {
                    started: start + Duration::from_millis(5),
                    finished: start + Duration::from_millis(27),
                    samples_ms: vec![2.5, 2.8],
                    stop_reason: StopReason::Duration,
                },
                TimedBlocks {
                    started: start + Duration::from_millis(20),
                    finished: start + Duration::from_millis(50),
                    samples_ms: vec![1.0, 1.1, 1.3, 2.0, 3.0],
                    stop_reason: StopReason::Duration,
                },
            ],
            1,
            4,
            1.5,
        );

        let row = serde_json::to_value(timing).expect("serialize scenario timing");
        assert_eq!(row["wall_seconds"], 0.05);
        assert_eq!(row["timed_hops"], 2);
        assert_eq!(row["per_deck"][1]["timed_hops"], 5);
        assert_eq!(row["per_deck"][1]["threads"], 4);
        assert_eq!(row["avg_hop_ms"], 11.0);
        assert_eq!(row["p50_hop_ms"], 2.5);
        assert_eq!(row["p95_hop_ms"], 3.0);
        assert_eq!(row["realtime_p50"], row["per_deck"][0]["realtime_p50"]);
        assert_eq!(row["realtime_p95"], row["per_deck"][1]["realtime_p95"]);
        assert!((row["aggregate_realtime"].as_f64().expect("aggregate") - 0.40635).abs() < 1e-5);
        assert_eq!(row["deadline_misses"], 4);
        assert_eq!(row["deadline_misses_1_0x"], 1);
        assert_eq!(row["deadline_misses_1_5x"], 4);
        assert_eq!(row["stop_reason"], "duration");
    }

    #[test]
    fn seek_warmup_blocks_rounds_up_to_whole_blocks() {
        assert_eq!(
            seek_warmup_blocks(8, LIVE_SEEK_WARMUP_FRAMES),
            (LIVE_SEEK_WARMUP_FRAMES as f64 / (8.0 * HOP as f64)).ceil() as usize
        );
        assert_eq!(seek_warmup_blocks(8, LIVE_SEEK_WARMUP_FRAMES), 87);
        assert_eq!(seek_warmup_blocks(1, LIVE_SEEK_WARMUP_FRAMES), 690);
    }
}
