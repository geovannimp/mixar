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
#[cfg(not(target_os = "android"))]
use analyzer_stems::preferred_execution_providers;
use analyzer_stems::{latency_stats, HopProfile, STEMGEN_AUDIO_INPUT, STEMGEN_STATE_OUTPUT_PREFIX};
#[cfg(target_os = "android")]
use analyzer_stems::{ANDROID_ORT_DYLIB, ORT_DYLIB_PATH_ENV};
use anyhow::{anyhow, bail, Context, Result};
use ort::environment::Environment;
use ort::ep::ExecutionProviderDispatch;
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;
use ort::value::{TensorRef, ValueType};

/// StemgenRT hop (samples per channel).
const HOP: usize = 128;
const SAMPLE_RATE: f64 = 44_100.0;
const WARMUP: usize = 10;

struct State {
    name: String,
    output_name: String,
    shape: Vec<usize>,
    data: Vec<f32>,
}

fn main() -> Result<()> {
    let mut args: Vec<String> = std::env::args().skip(1).collect();
    let profile = args.iter().any(|arg| arg == "--profile");
    args.retain(|arg| arg != "--profile");
    let mut args = args.into_iter();
    let model = PathBuf::from(
        args.next()
            .context("usage: live_ep_bench <model.onnx> [hops] [threads] [--profile]")?,
    );
    let hops: usize = args.next().map_or(Ok(300), |raw| raw.parse())?;
    // Optional override for thread-count experiments; defaults to the live path.
    let threads: Option<usize> = args.next().map(|raw| raw.parse()).transpose()?;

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
        "model={} hops={} threads={:?} cascade={:?}",
        model.display(),
        hops,
        threads,
        preferred_ep_labels()
    );

    for (label, ep) in candidates() {
        let Some(ep) = ep else {
            println!("ep={label} available=false");
            continue;
        };
        match run_ep(&env, &model, label, ep, threads, hops, profile) {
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

/// Every execution provider this build can name. On Android the full list is
/// probed against the loaded runtime, so a custom ONNX Runtime with ACL/QNN/TVM/
/// Azure is benchmarked without code changes; entries the runtime lacks print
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

        vec![
            probe!(NNAPI, analyzer_stems::NNAPI_EP_LABEL),
            probe!(XNNPACK, analyzer_stems::XNNPACK_EP_LABEL),
            probe!(ACL, analyzer_stems::ACL_EP_LABEL),
            (analyzer_stems::QNN_EP_LABEL, qnn_ep()),
            probe!(TVM, analyzer_stems::TVM_EP_LABEL),
            probe!(Azure, analyzer_stems::AZURE_EP_LABEL),
            (
                analyzer_stems::CPU_EP_LABEL,
                Some(ort::ep::CPU::default().build()),
            ),
        ]
    }
    #[cfg(not(target_os = "android"))]
    {
        preferred_ep_labels()
            .into_iter()
            .zip(preferred_execution_providers())
            .map(|(label, ep)| (label, Some(ep)))
            .collect()
    }
}

/// QNN needs backend/perf tuning to be meaningful. Defaults mirror ORT (HTP
/// backend, fp16 as compiled), overridable per run:
/// `MIXAR_QNN_BACKEND`, `MIXAR_QNN_PERF` (burst/balanced/high/sustained),
/// `MIXAR_QNN_FP16` (0/1), `MIXAR_QNN_HTP_ARCH`.
#[cfg(target_os = "android")]
fn qnn_ep() -> Option<ExecutionProviderDispatch> {
    use ort::ep::ExecutionProvider as _;

    if !ort::ep::QNN::is_available().unwrap_or(false) {
        return None;
    }
    // Env tuning (MIXAR_QNN_PERF/FP16/BACKEND/HTP_ARCH) lives in the library so
    // the app and this bench build the same provider.
    analyzer_stems::execution_provider(analyzer_stems::QNN_EP_LABEL)
}

fn run_ep(
    env: &Environment,
    model: &Path,
    label: &str,
    ep: ExecutionProviderDispatch,
    threads: Option<usize>,
    hops: usize,
    profile: bool,
) -> Result<(f64, usize)> {
    // Shared with `stemgen::commit_session`, so the benchmark measures the
    // same thread policy production runs.
    let intra_threads = analyzer_stems::intra_threads_for(label, threads)?;
    let builder = Session::builder(env)
        .context("session builder")?
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(|err| anyhow!("optimization level: {err}"))?
        .with_intra_threads(intra_threads)
        .map_err(|err| anyhow!("intra threads: {err}"))?;
    let mut session = builder
        .with_inter_threads(1)
        .map_err(|err| anyhow!("inter threads: {err}"))?
        .with_execution_providers([ep])
        .map_err(|err| anyhow!("register EP: {err}"))?
        .commit_from_file(model)
        .with_context(|| format!("load {}", model.display()))?;

    let mut states = Vec::new();
    for input in session.inputs() {
        if input.name() == STEMGEN_AUDIO_INPUT {
            continue;
        }
        let ValueType::Tensor { shape, .. } = input.dtype() else {
            bail!("state '{}' is not a tensor", input.name());
        };
        let dims: Vec<usize> = shape
            .iter()
            .map(|d| if *d > 0 { *d as usize } else { 1 })
            .collect();
        let len: usize = dims.iter().product();
        let name = input.name().to_owned();
        states.push(State {
            output_name: format!("{STEMGEN_STATE_OUTPUT_PREFIX}{name}"),
            name,
            shape: dims,
            data: vec![0.0; len],
        });
    }

    let audio = vec![0.0f32; 2 * HOP];

    if profile {
        return run_profiled(&mut session, &mut states, &audio, hops, intra_threads);
    }

    let hop = |session: &mut Session, states: &mut Vec<State>| -> Result<()> {
        let mut inputs: Vec<(&str, TensorRef<f32>)> = Vec::with_capacity(states.len() + 1);
        inputs.push((
            STEMGEN_AUDIO_INPUT,
            TensorRef::from_array_view(([1usize, 2, HOP], &audio[..])).context("audio tensor")?,
        ));
        for state in states.iter() {
            inputs.push((
                state.name.as_str(),
                TensorRef::from_array_view((state.shape.as_slice(), state.data.as_slice()))
                    .with_context(|| format!("state tensor '{}'", state.name))?,
            ));
        }
        let outputs = session.run(inputs).context("run")?;
        for state in states.iter_mut() {
            let value = outputs
                .get(&state.output_name)
                .ok_or_else(|| anyhow!("missing output '{}'", state.output_name))?;
            let (_, next) = value.try_extract_tensor::<f32>().context("extract state")?;
            state.data.copy_from_slice(next);
        }
        Ok(())
    };

    for _ in 0..WARMUP {
        hop(&mut session, &mut states)?;
    }
    let mut samples_ms = Vec::with_capacity(hops);
    let started = Instant::now();
    for _ in 0..hops {
        let hop_started = Instant::now();
        hop(&mut session, &mut states)?;
        samples_ms.push(hop_started.elapsed().as_secs_f64() * 1000.0);
    }
    let elapsed_ms = started.elapsed().as_secs_f64() * 1000.0;
    if let Some(stats) = latency_stats(&samples_ms) {
        let budget_ms = HOP as f64 / SAMPLE_RATE * 1000.0;
        println!(
            "  avg_hop_ms={:.2} p50_ms={:.2} p95_ms={:.2} realtime_p50={:.2} realtime_p95={:.2}",
            elapsed_ms / hops as f64,
            stats.p50_ms,
            stats.p95_ms,
            budget_ms / stats.p50_ms,
            budget_ms / stats.p95_ms
        );
    }
    Ok((elapsed_ms / hops as f64, intra_threads))
}

fn add_profile(total: &mut HopProfile, sample: HopProfile) {
    total.construct_ms += sample.construct_ms;
    total.run_ms += sample.run_ms;
    total.extract_ms += sample.extract_ms;
    total.copy_ms += sample.copy_ms;
    total.publish_ms += sample.publish_ms;
}

/// Full live-hop profiling loop: construct, run, extract, permute/state-copy,
/// and publish into a scratch ring so every stage has a measured cost.
fn run_profiled(
    session: &mut Session,
    states: &mut Vec<State>,
    audio: &[f32],
    hops: usize,
    intra_threads: usize,
) -> Result<(f64, usize)> {
    let ring = audio_core::LiveStemRing::new(SAMPLE_RATE as u32, 1 << 19);
    let mut publish_at = 0u64;
    let mut hop =
        |session: &mut Session, states: &mut Vec<State>, profile: &mut HopProfile| -> Result<()> {
            let construct_started = Instant::now();
            let mut inputs: Vec<(&str, TensorRef<f32>)> = Vec::with_capacity(states.len() + 1);
            inputs.push((
                STEMGEN_AUDIO_INPUT,
                TensorRef::from_array_view(([1usize, 2, HOP], audio)).context("audio tensor")?,
            ));
            for state in states.iter() {
                inputs.push((
                    state.name.as_str(),
                    TensorRef::from_array_view((state.shape.as_slice(), state.data.as_slice()))
                        .with_context(|| format!("state tensor '{}'", state.name))?,
                ));
            }
            profile.construct_ms += construct_started.elapsed().as_secs_f64() * 1000.0;

            let run_started = Instant::now();
            let outputs = session.run(inputs).context("run")?;
            profile.run_ms += run_started.elapsed().as_secs_f64() * 1000.0;

            let extract_started = Instant::now();
            let separated = outputs
                .get("separated_chunk")
                .ok_or_else(|| anyhow!("missing output 'separated_chunk'"))?;
            let (shape, data) = separated
                .try_extract_tensor::<f32>()
                .context("extract output")?;
            if shape.as_ref() != [1i64, 4, 2, HOP as i64] {
                bail!("unexpected output shape {shape:?}");
            }
            profile.extract_ms += extract_started.elapsed().as_secs_f64() * 1000.0;

            let copy_started = Instant::now();
            let mut out: [Vec<f32>; 4] = std::array::from_fn(|_| vec![0.0; HOP * 2]);
            for (stem, stem_out) in out.iter_mut().enumerate() {
                for channel in 0..2 {
                    let base = (stem * 2 + channel) * HOP;
                    for frame in 0..HOP {
                        stem_out[frame * 2 + channel] = data[base + frame];
                    }
                }
            }
            for state in states.iter_mut() {
                let value = outputs
                    .get(&state.output_name)
                    .ok_or_else(|| anyhow!("missing output '{}'", state.output_name))?;
                let (_, next) = value
                    .try_extract_tensor::<f32>()
                    .with_context(|| format!("extract state '{}'", state.output_name))?;
                state.data.copy_from_slice(next);
            }
            profile.copy_ms += copy_started.elapsed().as_secs_f64() * 1000.0;

            let publish_started = Instant::now();
            let stems: [&[f32]; 4] = [&out[0], &out[1], &out[3], &out[2]];
            ring.publish(publish_at, HOP, &stems);
            publish_at += HOP as u64;
            profile.publish_ms += publish_started.elapsed().as_secs_f64() * 1000.0;
            Ok(())
        };

    let mut warmup_profile = HopProfile::default();
    for _ in 0..WARMUP {
        hop(session, states, &mut warmup_profile)?;
    }
    let mut samples_ms = Vec::with_capacity(hops);
    let mut total = HopProfile::default();
    let started = Instant::now();
    for _ in 0..hops {
        let hop_started = Instant::now();
        let mut sample = HopProfile::default();
        hop(session, states, &mut sample)?;
        add_profile(&mut total, sample);
        samples_ms.push(hop_started.elapsed().as_secs_f64() * 1000.0);
    }
    let elapsed_ms = started.elapsed().as_secs_f64() * 1000.0;
    let inv = 1.0 / hops as f64;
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
            elapsed_ms / hops as f64,
            stats.p50_ms,
            stats.p95_ms,
            budget_ms / stats.p50_ms,
            budget_ms / stats.p95_ms
        );
    }
    Ok((elapsed_ms / hops as f64, intra_threads))
}
