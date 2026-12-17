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

use std::path::{Path, PathBuf};
use std::time::Instant;

use analyzer_stems::preferred_ep_labels;
use analyzer_stems::{
    latency_stats, publish_stems_range, unroll_stemgen_model, HopProfile, MultiHopSession,
    DEFAULT_STEMGEN_BLOCK_HOPS, MAX_STEMGEN_BLOCK_HOPS,
};
#[cfg(target_os = "android")]
use analyzer_stems::{ANDROID_ORT_DYLIB, ORT_DYLIB_PATH_ENV};
use anyhow::{anyhow, bail, Context, Result};
use ort::environment::Environment;
use ort::ep::ExecutionProviderDispatch;
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;

/// StemgenRT hop (samples per channel).
const HOP: usize = 128;
const SAMPLE_RATE: f64 = 44_100.0;
const WARMUP: usize = 10;
/// Upper bound on timed hops so the bench never reserves an unbounded buffer.
const MAX_HOPS: usize = 1_000_000;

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

struct BenchArgs {
    model: PathBuf,
    hops: usize,
    threads: Option<usize>,
    block_hops: usize,
    profile: bool,
}

#[derive(Clone, Copy)]
struct RunOptions {
    hops: usize,
    threads: Option<usize>,
    block_hops: usize,
    profile: bool,
}

fn parse_args(args: impl IntoIterator<Item = String>) -> Result<BenchArgs> {
    const USAGE: &str =
        "usage: live_ep_bench <model.onnx> [hops] [threads] [--block-hops N] [--profile]";
    let mut positionals = Vec::new();
    let mut profile = false;
    let mut block_hops = DEFAULT_STEMGEN_BLOCK_HOPS;
    let mut args = args.into_iter();
    while let Some(arg) = args.next() {
        if arg == "--profile" {
            profile = true;
        } else if arg == "--block-hops" {
            let raw = args.next().context("--block-hops needs a value")?;
            block_hops = raw.parse().context("--block-hops value")?;
        } else if let Some(raw) = arg.strip_prefix("--block-hops=") {
            block_hops = raw.parse().context("--block-hops value")?;
        } else if arg.starts_with("--") {
            bail!("unknown flag {arg}; {USAGE}");
        } else {
            positionals.push(arg);
        }
    }
    let block_hops = validate_block_hops(block_hops)?;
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
    })
}

fn main() -> Result<()> {
    let BenchArgs {
        model,
        hops,
        threads,
        block_hops,
        profile,
    } = parse_args(std::env::args().skip(1))?;
    let model_bytes = std::fs::read(&model).with_context(|| format!("read {}", model.display()))?;
    let unrolled = unroll_stemgen_model(&model_bytes, block_hops)?;

    #[cfg(target_os = "android")]
    let builder = {
        let path =
            std::env::var(ORT_DYLIB_PATH_ENV).unwrap_or_else(|_| ANDROID_ORT_DYLIB.to_owned());
        ort::init_from(&path).with_context(|| format!("load {path}"))?
    };
    #[cfg(not(target_os = "android"))]
    let builder = ort::init();
    let env = builder.build().context("ort environment")?;

    println!(
        "model={} hops={} block_hops={} threads={:?} cascade={:?}",
        model.display(),
        hops,
        block_hops,
        threads,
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
            &env,
            &model,
            &unrolled,
            label,
            ep,
            RunOptions {
                hops,
                threads,
                block_hops,
                profile,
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
    let mut hop = MultiHopSession::new(session, block_hops)?;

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
}
