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
//! Scenario flags (`--decks`, `--seeks`, `--seconds`, `--ep`, `--jsonl`,
//! `--label`, `--source-speed`, `--device`, `--experiment`) run the device
//! matrix scenarios and append one JSONL row per measured provider.

use std::fs::OpenOptions;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use analyzer_stems::preferred_ep_labels;
use analyzer_stems::{
    detect_git_sha, intra_threads_for, latency_stats, parse_vm_hwm_kib, publish_stems_range,
    sha256_file_hex, unroll_stemgen_model, HopProfile, MultiHopSession, DEFAULT_STEMGEN_BLOCK_HOPS,
    LIVE_SEEK_WARMUP_FRAMES, MAX_STEMGEN_BLOCK_HOPS,
};
#[cfg(target_os = "android")]
use analyzer_stems::{ANDROID_ORT_DYLIB, ORT_DYLIB_PATH_ENV};
use anyhow::{anyhow, bail, Context, Result};
use ort::environment::Environment;
use ort::ep::ExecutionProviderDispatch;
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;
use serde::{Deserialize, Serialize};

/// StemgenRT hop (samples per channel).
const HOP: usize = 128;
const SAMPLE_RATE: f64 = 44_100.0;
const WARMUP: usize = 10;
/// Upper bound on timed hops so the bench never reserves an unbounded buffer.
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
    hops: usize,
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

const USAGE: &str = "usage: live_ep_bench <model.onnx> [hops] [threads] [--block-hops N] [--profile] [--decks 1|2] [--seeks N] [--seconds N] [--ep LABEL[,LABEL]] [--jsonl PATH] [--label TEXT] [--source-speed 1.0|1.5] [--device TEXT] [--experiment TEXT]";

fn take_flag_value(
    args: &mut impl Iterator<Item = String>,
    arg: &str,
    name: &str,
) -> Result<Option<String>> {
    if arg == name {
        return args
            .next()
            .map(Some)
            .with_context(|| format!("{name} needs a value"));
    }
    Ok(arg
        .strip_prefix(name)
        .and_then(|rest| rest.strip_prefix('='))
        .map(str::to_owned))
}

fn parse_args(args: impl IntoIterator<Item = String>) -> Result<BenchArgs> {
    let mut positionals = Vec::new();
    let mut profile = false;
    let mut block_hops = DEFAULT_STEMGEN_BLOCK_HOPS;
    let mut decks = 1usize;
    let mut seeks = 0usize;
    let mut seconds = None;
    let mut ep = Vec::new();
    let mut jsonl = None;
    let mut label = String::new();
    let mut source_speed = 1.0f64;
    let mut device = None;
    let mut experiment = DEFAULT_EXPERIMENT.to_string();
    let mut scenario = false;
    let mut args = args.into_iter();
    while let Some(arg) = args.next() {
        if arg == "--profile" {
            profile = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--block-hops")? {
            block_hops = raw.parse().context("--block-hops value")?;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--decks")? {
            decks = raw.parse().context("--decks value")?;
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--seeks")? {
            seeks = raw.parse().context("--seeks value")?;
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--seconds")? {
            seconds = Some(raw.parse().context("--seconds value")?);
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--ep")? {
            ep = validate_ep(&raw)?;
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--jsonl")? {
            jsonl = Some(PathBuf::from(raw));
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--label")? {
            label = raw;
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--source-speed")? {
            source_speed = raw.parse().context("--source-speed value")?;
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--device")? {
            device = Some(raw);
            scenario = true;
        } else if let Some(raw) = take_flag_value(&mut args, &arg, "--experiment")? {
            experiment = raw;
            scenario = true;
        } else if arg.starts_with("--") {
            bail!("unknown flag {arg}; {USAGE}");
        } else {
            positionals.push(arg);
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
    let mut positionals = positionals.into_iter();
    let model = PathBuf::from(positionals.next().context(USAGE)?);
    let hops = positionals
        .next()
        .map_or(Ok(300), |raw| raw.parse())
        .context("hops value")?;
    let hops = validate_hops(hops)?;
    let threads = positionals
        .next()
        .map(|raw| raw.parse())
        .transpose()
        .context("threads value")?;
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
        let path =
            std::env::var(ORT_DYLIB_PATH_ENV).unwrap_or_else(|_| ANDROID_ORT_DYLIB.to_owned());
        ort::init_from(&path).with_context(|| format!("load {path}"))?
    };
    #[cfg(not(target_os = "android"))]
    let builder = ort::init();
    builder.build().context("ort environment")
}

fn main() -> Result<()> {
    let args = parse_args(std::env::args().skip(1))?;
    // Scenario flags are validated before any model read, including EP
    // availability, which needs the loaded ORT runtime.
    let scenario_env = if args.scenario {
        Some(init_ort_env()?)
    } else {
        None
    };
    let selected = if args.scenario {
        Some(select_candidates(&args.ep, candidates())?)
    } else {
        None
    };
    let model_bytes =
        std::fs::read(&args.model).with_context(|| format!("read {}", args.model.display()))?;
    let unrolled = unroll_stemgen_model(&model_bytes, args.block_hops)?;
    let env = match scenario_env {
        Some(env) => env,
        None => init_ort_env()?,
    };

    if !args.scenario {
        return run_legacy(&env, &args, &unrolled);
    }

    let model_sha256 = Some(
        sha256_file_hex(&args.model).with_context(|| format!("hash {}", args.model.display()))?,
    );
    println!(
        "model={} hops={} block_hops={} threads={:?} cascade={:?} decks={} seeks={} seconds={:?} source_speed={} ep_filter={:?}",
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

    for (label, available) in selected.expect("scenario candidates") {
        if !available {
            println!("ep={label} available=false");
            continue;
        }
        run_scenario_ep(&env, &args, &unrolled, label, model_sha256.as_deref())
            .with_context(|| format!("scenario ep={label}"))?;
    }
    Ok(())
}

/// Existing no-flag path, kept byte-for-byte identical.
fn run_legacy(env: &Environment, args: &BenchArgs, unrolled: &[u8]) -> Result<()> {
    println!(
        "model={} hops={} block_hops={} threads={:?} cascade={:?}",
        args.model.display(),
        args.hops,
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
                hops: args.hops,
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

fn select_candidates(
    requested: &[String],
    candidates: Vec<(&'static str, Option<ExecutionProviderDispatch>)>,
) -> Result<Vec<(&'static str, bool)>> {
    let known: Vec<&str> = candidates.iter().map(|(label, _)| *label).collect();
    if requested.is_empty() {
        return Ok(candidates
            .into_iter()
            .map(|(label, ep)| (label, ep.is_some()))
            .collect());
    }
    let mut selected = Vec::with_capacity(requested.len());
    for wanted in requested {
        let Some((label, ep)) = candidates
            .iter()
            .find(|(label, _)| *label == wanted.as_str())
        else {
            bail!(
                "unknown --ep label '{wanted}'; known labels: {}",
                known.join(", ")
            );
        };
        if ep.is_none() {
            bail!(
                "--ep label '{wanted}' is unavailable; known labels: {}",
                known.join(", ")
            );
        }
        selected.push((*label, true));
    }
    Ok(selected)
}

fn build_multi_session(
    env: &Environment,
    model: &Path,
    unrolled: &[u8],
    ep: ExecutionProviderDispatch,
    intra_threads: usize,
    block_hops: usize,
) -> Result<MultiHopSession> {
    let builder = Session::builder(env)
        .context("session builder")?
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(|err| anyhow!("optimization level: {err}"))?
        .with_intra_threads(intra_threads)
        .map_err(|err| anyhow!("intra threads: {err}"))?;
    let session = builder
        .with_inter_threads(1)
        .map_err(|err| anyhow!("inter threads: {err}"))?
        .with_execution_providers([ep])
        .map_err(|err| anyhow!("register EP: {err}"))?
        .commit_from_memory(unrolled)
        .with_context(|| format!("load {}", model.display()))?;
    MultiHopSession::new(session, block_hops)
}

fn build_session_for_label(
    env: &Environment,
    model: &Path,
    unrolled: &[u8],
    label: &str,
    intra_threads: usize,
    block_hops: usize,
) -> Result<MultiHopSession> {
    let ep = analyzer_stems::execution_provider(label)
        .ok_or_else(|| anyhow!("execution provider {label} is unavailable"))?;
    build_multi_session(env, model, unrolled, ep, intra_threads, block_hops)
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
    let mut hop = build_multi_session(env, model, unrolled, ep, intra_threads, block_hops)?;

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

/// Count timed blocks whose per-hop cost exceeds the playback budget.
fn deadline_misses(samples_ms: &[f64], budget_ms: f64) -> usize {
    samples_ms.iter().filter(|&&ms| ms > budget_ms).count()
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

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct DeckRecord {
    deck: usize,
    threads: usize,
    timed_hops: usize,
    wall_seconds: f64,
    avg_hop_ms: f64,
    p50_hop_ms: f64,
    p95_hop_ms: f64,
    realtime_p50: f64,
    realtime_p95: f64,
    deadline_misses: usize,
    seek_count: usize,
    seek_p50_ms: Option<f64>,
    seek_p95_ms: Option<f64>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct ScenarioRecord {
    experiment: String,
    git_sha: Option<String>,
    model_sha256: Option<String>,
    device: Option<String>,
    ep: String,
    threads: Option<usize>,
    block_hops: usize,
    decks: usize,
    source_speed: f64,
    requested_hops: usize,
    timed_hops: usize,
    wall_seconds: f64,
    avg_hop_ms: f64,
    p50_hop_ms: f64,
    p95_hop_ms: f64,
    realtime_p50: f64,
    realtime_p95: f64,
    deadline_misses: usize,
    seek_count: usize,
    seek_p50_ms: Option<f64>,
    seek_p95_ms: Option<f64>,
    peak_rss_mib: Option<f64>,
    per_deck: Vec<DeckRecord>,
    notes: Option<String>,
}

struct DeckOptions {
    hops: usize,
    block_hops: usize,
    seconds: Option<u64>,
    source_speed: f64,
    seeks: usize,
    profile: bool,
}

struct DeckResult {
    record: DeckRecord,
    samples_ms: Vec<f64>,
    seek_ms: Vec<f64>,
}

fn run_deck(
    hop: &mut MultiHopSession,
    audio: &[f32],
    options: &DeckOptions,
    deck: usize,
    intra_threads: usize,
) -> Result<DeckResult> {
    let block_hops = options.block_hops;
    let block_frames = block_hops * HOP;
    let warmup_blocks = WARMUP.div_ceil(block_hops);
    for _ in 0..warmup_blocks {
        hop.run_block(audio)?;
    }

    let timed_limit = options.hops.div_ceil(block_hops);
    let ring = options
        .profile
        .then(|| audio_core::LiveStemRing::new(SAMPLE_RATE as u32, 1 << 19));
    let mut publish_at = 0u64;
    let mut total_profile = HopProfile::default();
    let mut samples_ms = Vec::with_capacity(timed_limit);
    let started = Instant::now();
    let seconds_limit = options.seconds.map(Duration::from_secs);
    while samples_ms.len() < timed_limit {
        if seconds_limit.is_some_and(|limit| started.elapsed() >= limit) {
            break;
        }
        let block_started = Instant::now();
        if let Some(ring) = ring.as_ref() {
            let mut sample = HopProfile::default();
            let out = hop.run_block_profiled(audio, &mut sample)?;
            let publish_started = Instant::now();
            publish_stems_range(ring, &out, 0, publish_at, block_frames);
            publish_at += block_frames as u64;
            sample.publish_ms += publish_started.elapsed().as_secs_f64() * 1000.0;
            add_profile(&mut total_profile, sample);
        } else {
            hop.run_block(audio)?;
        }
        samples_ms.push(block_started.elapsed().as_secs_f64() * 1000.0 / block_hops as f64);
    }
    let elapsed = started.elapsed();
    let timed_hops = samples_ms.len() * block_hops;
    if ring.is_some() && timed_hops > 0 {
        let inv = 1.0 / timed_hops as f64;
        println!(
            "  deck={deck} profile_ms construct={:.3} run={:.3} extract={:.3} copy={:.3} publish={:.3}",
            total_profile.construct_ms * inv,
            total_profile.run_ms * inv,
            total_profile.extract_ms * inv,
            total_profile.copy_ms * inv,
            total_profile.publish_ms * inv
        );
    }

    let stats = latency_stats(&samples_ms);
    let avg_hop_ms = if timed_hops == 0 {
        0.0
    } else {
        elapsed.as_secs_f64() * 1000.0 / timed_hops as f64
    };
    let p50_hop_ms = stats.map_or(0.0, |stats| stats.p50_ms);
    let p95_hop_ms = stats.map_or(0.0, |stats| stats.p95_ms);
    let base_budget_ms = HOP as f64 / SAMPLE_RATE * 1000.0;
    let deadline_budget_ms = base_budget_ms / options.source_speed;
    let misses = deadline_misses(&samples_ms, deadline_budget_ms);
    let realtime_p50 = if p50_hop_ms > 0.0 {
        base_budget_ms / p50_hop_ms
    } else {
        0.0
    };
    let realtime_p95 = if p95_hop_ms > 0.0 {
        base_budget_ms / p95_hop_ms
    } else {
        0.0
    };

    let replay_blocks = seek_warmup_blocks(block_hops, LIVE_SEEK_WARMUP_FRAMES);
    let mut seek_ms = Vec::with_capacity(options.seeks);
    for _ in 0..options.seeks {
        let seek_started = Instant::now();
        hop.reset();
        for _ in 0..replay_blocks {
            hop.run_block(audio)?;
        }
        hop.run_block(audio)?;
        seek_ms.push(seek_started.elapsed().as_secs_f64() * 1000.0);
    }
    let seek_stats = latency_stats(&seek_ms);
    let record = DeckRecord {
        deck,
        threads: intra_threads,
        timed_hops,
        wall_seconds: elapsed.as_secs_f64(),
        avg_hop_ms,
        p50_hop_ms,
        p95_hop_ms,
        realtime_p50,
        realtime_p95,
        deadline_misses: misses,
        seek_count: seek_ms.len(),
        seek_p50_ms: seek_stats.map(|stats| stats.p50_ms),
        seek_p95_ms: seek_stats.map(|stats| stats.p95_ms),
    };
    Ok(DeckResult {
        record,
        samples_ms,
        seek_ms,
    })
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
    env: &Environment,
    args: &BenchArgs,
    unrolled: &[u8],
    label: &str,
    model_sha256: Option<&str>,
) -> Result<()> {
    let intra_threads = intra_threads_for(label, args.threads)?;
    let mut sessions = Vec::with_capacity(args.decks);
    for _ in 0..args.decks {
        sessions.push(build_session_for_label(
            env,
            &args.model,
            unrolled,
            label,
            intra_threads,
            args.block_hops,
        )?);
    }
    let options = DeckOptions {
        hops: args.hops,
        block_hops: args.block_hops,
        seconds: args.seconds,
        source_speed: args.source_speed,
        seeks: args.seeks,
        profile: args.profile,
    };
    let audio = vec![0.0f32; 2 * args.block_hops * HOP];
    let results = if args.decks == 1 {
        let mut hop = sessions.pop().expect("one session");
        vec![run_deck(&mut hop, &audio, &options, 0, intra_threads)?]
    } else {
        std::thread::scope(|scope| -> Result<Vec<DeckResult>> {
            let handles: Vec<_> = sessions
                .into_iter()
                .enumerate()
                .map(|(index, mut hop)| {
                    let audio = &audio;
                    let options = &options;
                    scope.spawn(move || run_deck(&mut hop, audio, options, index, intra_threads))
                })
                .collect();
            let mut results = Vec::with_capacity(handles.len());
            for handle in handles {
                results.push(
                    handle
                        .join()
                        .map_err(|_| anyhow!("deck thread panicked"))??,
                );
            }
            Ok(results)
        })?
    };

    let mut per_deck = Vec::with_capacity(results.len());
    let mut all_samples = Vec::new();
    let mut all_seeks = Vec::new();
    let mut timed_hops = 0usize;
    let mut wall_seconds = 0.0f64;
    for result in results {
        timed_hops += result.record.timed_hops;
        wall_seconds = wall_seconds.max(result.record.wall_seconds);
        all_samples.extend(result.samples_ms);
        all_seeks.extend(result.seek_ms);
        per_deck.push(result.record);
    }
    let stats = latency_stats(&all_samples);
    let avg_hop_ms = if all_samples.is_empty() {
        0.0
    } else {
        all_samples.iter().sum::<f64>() / all_samples.len() as f64
    };
    let p50_hop_ms = stats.map_or(0.0, |stats| stats.p50_ms);
    let p95_hop_ms = stats.map_or(0.0, |stats| stats.p95_ms);
    let base_budget_ms = HOP as f64 / SAMPLE_RATE * 1000.0;
    let deadline_budget_ms = base_budget_ms / args.source_speed;
    let realtime_p50 = if p50_hop_ms > 0.0 {
        base_budget_ms / p50_hop_ms
    } else {
        0.0
    };
    let realtime_p95 = if p95_hop_ms > 0.0 {
        base_budget_ms / p95_hop_ms
    } else {
        0.0
    };
    let seek_stats = latency_stats(&all_seeks);
    let record = ScenarioRecord {
        experiment: args.experiment.clone(),
        git_sha: detect_git_sha(),
        model_sha256: model_sha256.map(str::to_owned),
        device: args.device.clone(),
        ep: label.to_string(),
        threads: args.threads,
        block_hops: args.block_hops,
        decks: args.decks,
        source_speed: args.source_speed,
        requested_hops: args.hops,
        timed_hops,
        wall_seconds,
        avg_hop_ms,
        p50_hop_ms,
        p95_hop_ms,
        realtime_p50,
        realtime_p95,
        deadline_misses: deadline_misses(&all_samples, deadline_budget_ms),
        seek_count: all_seeks.len(),
        seek_p50_ms: seek_stats.map(|stats| stats.p50_ms),
        seek_p95_ms: seek_stats.map(|stats| stats.p95_ms),
        peak_rss_mib: peak_rss_mib(),
        per_deck,
        notes: Some(scenario_notes(&args.label, args.profile)),
    };

    println!(
        "ep={label} threads={intra_threads} decks={} requested_hops={} timed_hops={} wall_seconds={:.2} avg_hop_ms={avg_hop_ms:.2} p50_ms={p50_hop_ms:.2} p95_ms={p95_hop_ms:.2} realtime_p50={realtime_p50:.2} realtime_p95={realtime_p95:.2} deadline_misses={} seek_count={} seek_p50_ms={} seek_p95_ms={} peak_rss_mib={}",
        record.decks,
        record.requested_hops,
        record.timed_hops,
        record.wall_seconds,
        record.deadline_misses,
        record.seek_count,
        format_opt_ms(record.seek_p50_ms),
        format_opt_ms(record.seek_p95_ms),
        format_opt_ms(record.peak_rss_mib),
    );
    for deck in &record.per_deck {
        println!(
            "  deck={} threads={} timed_hops={} wall_seconds={:.2} avg_hop_ms={:.2} p50_ms={:.2} p95_ms={:.2} deadline_misses={} seek_count={} seek_p50_ms={} seek_p95_ms={}",
            deck.deck,
            deck.threads,
            deck.timed_hops,
            deck.wall_seconds,
            deck.avg_hop_ms,
            deck.p50_hop_ms,
            deck.p95_hop_ms,
            deck.deadline_misses,
            deck.seek_count,
            format_opt_ms(deck.seek_p50_ms),
            format_opt_ms(deck.seek_p95_ms),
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
        assert_eq!(default.hops, 300);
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
        assert_eq!(seeded.hops, 100);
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
                "2",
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
        assert_eq!(args.decks, 2);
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
        ];
        for case in bad_cases {
            let result = parse_args(case.iter().map(|arg| (*arg).to_owned()));
            assert!(result.is_err(), "expected rejection for {case:?}");
        }
    }

    #[test]
    fn deadline_misses_counts_blocks_over_budget() {
        let budget_ms = 2.0;
        assert_eq!(deadline_misses(&[], budget_ms), 0);
        assert_eq!(deadline_misses(&[1.0, 2.0, 2.5, 3.0], budget_ms), 2);
        assert_eq!(deadline_misses(&[2.0001], budget_ms), 1);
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

    fn sample_record() -> ScenarioRecord {
        ScenarioRecord {
            experiment: "E12".to_string(),
            git_sha: Some("abc123".to_string()),
            model_sha256: Some("deadbeef".to_string()),
            device: Some("SM-P619".to_string()),
            ep: "cpu".to_string(),
            threads: Some(4),
            block_hops: 8,
            decks: 2,
            source_speed: 1.5,
            requested_hops: 300,
            timed_hops: 304,
            wall_seconds: 0.9,
            avg_hop_ms: 2.8,
            p50_hop_ms: 2.7,
            p95_hop_ms: 3.4,
            realtime_p50: 1.07,
            realtime_p95: 0.85,
            deadline_misses: 2,
            seek_count: 3,
            seek_p50_ms: Some(2100.0),
            seek_p95_ms: Some(2300.0),
            peak_rss_mib: Some(512.0),
            per_deck: vec![DeckRecord {
                deck: 0,
                threads: 4,
                timed_hops: 152,
                wall_seconds: 0.9,
                avg_hop_ms: 2.8,
                p50_hop_ms: 2.7,
                p95_hop_ms: 3.4,
                realtime_p50: 1.07,
                realtime_p95: 0.85,
                deadline_misses: 1,
                seek_count: 3,
                seek_p50_ms: Some(2100.0),
                seek_p95_ms: Some(2300.0),
            }],
            notes: Some("deadline_misses are not audio underruns".to_string()),
        }
    }

    #[test]
    fn scenario_record_serializes_expected_keys() {
        let value = serde_json::to_value(sample_record()).expect("serialize");
        let object = value.as_object().expect("json object");
        let expected = [
            "experiment",
            "git_sha",
            "model_sha256",
            "device",
            "ep",
            "threads",
            "block_hops",
            "decks",
            "source_speed",
            "requested_hops",
            "timed_hops",
            "wall_seconds",
            "avg_hop_ms",
            "p50_hop_ms",
            "p95_hop_ms",
            "realtime_p50",
            "realtime_p95",
            "deadline_misses",
            "seek_count",
            "seek_p50_ms",
            "seek_p95_ms",
            "peak_rss_mib",
            "per_deck",
            "notes",
        ];
        assert_eq!(object.len(), expected.len());
        for key in expected {
            assert!(object.contains_key(key), "missing key {key}");
        }
        assert_eq!(object["decks"], 2);
        assert_eq!(object["seek_p95_ms"], 2300.0);
        assert!(object["per_deck"].is_array());
    }
}
