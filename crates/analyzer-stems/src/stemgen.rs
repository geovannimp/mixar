//! StemgenRT live separator: causal 128-sample-hop ONNX with 13 states.
//!
//! The model is a streaming filter, not an offline segment separator. It
//! consumes interleaved stereo at 44.1 kHz and writes the preceding 128-frame
//! hop to a [`LiveStemRing`]. The first forward pass is pre-roll and is
//! discarded, matching the upstream `StreamingSeparator` contract.
//!
//! The producer is intentionally independent of the deck's playback code: it
//! reads the already-decoded track, runs ahead of the published playhead, and
//! re-epochs on seeks. The deck keeps its own dry path, so a partially covered
//! ring simply falls back to the main mix.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use anyhow::{bail, Context, Result};
use audio_core::{LiveStemRing, LoadedAudio};
use ort::session::Session;
use ort::value::{TensorElementType, TensorRef, ValueType};
use tracing::{info, warn};

use crate::bench::HopBenchmark;
use crate::live::LiveSeparator;
use crate::resample_pcm::resample_interleaved_stereo;
use crate::stemgen_multi::{load_multi_session, MultiHopSession, DEFAULT_STEMGEN_BLOCK_HOPS};

/// Model sample rate.
pub(crate) const SAMPLE_RATE: u32 = 44_100;
/// Name of the model's audio input tensor (the live producer and the
/// benchmark must feed exactly this name).
pub const STEMGEN_AUDIO_INPUT: &str = "audio_chunk";

/// Prefix of the model's recurrent-state outputs (`next_<state>`).
pub const STEMGEN_STATE_OUTPUT_PREFIX: &str = "next_";
/// One model hop (samples per channel).
pub(crate) const HOP: usize = 128;
/// Four output stems.
pub(crate) const STEMS: usize = 4;
/// Producer may run this far ahead of the deck before sleeping.
///
/// The model runs at roughly 0.9–1.0× realtime, so a short lookahead starves
/// within seconds of playback and the deck stays on its dry mix for the rest of
/// the track. Buffering ahead while the deck is idle turns that cliff into a
/// couple of minutes of stems. The ring bounds it: see [`pacing_ahead`].
const MAX_AHEAD: u64 = 12 * SAMPLE_RATE as u64;

/// Frames the producer may stay ahead of the playhead, bounded by the ring.
///
/// `MAX_AHEAD` alone would evict the track start on a smaller ring, so leave a
/// full window behind the playhead: coverage stays usable for rewinds instead of
/// dropping the frames the deck still has to play.
fn pacing_ahead(ring: &LiveStemRing) -> u64 {
    let capacity = ring.capacity_frames() as u64;
    let window = capacity.saturating_sub(2 * HOP as u64) / 2;
    MAX_AHEAD.min(window.max(HOP as u64))
}

/// End frame of the next block publication, clamped to the track length so
/// the final tail is paced by the bytes it actually publishes.
fn prospective_publication_end(
    publish_at: u64,
    first: bool,
    block_frames: usize,
    total: u64,
) -> u64 {
    let publication = if first {
        block_frames.saturating_sub(HOP)
    } else {
        block_frames
    } as u64;
    let end = publish_at.saturating_add(publication).min(total);
    end.max(publish_at.min(total))
}
/// Frames the producer replays before re-epoching after a seek. Exposed so
/// benchmarks measure the same 2 s re-epoch path production runs.
pub const LIVE_SEEK_WARMUP_FRAMES: usize = 2 * 44_100;
/// Analysis context before a seek epoch. Long enough to refill the model's
/// audio histories and most of its recurrent state; exact offline parity is
/// only guaranteed from a track start.
const WARMUP: u64 = LIVE_SEEK_WARMUP_FRAMES as u64;
/// Poll interval while pacing or parked at EOF.
const POLL: Duration = Duration::from_millis(5);

pub(crate) struct State {
    pub(crate) name: String,
    pub(crate) output_name: String,
    pub(crate) shape: Vec<usize>,
    pub(crate) data: Vec<f32>,
}

/// Per-hop stage timing, filled only when a caller passes
/// `Some(&mut HopProfile)` to the hop path. All durations are milliseconds
/// accumulated over the calls that shared this profile.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct HopProfile {
    /// Audio/state tensor construction and input setup.
    pub construct_ms: f64,
    /// ONNX Runtime `Session::run`.
    pub run_ms: f64,
    /// Extracting the separated output tensor.
    pub extract_ms: f64,
    /// Output permutation plus recurrent-state extraction/copy.
    pub copy_ms: f64,
    /// Ring publication (measured by the caller around `publish`).
    pub publish_ms: f64,
}

/// One separation hop: audio in, the previous hop's four stems out.
///
/// The producer loop is generic over this so CI can drive it with a stub
/// instead of the 32 MB StemgenRT artifact.
trait HopRunner {
    /// Hops per `run` call (a block). Defaults to the single-hop model.
    fn block_hops(&self) -> usize {
        1
    }

    fn run(&mut self, audio: &[f32]) -> Result<[Vec<f32>; STEMS]>;

    /// Clear the carried recurrent state (seek / re-epoch).
    fn reset(&mut self);

    /// Execution provider this runner was built with (for throughput logs).
    fn ep_label(&self) -> &'static str {
        "stub"
    }
}

/// True when the playhead moved like a seek rather than normal playback.
///
/// `last_playhead` is the last observed value, so a producer that is merely
/// behind does not trigger a re-epoch; only a jump beyond the lookahead does.
/// A backward seek is detected against the resident coverage start (and the
/// epoch origin), so rewinding out of the published window re-epochs instead of
/// parking the producer behind the deck.
fn should_reepoch(
    playhead: u64,
    last_playhead: Option<u64>,
    epoch_start: u64,
    coverage_start: Option<u64>,
) -> bool {
    playhead < epoch_start
        || coverage_start.is_some_and(|start| playhead < start)
        || last_playhead.is_some_and(|previous| playhead > previous.saturating_add(MAX_AHEAD))
}

/// Start a StemgenRT producer for `audio` into `ring`.
///
/// `weights` must already exist; this function never downloads. The ring rate
/// must be 44.1 kHz (the model rate) and the audio must be stereo.
pub fn start_live_separator(
    weights: PathBuf,
    audio: Arc<LoadedAudio>,
    ring: Arc<LiveStemRing>,
) -> Result<LiveSeparator> {
    if audio.channels != 2 {
        bail!(
            "StemgenRT live separation requires interleaved stereo (got {} channels)",
            audio.channels
        );
    }
    if audio.sample_rate == 0 {
        bail!("StemgenRT live separation requires a non-zero sample rate");
    }
    if ring.rate() != SAMPLE_RATE {
        bail!(
            "StemgenRT live ring rate must be {SAMPLE_RATE} (got {})",
            ring.rate()
        );
    }

    let stop = Arc::new(AtomicBool::new(false));
    let thread_stop = Arc::clone(&stop);
    let thread_ring = Arc::clone(&ring);
    let handle = thread::Builder::new()
        .name("stemgen-live".into())
        .spawn(move || {
            let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                run(&weights, &audio, &thread_ring, &thread_stop);
            }));
            if let Err(payload) = result {
                let message = payload
                    .downcast_ref::<&str>()
                    .map(|s| (*s).to_owned())
                    .or_else(|| payload.downcast_ref::<String>().cloned())
                    .unwrap_or_else(|| "unknown panic".to_owned());
                warn!(error = %message, "StemgenRT live: producer panicked");
                thread_ring.close();
            }
        })
        .map_err(|e| anyhow::anyhow!("spawn StemgenRT live thread: {e}"))?;

    Ok(LiveSeparator::from_parts(stop, ring, handle))
}

#[cfg(test)]
pub(crate) fn load_session(weights: &Path) -> Result<(LiveHopSession, &'static str)> {
    // `load-dynamic` (Android) resolves the runtime here; the cascade probes it.
    crate::session::environment()?;

    let mut last_err = None;
    for (label, ep) in crate::ep::preferred_live_ep_cascade() {
        match commit_session(weights, label, ep) {
            Ok(loaded) => return Ok(loaded),
            Err(err) => {
                warn!(
                    ep = label,
                    error = %format!("{err:#}"),
                    "StemgenRT live: EP session failed; trying next"
                );
                last_err = Some(err);
            }
        }
    }
    Err(last_err
        .unwrap_or_else(|| anyhow::anyhow!("no ORT execution provider could load StemgenRT")))
}

/// Intra-op thread count for the live CPU session: half the cores, clamped to
/// 1..=4. The graph is mostly sequential, so more threads hurt (on a Galaxy S23
/// eight threads measured 2.5× the per-hop cost of four).
pub fn live_intra_threads() -> usize {
    std::thread::available_parallelism()
        .map(|n| (n.get() / 2).clamp(1, 4))
        .unwrap_or(1)
}

/// Effective intra-op thread count for a session on `label`.
///
/// XNNPACK runs its own intra-op pool, so a second ORT pool only contends and
/// it always gets one thread. Every other EP gets `requested` or the live
/// default ([`live_intra_threads`]: half the cores, capped at four, because the
/// graph is mostly sequential — measured 0.88x one thread, 1.00x four). A
/// requested count the policy would ignore is rejected so a caller cannot
/// report a thread budget it did not measure.
pub fn intra_threads_for(label: &str, requested: Option<usize>) -> Result<usize> {
    if label == crate::XNNPACK_EP_LABEL {
        if let Some(count) = requested {
            if count != 1 {
                bail!("xnnpack runs its own intra-op pool; pass threads=1 (got {count})");
            }
        }
        return Ok(1);
    }
    Ok(requested.unwrap_or_else(live_intra_threads))
}

fn state_output_name(name: &str) -> String {
    format!("{STEMGEN_STATE_OUTPUT_PREFIX}{name}")
}

/// Upper bound on one recurrent state's element count.
const MAX_STATE_ELEMENTS: usize = 1 << 24;

/// Convert `shape` to static positive dimensions and a checked element count,
/// rejecting dynamic, zero, or overflowing/oversized states.
fn state_shape_dims(shape: &[i64], name: &str) -> Result<(Vec<usize>, usize)> {
    let mut dims = Vec::with_capacity(shape.len());
    let mut len: usize = 1;
    for (axis, dim) in shape.iter().enumerate() {
        let dim = usize::try_from(*dim).map_err(|_| {
            anyhow::anyhow!(
                "StemgenRT state '{name}' has invalid dynamic dimension {dim} at axis {axis}"
            )
        })?;
        if dim == 0 {
            bail!("StemgenRT state '{name}' has zero dimension at axis {axis}");
        }
        dims.push(dim);
        len = len
            .checked_mul(dim)
            .ok_or_else(|| anyhow::anyhow!("StemgenRT state '{name}' element count overflow"))?;
        if len > MAX_STATE_ELEMENTS {
            bail!("StemgenRT state '{name}' has {len} elements (max {MAX_STATE_ELEMENTS})");
        }
    }
    Ok((dims, len))
}

/// Read recurrent-state names/shapes from the loaded graph and allocate zeroed
/// state buffers. Output names are precomputed here once per session.
pub(crate) fn collect_states(session: &Session) -> Result<Vec<State>> {
    let mut states = Vec::new();
    for input in session.inputs() {
        if input.name() == STEMGEN_AUDIO_INPUT {
            continue;
        }
        let ValueType::Tensor { ty, shape, .. } = input.dtype() else {
            bail!("StemgenRT state '{}' is not a tensor", input.name());
        };
        if *ty != TensorElementType::Float32 {
            bail!(
                "StemgenRT state '{}' must be float32, got {ty:?}",
                input.name()
            );
        }
        let (dims, len) = state_shape_dims(shape, input.name())?;
        let name = input.name().to_owned();
        states.push(State {
            output_name: state_output_name(&name),
            name,
            shape: dims,
            data: vec![0.0; len],
        });
    }
    if states.is_empty() {
        bail!("StemgenRT ONNX has no recurrent states");
    }
    for state in &states {
        let output = session
            .outputs()
            .iter()
            .find(|output| output.name() == state.output_name)
            .ok_or_else(|| {
                anyhow::anyhow!(
                    "StemgenRT ONNX is missing state output '{}'",
                    state.output_name
                )
            })?;
        let ValueType::Tensor { ty, shape, .. } = output.dtype() else {
            bail!(
                "StemgenRT state output '{}' is not a tensor",
                state.output_name
            );
        };
        if *ty != TensorElementType::Float32 {
            bail!(
                "StemgenRT state output '{}' must be float32, got {ty:?}",
                state.output_name
            );
        }
        let (out_dims, _) = state_shape_dims(shape, &state.output_name)?;
        if out_dims != state.shape {
            bail!(
                "StemgenRT state output '{}' shape {out_dims:?} does not match input '{}' shape {:?}",
                state.output_name,
                state.name,
                state.shape
            );
        }
    }
    if !session
        .outputs()
        .iter()
        .any(|output| output.name() == "separated_chunk")
    {
        bail!("StemgenRT ONNX is missing 'separated_chunk'");
    }
    Ok(states)
}

/// A loaded StemgenRT session plus its carried recurrent states.
///
/// Public so benchmarks can drive the exact production hop path with their own
/// session/thread/EP setup. [`LiveHopSession::run`] and
/// [`LiveHopSession::run_profiled`] share the same implementation; the
/// unprofiled path is what the live producer calls.
pub struct LiveHopSession {
    session: Session,
    states: Vec<State>,
}

impl LiveHopSession {
    /// Adopt `session`, reading its recurrent-state metadata once.
    pub fn new(session: Session) -> Result<Self> {
        let states = collect_states(&session)?;
        Ok(Self { session, states })
    }

    #[cfg(test)]
    fn from_parts(session: Session, states: Vec<State>) -> Self {
        Self { session, states }
    }

    /// Run one 128-frame hop against the real graph.
    pub fn run(&mut self, audio: &[f32]) -> Result<[Vec<f32>; STEMS]> {
        run_pass(&mut self.session, &mut self.states, audio, HOP, None)
    }

    /// Run one hop and accumulate its stage timings into `profile`.
    pub fn run_profiled(
        &mut self,
        audio: &[f32],
        profile: &mut HopProfile,
    ) -> Result<[Vec<f32>; STEMS]> {
        run_pass(
            &mut self.session,
            &mut self.states,
            audio,
            HOP,
            Some(profile),
        )
    }

    /// Clear the carried recurrent state (seek / re-epoch).
    pub fn reset(&mut self) {
        for state in self.states.iter_mut() {
            state.data.fill(0.0);
        }
    }

    #[cfg(test)]
    pub(crate) fn states(&self) -> &[State] {
        &self.states
    }
}

#[cfg(test)]
fn commit_session(
    weights: &Path,
    label: &'static str,
    ep: ort::ep::ExecutionProviderDispatch,
) -> Result<(LiveHopSession, &'static str)> {
    use ort::session::builder::GraphOptimizationLevel;

    let intra_threads = intra_threads_for(label, None)?;
    let builder = Session::builder(crate::session::environment()?)
        .context("StemgenRT ort Session::builder")?
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(|e| anyhow::anyhow!("StemgenRT ort optimization level: {e}"))?
        .with_intra_threads(intra_threads)
        .map_err(|e| anyhow::anyhow!("StemgenRT ort intra threads: {e}"))?;
    let session = builder
        .with_inter_threads(1)
        .map_err(|e| anyhow::anyhow!("StemgenRT ort inter threads: {e}"))?
        .with_execution_providers([ep])
        .map_err(|e| anyhow::anyhow!("StemgenRT ort register EP '{label}': {e}"))?
        .commit_from_file(weights)
        .with_context(|| format!("load StemgenRT ONNX {}", weights.display()))?;

    let states = collect_states(&session)?;
    info!(
        ep = label,
        states = states.len(),
        path = %weights.display(),
        "StemgenRT live: session ready"
    );
    Ok((LiveHopSession::from_parts(session, states), label))
}

/// The real model: one ONNX session plus its carried recurrent states.
struct OnnxRunner {
    hop: MultiHopSession,
    ep_label: &'static str,
}

impl HopRunner for OnnxRunner {
    fn block_hops(&self) -> usize {
        self.hop.block_hops()
    }

    /// Run one block. Returns the separated block, `[stem][interleaved]`.
    fn run(&mut self, audio: &[f32]) -> Result<[Vec<f32>; STEMS]> {
        self.hop.run_block(audio)
    }

    fn reset(&mut self) {
        self.hop.reset();
    }

    fn ep_label(&self) -> &'static str {
        self.ep_label
    }
}

/// Run one block of `frames` 128-sample hops against the ONNX graph.
///
/// The optional profile collects stage timings; when `None`, no timestamps or
/// profiling work run.
pub(crate) fn run_pass(
    session: &mut Session,
    states: &mut [State],
    audio: &[f32],
    frames: usize,
    mut profile: Option<&mut HopProfile>,
) -> Result<[Vec<f32>; STEMS]> {
    if audio.len() != 2 * frames {
        bail!("StemgenRT block must be {frames} stereo frames");
    }

    let construct_started = profile.is_some().then(Instant::now);
    let mut inputs: Vec<(&str, TensorRef<f32>)> = Vec::with_capacity(states.len() + 1);
    inputs.push((
        STEMGEN_AUDIO_INPUT,
        TensorRef::from_array_view(([1usize, 2, frames], audio))
            .context("StemgenRT audio tensor")?,
    ));
    for state in states.iter() {
        inputs.push((
            state.name.as_str(),
            TensorRef::from_array_view((state.shape.as_slice(), state.data.as_slice()))
                .with_context(|| format!("StemgenRT state tensor '{}'", state.name))?,
        ));
    }
    if let (Some(started), Some(profile)) = (construct_started, profile.as_deref_mut()) {
        profile.construct_ms += started.elapsed().as_secs_f64() * 1000.0;
    }

    let run_started = profile.is_some().then(Instant::now);
    let outputs = session.run(inputs).context("StemgenRT ort run")?;
    if let (Some(started), Some(profile)) = (run_started, profile.as_deref_mut()) {
        profile.run_ms += started.elapsed().as_secs_f64() * 1000.0;
    }

    let extract_started = profile.is_some().then(Instant::now);
    let separated = outputs
        .get("separated_chunk")
        .ok_or_else(|| anyhow::anyhow!("StemgenRT output missing 'separated_chunk'"))?;
    let (shape, data) = separated
        .try_extract_tensor::<f32>()
        .context("extract StemgenRT output")?;
    validate_separated_shape_for(shape, frames)?;
    if let (Some(started), Some(profile)) = (extract_started, profile.as_deref_mut()) {
        profile.extract_ms += started.elapsed().as_secs_f64() * 1000.0;
    }

    let copy_started = profile.is_some().then(Instant::now);
    let out = permute_stems_for(data, frames);

    for state in states.iter_mut() {
        let value = outputs
            .get(&state.output_name)
            .ok_or_else(|| anyhow::anyhow!("StemgenRT output missing '{}'", state.output_name))?;
        let (shape, next) = value
            .try_extract_tensor::<f32>()
            .with_context(|| format!("extract StemgenRT state '{}'", state.output_name))?;
        apply_state_output(state, shape, next)?;
    }
    if let (Some(started), Some(profile)) = (copy_started, profile) {
        profile.copy_ms += started.elapsed().as_secs_f64() * 1000.0;
    }

    Ok(out)
}

/// Expected shape of `separated_chunk`: `[1, STEMS, 2, HOP]`.
#[cfg(test)]
const SEPARATED_SHAPE: [i64; 4] = [1, STEMS as i64, 2, HOP as i64];

#[cfg(test)]
fn validate_separated_shape(shape: &[i64]) -> Result<()> {
    validate_separated_shape_for(shape, HOP)
}

pub(crate) fn validate_separated_shape_for(shape: &[i64], frames: usize) -> Result<()> {
    let expected = [1, STEMS as i64, 2, frames as i64];
    if shape != expected {
        bail!("unexpected StemgenRT output shape {shape:?}");
    }
    Ok(())
}

/// Copy one extracted state output into its carried buffer, checking that the
/// graph kept the state's declared shape (not only its element count).
pub(crate) fn apply_state_output(state: &mut State, shape: &[i64], next: &[f32]) -> Result<()> {
    let expected_shape: Vec<i64> = state.shape.iter().map(|&dim| dim as i64).collect();
    if shape != expected_shape.as_slice() {
        bail!(
            "StemgenRT state '{}' changed shape: {shape:?} != {expected_shape:?}",
            state.name
        );
    }
    if next.len() != state.data.len() {
        bail!(
            "StemgenRT state '{}' changed size: {} != {}",
            state.name,
            next.len(),
            state.data.len()
        );
    }
    state.data.copy_from_slice(next);
    Ok(())
}

/// Permute `[1, STEMS, 2, HOP]` model output into `[stem][interleaved]`.
#[cfg(test)]
fn permute_stems(data: &[f32]) -> [Vec<f32>; STEMS] {
    permute_stems_for(data, HOP)
}

pub(crate) fn permute_stems_for(data: &[f32], frames: usize) -> [Vec<f32>; STEMS] {
    let mut out: [Vec<f32>; STEMS] = std::array::from_fn(|_| vec![0.0; frames * 2]);
    for (stem, stem_out) in out.iter_mut().enumerate() {
        for channel in 0..2 {
            let base = (stem * 2 + channel) * frames;
            for frame in 0..frames {
                stem_out[frame * 2 + channel] = data[base + frame];
            }
        }
    }
    out
}

/// Benchmark a StemgenRT artifact: load a private CPU session, run a warm-up,
/// then time `hops` forward passes.
///
/// This never touches the live ring, the producer, or playback state, so it is
/// safe to run while the engine plays (but never from the audio callback).
pub(crate) fn benchmark(
    weights: &Path,
    hops: u32,
    warmup: u32,
    on_progress: Option<&dyn Fn(u32, u32)>,
) -> Result<HopBenchmark> {
    if hops == 0 {
        bail!("StemgenRT benchmark needs at least one timed hop");
    }
    let (hop, ep_label) = load_multi_session(weights, DEFAULT_STEMGEN_BLOCK_HOPS, None)?;
    let mut runner = OnnxRunner { hop, ep_label };
    measure_hops(&mut runner, hops, warmup, on_progress)
}

/// Time `hops` forward passes after `warmup` discarded ones.
///
/// Generic over the hop runner so tests drive it with the same stub as the
/// producer tests instead of the 32 MB artifact.
fn measure_hops(
    runner: &mut impl HopRunner,
    hops: u32,
    warmup: u32,
    on_progress: Option<&dyn Fn(u32, u32)>,
) -> Result<HopBenchmark> {
    let block_hops = runner.block_hops();
    if block_hops == 0 {
        bail!("StemgenRT runner reports zero block hops");
    }
    let block_hops_u32 = block_hops as u32;
    let warmup_blocks = warmup.div_ceil(block_hops_u32);
    let timed_blocks = hops.div_ceil(block_hops_u32);
    let total = warmup_blocks
        .saturating_add(timed_blocks)
        .saturating_mul(block_hops_u32);
    // A deterministic ramp keeps every hop's input non-constant, so the graph
    // cannot take a short-circuit and the recurrent states carry real values.
    let frames = block_hops * HOP;
    let mut audio = vec![0.0f32; 2 * frames];
    for (index, sample) in audio.iter_mut().enumerate() {
        *sample = (index as f32 / (2 * frames) as f32) * 0.02 - 0.01;
    }

    let mut completed_blocks = 0u32;
    let mut run_and_report = |completed_blocks: &mut u32| -> Result<()> {
        runner.run(&audio)?;
        *completed_blocks += 1;
        if let Some(progress) = on_progress {
            progress(completed_blocks.saturating_mul(block_hops_u32), total);
        }
        Ok(())
    };

    for _ in 0..warmup_blocks {
        run_and_report(&mut completed_blocks)?;
    }

    let start = Instant::now();
    for _ in 0..timed_blocks {
        run_and_report(&mut completed_blocks)?;
    }
    Ok(HopBenchmark::from_elapsed(
        start.elapsed(),
        timed_blocks.saturating_mul(block_hops_u32),
    ))
}

/// Publish one hop from `separated` at `source_frame` and advance the
/// published end. Truncates at `total`.
fn publish_hop_at(
    ring: &LiveStemRing,
    separated: &[Vec<f32>; STEMS],
    source_frame: usize,
    publish_at: &mut u64,
    total: u64,
) {
    if *publish_at >= total {
        return;
    }
    let valid = ((total - *publish_at) as usize).min(HOP);
    if valid > 0 {
        publish_stems_range(ring, separated, source_frame, *publish_at, valid);
        *publish_at += HOP as u64;
    }
}

/// Publish `valid` frames starting at `source_frame` of `separated` into the
/// ring at `start`, remapping model order to ring order.
pub fn publish_stems_range(
    ring: &LiveStemRing,
    separated: &[Vec<f32>; STEMS],
    source_frame: usize,
    start: u64,
    valid: usize,
) {
    let offset = source_frame * 2;
    let len = valid * 2;
    let stems: [&[f32]; STEMS] = [
        &separated[0][offset..offset + len],
        &separated[1][offset..offset + len],
        &separated[3][offset..offset + len],
        &separated[2][offset..offset + len],
    ];
    ring.publish(start, valid, &stems);
}

/// Publish one window's separated stems into the ring in ring stem order.
///
/// Model output order is Drums, Bass, Vocals, Other; the ring is Drums, Bass,
/// Other, Vocals (Mixar/NI order). Shared by production and the benchmark so
/// the remap cannot drift.
pub fn publish_stems(ring: &LiveStemRing, separated: &[Vec<f32>; STEMS], start: u64, valid: usize) {
    publish_stems_range(ring, separated, 0, start, valid);
}

fn run(weights: &Path, audio: &LoadedAudio, ring: &LiveStemRing, stop: &AtomicBool) {
    if stop.load(Ordering::Acquire) || ring.is_closed() {
        return;
    }
    let resampled;
    let pcm: &[f32] = if audio.sample_rate == SAMPLE_RATE {
        &audio.samples
    } else {
        match resample_interleaved_stereo(&audio.samples, audio.sample_rate, SAMPLE_RATE) {
            Ok(pcm) => {
                resampled = pcm;
                &resampled
            }
            Err(err) => {
                warn!(error = %err, "StemgenRT live: resample failed");
                ring.close();
                return;
            }
        }
    };

    let total = (pcm.len() / 2) as u64;
    if total == 0 {
        ring.close();
        return;
    }
    if stop.load(Ordering::Acquire) || ring.is_closed() {
        return;
    }

    // Capture the playhead before the potentially slow session build so a
    // superseded producer stops early and startup epochs around the deck's
    // current position instead of frame 0.
    let startup_playhead = ring.playhead().min(total);
    let (hop, ep_label) = match load_multi_session(weights, DEFAULT_STEMGEN_BLOCK_HOPS, Some(stop))
    {
        Ok(loaded) => loaded,
        Err(err) => {
            if stop.load(Ordering::Acquire) {
                return;
            }
            warn!(error = %format!("{err:#}"), "StemgenRT live: session failed");
            ring.close();
            return;
        }
    };
    if stop.load(Ordering::Acquire) || ring.is_closed() {
        return;
    }
    let playhead = ring.playhead().min(total);
    if playhead != startup_playhead {
        info!(
            startup_playhead,
            playhead, "StemgenRT live: playhead moved during session load"
        );
    }
    let mut runner = OnnxRunner { hop, ep_label };
    let mut state = ProducerState::starting_at(playhead);
    ring.reset(state.frame);

    pump(&mut runner, pcm, total, ring, stop, &mut state, u64::MAX);
}

/// Drive the producer loop: separate hops ahead of the playhead and publish
/// them into the ring. Generic over the hop runner so tests can substitute a
/// stub for the ONNX model.
/// Producer epoch state: where the stream is, what is published, and what
/// the last observed playhead was.
#[derive(Default)]
struct ProducerState {
    frame: u64,
    publish_at: u64,
    epoch_start: u64,
    first: bool,
    flushed: bool,
    last_playhead: Option<u64>,
}

impl ProducerState {
    #[cfg(test)]
    fn new() -> Self {
        Self {
            first: true,
            ..Self::default()
        }
    }

    /// Producer state whose first epoch starts at `playhead` (with warm-up
    /// context before it), including a nonzero track start.
    fn starting_at(playhead: u64) -> Self {
        let start = playhead.saturating_sub(WARMUP);
        Self {
            frame: start,
            publish_at: start,
            epoch_start: start,
            first: true,
            flushed: false,
            last_playhead: Some(playhead),
        }
    }
}

/// Rolling model-throughput meter: averaged hop cost and the realtime factor
/// (audio seconds produced per wall second of inference). A factor below 1.0
/// means the producer cannot stay ahead and the deck will fall back to the dry
/// mix; report it every few seconds so device logs answer "is it keeping up?".
struct Throughput {
    run: Duration,
    hops: u64,
    since: Instant,
}

impl Throughput {
    fn new() -> Self {
        Self {
            run: Duration::ZERO,
            hops: 0,
            since: Instant::now(),
        }
    }

    fn record(&mut self, elapsed: Duration, hops: u64) {
        self.run += elapsed;
        self.hops += hops;
    }

    fn report(&mut self, runner: &impl HopRunner) {
        if self.hops == 0 || self.since.elapsed() < Duration::from_secs(5) {
            return;
        }
        let per_hop = self.run.as_secs_f64() / self.hops as f64;
        let budget = HOP as f64 / SAMPLE_RATE as f64;
        let realtime = if per_hop > 0.0 { budget / per_hop } else { 0.0 };
        // One field set for both rows: the warn and info reports stay
        // greppable with the same keys and cannot drift apart.
        macro_rules! report {
            ($level:ident, $message:literal) => {
                tracing::$level!(
                    ep = runner.ep_label(),
                    hops = self.hops,
                    avg_hop_ms = per_hop * 1000.0,
                    realtime,
                    $message
                )
            };
        }
        if realtime < 1.0 {
            report!(warn, "StemgenRT live: producer is slower than realtime");
        } else {
            report!(info, "StemgenRT live: throughput");
        }
        self.run = Duration::ZERO;
        self.hops = 0;
        self.since = Instant::now();
    }
}

/// Run one hop through the throughput meter. Both the steady-state and the
/// flush path go through here so their timing and recording cannot drift.
fn timed_run(
    runner: &mut impl HopRunner,
    throughput: &mut Throughput,
    audio: &[f32],
) -> Result<[Vec<f32>; STEMS]> {
    let started = Instant::now();
    let result = runner.run(audio);
    throughput.record(started.elapsed(), runner.block_hops() as u64);
    result
}

fn pump(
    runner: &mut impl HopRunner,
    pcm: &[f32],
    total: u64,
    ring: &LiveStemRing,
    stop: &AtomicBool,
    state: &mut ProducerState,
    max_hops: u64,
) {
    let ProducerState {
        frame,
        publish_at,
        epoch_start,
        first,
        flushed,
        last_playhead,
    } = state;
    let block_hops = runner.block_hops();
    if block_hops == 0 {
        warn!("StemgenRT live: runner reported zero block hops");
        ring.close();
        return;
    }
    let block_frames = block_hops * HOP;
    let mut hops = 0u64;
    let mut audio_chunk = vec![0.0f32; 2 * block_frames];
    let mut throughput = Throughput::new();

    loop {
        if stop.load(Ordering::Acquire) || ring.is_closed() {
            break;
        }
        if hops >= max_hops {
            break;
        }
        hops += 1;

        let playhead = ring.playhead().min(total);

        // Distinguish a seek from ordinary producer lag: a forward jump is
        // measured against the last observed playhead, not against the
        // published end. The latter would re-arm immediately after a re-epoch
        // (the warm-up and lookahead are both two seconds) and reset forever.
        let coverage_start = ring.coverage().map(|(start, _)| start);
        let seek = if last_playhead.is_none() {
            // A fresh producer (e.g. after session load) must epoch at the
            // current playhead, including a nonzero start, not frame 0.
            playhead != *epoch_start
        } else {
            should_reepoch(playhead, *last_playhead, *epoch_start, coverage_start)
        };
        *last_playhead = Some(playhead);
        if seek {
            let start = playhead.saturating_sub(WARMUP);
            runner.reset();
            ring.reset(start);
            *frame = start;
            *publish_at = start;
            *epoch_start = start;
            *first = true;
            *flushed = false;
            info!(frame = start, playhead, "StemgenRT live: epoch start");
            continue;
        }

        if *frame >= total && *publish_at >= total {
            *flushed = true;
            thread::sleep(POLL);
            continue;
        }

        // Account for the block's actual prospective publication, clamped to
        // the track end, so the EOF tail can flush once it fits the window.
        let publication_end = prospective_publication_end(*publish_at, *first, block_frames, total);
        if publication_end.saturating_sub(playhead) > pacing_ahead(ring) {
            thread::sleep(POLL);
            continue;
        }

        // Build a channel-major block of `block_frames` stereo frames, zero
        // padded past the end of track (the flush path).
        audio_chunk.fill(0.0);
        for i in 0..block_frames {
            let source_frame = (*frame).saturating_add(i as u64);
            if source_frame >= total {
                break;
            }
            let source = source_frame as usize * 2;
            audio_chunk[i] = pcm[source];
            audio_chunk[block_frames + i] = pcm[source + 1];
        }

        let separated = match timed_run(runner, &mut throughput, &audio_chunk) {
            Ok(separated) => separated,
            Err(err) => {
                warn!(error = %format!("{err:#}"), "StemgenRT live: separation failed");
                ring.close();
                break;
            }
        };
        throughput.report(runner);
        if stop.load(Ordering::Acquire) || ring.is_closed() {
            break;
        }

        // Revalidate the playhead and ring boundary after inference: a seek or
        // rewind while the block was running must neither publish stale frames
        // nor let the block's write range evict/overwrite the frames the reader
        // selected. On any violation, discard the block and re-epoch.
        let post_playhead = ring.playhead().min(total);
        let post_coverage_start = ring.coverage().map(|(start, _)| start);
        let seek_during = should_reepoch(
            post_playhead,
            Some(playhead),
            *epoch_start,
            post_coverage_start,
        );
        let publication_end = prospective_publication_end(*publish_at, *first, block_frames, total);
        let capacity = ring.capacity_frames() as u64;
        let would_evict = publication_end.saturating_sub(capacity) > post_playhead;
        let over_pacing = publication_end.saturating_sub(post_playhead) > pacing_ahead(ring);
        if seek_during || would_evict || over_pacing {
            let start = post_playhead.saturating_sub(WARMUP);
            runner.reset();
            ring.reset(start);
            *frame = start;
            *publish_at = start;
            *epoch_start = start;
            *first = true;
            *flushed = false;
            *last_playhead = Some(post_playhead);
            info!(
                frame = start,
                playhead = post_playhead,
                "StemgenRT live: epoch restart after boundary change during inference"
            );
            continue;
        }

        // After a reset the first output hop is pre-roll and discarded; the
        // remaining N-1 hops publish. Every later block publishes all N hops.
        let start_hop = if *first {
            *first = false;
            1
        } else {
            0
        };
        for hop in start_hop..block_hops {
            publish_hop_at(ring, &separated, hop * HOP, publish_at, total);
        }

        *frame = frame.saturating_add(block_frames as u64);
    }

    info!("StemgenRT live: producer stopped");
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Stub separator: marks every hop with its call index so the test can
    /// tell which hop landed in the ring.
    struct StubRunner {
        calls: usize,
        resets: usize,
    }

    impl HopRunner for StubRunner {
        fn run(&mut self, _audio: &[f32]) -> Result<[Vec<f32>; STEMS]> {
            self.calls += 1;
            let mut out: [Vec<f32>; STEMS] = std::array::from_fn(|_| vec![0.0; HOP * 2]);
            out[2].fill(self.calls as f32);
            Ok(out)
        }

        fn reset(&mut self) {
            self.resets += 1;
        }
    }

    #[test]
    fn benchmark_times_only_the_timed_hops_and_reports_progress() {
        let mut runner = StubRunner {
            calls: 0,
            resets: 0,
        };
        let progress = std::cell::RefCell::new(Vec::new());
        let benchmark = measure_hops(
            &mut runner,
            5,
            3,
            Some(&|completed, total| {
                progress.borrow_mut().push((completed, total));
            }),
        )
        .expect("stub hops succeed");
        let progress = progress.into_inner();

        // Warm-up is discarded from the measurement but still runs the model.
        assert_eq!(runner.calls, 8);
        assert_eq!(benchmark.hops, 5);
        assert!(
            benchmark.avg_hop_ms >= 0.0,
            "average hop must be non-negative"
        );
        assert!(
            progress.len() == 8 && progress.iter().all(|(_, total)| *total == 8),
            "progress covers warm-up and timed hops: {progress:?}"
        );
        assert_eq!(progress.last(), Some(&(8, 8)));
    }

    #[test]
    fn stub_producer_publishes_coverage_and_resets_on_seek() {
        // Long enough that a playhead past the lookahead is inside the track.
        let frames = 3 * MAX_AHEAD as usize;
        let pcm: Vec<f32> = (0..frames * 2).map(|i| i as f32 * 0.01).collect();
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        ring.set_playhead(0);
        let stop = AtomicBool::new(false);
        let mut runner = StubRunner {
            calls: 0,
            resets: 0,
        };
        let mut state = ProducerState::new();

        pump(
            &mut runner,
            &pcm,
            frames as u64,
            &ring,
            &stop,
            &mut state,
            8,
        );

        // The first hop is pre-roll; the second hop publishes hop 0.
        let (start, end) = ring.coverage().expect("coverage");
        assert_eq!(start, 0);
        assert!(end > 0);
        // The stub marks hop n with n + 1, so published hop 0 carries 2.0.
        assert_eq!(ring.frame(3, 0), (2.0, 2.0));

        // A jump beyond the lookahead is a seek: the producer re-epochs and
        // clears its recurrent state.
        ring.set_playhead(MAX_AHEAD + 1);
        pump(
            &mut runner,
            &pcm,
            frames as u64,
            &ring,
            &stop,
            &mut state,
            4,
        );
        assert!(runner.resets >= 1);
    }

    #[test]
    fn publish_maps_model_order_into_ring_coverage() {
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        let separated: [Vec<f32>; STEMS] = std::array::from_fn(|stem| {
            let value = (stem + 1) as f32;
            vec![value; HOP * 2]
        });
        publish_stems(&ring, &separated, 100, HOP);
        assert_eq!(ring.coverage(), Some((100, 100 + HOP as u64)));
        // Model order drums, bass, vocals, other -> ring drums, bass, other, vocals.
        assert_eq!(ring.frame(0, 100), (1.0, 1.0));
        assert_eq!(ring.frame(1, 100), (2.0, 2.0));
        assert_eq!(ring.frame(2, 100), (4.0, 4.0));
        assert_eq!(ring.frame(3, 100), (3.0, 3.0));
    }

    #[test]
    fn synthetic_hop_permutation_keeps_shapes_order_and_finite_values() {
        // Same layout as the real `separated_chunk` tensor: [1, STEMS, 2, HOP],
        // with channel blocks of HOP frames per stem.
        let mut data = vec![0.0f32; STEMS * 2 * HOP];
        for stem in 0..STEMS {
            for channel in 0..2 {
                for frame in 0..HOP {
                    let index = (stem * 2 + channel) * HOP + frame;
                    data[index] = (stem * 1000 + channel * 100 + frame) as f32;
                }
            }
        }
        validate_separated_shape(&SEPARATED_SHAPE).expect("expected shape accepted");
        assert!(validate_separated_shape(&[1, STEMS as i64, 2, 64]).is_err());

        let out = permute_stems(&data);
        for (stem, stem_out) in out.iter().enumerate() {
            assert_eq!(stem_out.len(), HOP * 2, "stem {stem} frame stride");
            for frame in 0..HOP {
                for channel in 0..2 {
                    let expected = (stem * 1000 + channel * 100 + frame) as f32;
                    assert_eq!(stem_out[frame * 2 + channel], expected);
                }
            }
        }

        // The precomputed-name publish path carries the same stem order into
        // the ring: drums, bass, other, vocals.
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        publish_stems(&ring, &out, 0, HOP);
        assert_eq!(ring.frame(0, 0), (0.0, 100.0));
        assert_eq!(ring.frame(1, 0), (1000.0, 1100.0));
        assert_eq!(ring.frame(2, 0), (3000.0, 3100.0));
        assert_eq!(ring.frame(3, 0), (2000.0, 2100.0));
    }

    #[test]
    fn precomputed_state_output_names_select_and_copy_the_matching_state() {
        let mut states = [
            State {
                name: "state_a".to_owned(),
                output_name: state_output_name("state_a"),
                shape: vec![1, 2],
                data: vec![0.0; 2],
            },
            State {
                name: "state_b".to_owned(),
                output_name: state_output_name("state_b"),
                shape: vec![2],
                data: vec![0.0; 2],
            },
        ];
        assert_eq!(states[0].output_name, "next_state_a");
        assert_eq!(states[1].output_name, "next_state_b");

        // Fake outputs keyed exactly like the ONNX graph's next_<state> names.
        let outputs: [(&str, [f32; 2]); 2] =
            [("next_state_a", [1.5, -2.25]), ("next_state_b", [3.0, 4.0])];
        for state in states.iter_mut() {
            let next = outputs
                .iter()
                .find_map(|(name, data)| (*name == state.output_name).then_some(&data[..]))
                .expect("precomputed output name resolves to a graph output");
            let shape: &[i64] = if state.name == "state_a" {
                &[1, 2]
            } else {
                &[2]
            };
            apply_state_output(state, shape, next).expect("matching state shape copies");
        }
        assert_eq!(states[0].shape, vec![1, 2]);
        assert_eq!(states[1].shape, vec![2]);
        assert_eq!(states[0].data, [1.5, -2.25]);
        assert_eq!(states[1].data, [3.0, 4.0]);

        // The input names alone must not resolve as outputs.
        assert!(outputs
            .iter()
            .all(|(name, _)| *name != states[0].name && *name != states[1].name));

        // A changed state shape is rejected without clobbering the buffer.
        let before = states[0].data.clone();
        assert!(apply_state_output(&mut states[0], &[1, 2, 3], &[7.0, 8.0, 9.0]).is_err());
        assert_eq!(states[0].data, before);
        // Same element count but different rank/dimensions is also rejected.
        assert!(apply_state_output(&mut states[0], &[2, 1], &[7.0, 8.0]).is_err());
        assert_eq!(states[0].data, before);
        assert!(apply_state_output(&mut states[0], &[1, 2], &[1.0, 2.0]).is_ok());
        assert_eq!(states[0].data, [1.0, 2.0]);
    }

    #[test]
    fn partial_publish_ignores_trailing_frames_without_reordering() {
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        let separated: [Vec<f32>; STEMS] = std::array::from_fn(|stem| {
            let mut samples = vec![(stem + 1) as f32; HOP * 2];
            for sample in samples.iter_mut().skip(64 * 2) {
                *sample = -1.0;
            }
            samples
        });
        publish_stems(&ring, &separated, 100, 64);
        assert_eq!(ring.coverage(), Some((100, 164)));
        assert_eq!(ring.frame(0, 163), (1.0, 1.0));
        assert_eq!(ring.frame(1, 163), (2.0, 2.0));
        assert_eq!(ring.frame(2, 163), (4.0, 4.0));
        assert_eq!(ring.frame(3, 163), (3.0, 3.0));
    }

    #[test]
    fn normal_advance_and_producer_lag_do_not_reepoch() {
        assert!(!should_reepoch(0, None, 0, None));
        assert!(!should_reepoch(44_100, Some(0), 0, None));
        assert!(!should_reepoch(88_200, Some(44_100), 0, None));
        assert!(!should_reepoch(2 * MAX_AHEAD, Some(MAX_AHEAD), 0, None));
    }

    #[test]
    fn forward_and_backward_seeks_reepoch() {
        assert!(should_reepoch(MAX_AHEAD + 1, Some(0), 0, None));
        assert!(should_reepoch(10, None, 44_100, None));
        // Rewinding out of the resident coverage must re-epoch, even though the
        // epoch origin is at zero.
        assert!(should_reepoch(10, Some(30_000), 0, Some(20_000)));
        // Staying inside the coverage is normal playback.
        assert!(!should_reepoch(25_000, Some(30_000), 0, Some(20_000)));
    }

    /// Reference hop using the pre-change construction: owned audio/state
    /// clones via `Tensor::from_array` and a per-hop `format!` output lookup.
    fn reference_hop(
        session: &mut Session,
        states: &mut [State],
        audio: &[f32],
    ) -> Result<[Vec<f32>; STEMS]> {
        use ort::value::Tensor;

        let mut inputs: Vec<(String, Tensor<f32>)> = Vec::with_capacity(states.len() + 1);
        inputs.push((
            STEMGEN_AUDIO_INPUT.into(),
            Tensor::from_array(([1usize, 2, HOP], audio.to_vec()))
                .context("StemgenRT audio tensor")?,
        ));
        for state in states.iter() {
            inputs.push((
                state.name.clone(),
                Tensor::from_array((state.shape.clone(), state.data.clone()))
                    .with_context(|| format!("StemgenRT state tensor '{}'", state.name))?,
            ));
        }
        let outputs = session.run(inputs).context("StemgenRT ort run")?;
        let separated = outputs
            .get("separated_chunk")
            .ok_or_else(|| anyhow::anyhow!("StemgenRT output missing 'separated_chunk'"))?;
        let (shape, data) = separated
            .try_extract_tensor::<f32>()
            .context("extract StemgenRT output")?;
        validate_separated_shape(shape)?;
        let out = permute_stems(data);
        for state in states.iter_mut() {
            let name = format!("{STEMGEN_STATE_OUTPUT_PREFIX}{}", state.name);
            let value = outputs
                .get(&name)
                .ok_or_else(|| anyhow::anyhow!("StemgenRT output missing '{name}'"))?;
            let (shape, next) = value
                .try_extract_tensor::<f32>()
                .with_context(|| format!("extract StemgenRT state '{name}'"))?;
            apply_state_output(state, shape, next)?;
        }
        Ok(out)
    }

    fn asymmetric_hop(hop: usize) -> Vec<f32> {
        let mut audio = vec![0.0f32; 2 * HOP];
        for frame in 0..HOP {
            let sample = (hop * HOP + frame) as f32;
            audio[frame] = (sample * 0.013).sin() * 0.7 + 0.05 * (hop as f32 * 0.1).tanh();
            audio[HOP + frame] = (sample * 0.021).cos() * 0.4 - 0.03 * (hop as f32 * 0.07).cos();
        }
        audio
    }

    fn assert_hop_parity(
        production: &mut LiveHopSession,
        reference: &mut LiveHopSession,
        hop: usize,
        audio: &[f32],
    ) {
        let expected =
            reference_hop(&mut reference.session, &mut reference.states, audio).expect("ref hop");
        let actual = production.run(audio).expect("production hop");
        for stem in 0..STEMS {
            assert_eq!(actual[stem].len(), expected[stem].len());
            for (index, (actual, expected)) in
                actual[stem].iter().zip(expected[stem].iter()).enumerate()
            {
                assert!(
                    (actual - expected).abs() <= 1e-6,
                    "hop {hop} stem {stem} sample {index}: production {actual} vs reference {expected}"
                );
            }
        }
    }

    #[test]
    #[ignore = "requires MIXAR_STEMGEN_MODEL pointing at stemgenrt ONNX"]
    fn live_hop_parity_matches_prechange_construction_through_reset() {
        let Some(model) = std::env::var_os("MIXAR_STEMGEN_MODEL").map(PathBuf::from) else {
            return;
        };
        let (mut production, _) = load_session(&model).expect("production session");
        let (mut reference, _) = load_session(&model).expect("reference session");

        for hop in 0..40 {
            assert_hop_parity(&mut production, &mut reference, hop, &asymmetric_hop(hop));
        }

        production.reset();
        for state in reference.states.iter_mut() {
            state.data.fill(0.0);
        }
        for hop in 0..5 {
            assert_hop_parity(&mut production, &mut reference, hop, &asymmetric_hop(hop));
        }
    }

    struct BlockStubRunner {
        block_hops: usize,
        calls: usize,
        resets: usize,
        inputs: Vec<Vec<f32>>,
    }

    impl BlockStubRunner {
        fn new(block_hops: usize) -> Self {
            Self {
                block_hops,
                calls: 0,
                resets: 0,
                inputs: Vec::new(),
            }
        }
    }

    impl HopRunner for BlockStubRunner {
        fn block_hops(&self) -> usize {
            self.block_hops
        }

        fn run(&mut self, audio: &[f32]) -> Result<[Vec<f32>; STEMS]> {
            self.calls += 1;
            self.inputs.push(audio.to_vec());
            let frames = self.block_hops * HOP;
            assert_eq!(audio.len(), 2 * frames);
            let mut out: [Vec<f32>; STEMS] = std::array::from_fn(|_| vec![0.0; frames * 2]);
            for hop in 0..self.block_hops {
                let value = (self.calls * 1000 + hop) as f32;
                // Model stem 2 (vocals) maps to ring stem 3.
                for frame in 0..HOP {
                    let dest = (hop * HOP + frame) * 2;
                    out[2][dest] = value;
                    out[2][dest + 1] = value;
                }
            }
            Ok(out)
        }

        fn reset(&mut self) {
            self.resets += 1;
        }
    }

    fn block_ring() -> LiveStemRing {
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        ring.set_playhead(0);
        ring
    }

    #[test]
    fn single_hop_block_preserves_preroll_and_truncates_at_total() {
        let total = 3 * HOP as u64 + 50;
        let mut pcm = Vec::with_capacity(total as usize * 2);
        for frame in 0..total as usize {
            pcm.push(frame as f32 * 0.01);
            pcm.push(-(frame as f32) * 0.02);
        }
        let ring = block_ring();
        let stop = AtomicBool::new(false);
        let mut runner = BlockStubRunner::new(1);
        let mut state = ProducerState::new();
        pump(&mut runner, &pcm, total, &ring, &stop, &mut state, 5);

        assert_eq!(ring.coverage(), Some((0, total)));
        assert_eq!(runner.calls, 5);
        // First call is pre-roll (1000); published hops start at the second call.
        assert_eq!(ring.frame(3, 0), (2000.0, 2000.0));
        assert_eq!(ring.frame(3, HOP as u64 - 1), (2000.0, 2000.0));
        assert_eq!(ring.frame(3, HOP as u64), (3000.0, 3000.0));
        assert_eq!(ring.frame(3, 2 * HOP as u64), (4000.0, 4000.0));
        assert_eq!(ring.frame(3, 3 * HOP as u64), (5000.0, 5000.0));
        assert_eq!(ring.frame(3, total - 1), (5000.0, 5000.0));
        // Channel-major input layout mirrors the base model's tensor.
        assert_eq!(runner.inputs[0][0], pcm[0]);
        assert_eq!(runner.inputs[0][HOP], pcm[1]);
    }

    #[test]
    fn multi_hop_block_publishes_preroll_skip_exact_frames_and_flush() {
        const BLOCK_HOPS: usize = 4;
        let block_frames = BLOCK_HOPS * HOP;
        let total = 5 * HOP as u64 + 37;
        let mut pcm = Vec::with_capacity(total as usize * 2);
        for frame in 0..total as usize {
            pcm.push(frame as f32 * 0.01);
            pcm.push(-(frame as f32) * 0.02);
        }
        let ring = block_ring();
        let stop = AtomicBool::new(false);
        let mut runner = BlockStubRunner::new(BLOCK_HOPS);
        let mut state = ProducerState::new();
        pump(&mut runner, &pcm, total, &ring, &stop, &mut state, 5);

        assert_eq!(runner.calls, 2);
        assert_eq!(ring.coverage(), Some((0, total)));
        // Block 1 output hop 0 is pre-roll (1000); hops 1..=3 publish.
        for frame in [0u64, 127] {
            assert_eq!(ring.frame(3, frame), (1001.0, 1001.0));
        }
        for frame in [128u64, 255] {
            assert_eq!(ring.frame(3, frame), (1002.0, 1002.0));
        }
        for frame in [256u64, 383] {
            assert_eq!(ring.frame(3, frame), (1003.0, 1003.0));
        }
        // Block 2 publishes hops 0..=2; the last is truncated at total.
        for frame in [384u64, 511] {
            assert_eq!(ring.frame(3, frame), (2000.0, 2000.0));
        }
        for frame in [512u64, 639] {
            assert_eq!(ring.frame(3, frame), (2001.0, 2001.0));
        }
        for frame in [640u64, total - 1] {
            assert_eq!(ring.frame(3, frame), (2002.0, 2002.0));
        }
        // Block inputs are channel-major and zero padded past total.
        let first = &runner.inputs[0];
        assert_eq!(first.len(), 2 * block_frames);
        assert_eq!(first[0], pcm[0]);
        assert_eq!(first[block_frames], pcm[1]);
        assert_eq!(first[block_frames - 1], pcm[(block_frames - 1) * 2]);
        let second = &runner.inputs[1];
        let valid = (total as usize) - block_frames;
        assert_eq!(second[0], pcm[block_frames * 2]);
        assert_eq!(second[block_frames], pcm[block_frames * 2 + 1]);
        assert_eq!(second[valid - 1], pcm[(block_frames + valid - 1) * 2]);
        assert_eq!(second[valid], 0.0);
        assert_eq!(second[block_frames + valid], 0.0);
    }

    #[test]
    fn multi_hop_seek_resets_states_epoch_and_skips_new_preroll() {
        const BLOCK_HOPS: usize = 4;
        let frames = 3 * MAX_AHEAD as usize;
        let pcm: Vec<f32> = (0..frames * 2).map(|i| i as f32 * 0.001).collect();
        let ring = block_ring();
        let stop = AtomicBool::new(false);
        let mut runner = BlockStubRunner::new(BLOCK_HOPS);
        let mut state = ProducerState::new();
        pump(
            &mut runner,
            &pcm,
            frames as u64,
            &ring,
            &stop,
            &mut state,
            2,
        );
        assert_eq!(runner.calls, 2);
        assert_eq!(runner.resets, 0);

        let playhead = MAX_AHEAD + 1;
        ring.set_playhead(playhead);
        pump(
            &mut runner,
            &pcm,
            frames as u64,
            &ring,
            &stop,
            &mut state,
            2,
        );
        assert_eq!(runner.resets, 1);
        // Two iterations: seek reset, then the first block after reset.
        assert_eq!(runner.calls, 3);
        let start = playhead - WARMUP;
        let published = (BLOCK_HOPS - 1) * HOP;
        assert_eq!(ring.coverage(), Some((start, start + published as u64)));
        assert_eq!(ring.frame(3, start), (3001.0, 3001.0));
        assert_eq!(ring.frame(3, start + HOP as u64), (3002.0, 3002.0));
        assert_eq!(ring.frame(3, start + 2 * HOP as u64), (3003.0, 3003.0));
    }

    #[test]
    fn multi_hop_first_block_publishes_block_frames_minus_one_hop() {
        const BLOCK_HOPS: usize = 4;
        let block_frames = BLOCK_HOPS * HOP;
        let total = block_frames as u64 * 3;
        let pcm = vec![0.0f32; total as usize * 2];
        let ring = block_ring();
        let stop = AtomicBool::new(false);
        let mut runner = BlockStubRunner::new(BLOCK_HOPS);
        let mut state = ProducerState::new();
        pump(&mut runner, &pcm, total, &ring, &stop, &mut state, 1);

        assert_eq!(runner.calls, 1);
        let expected_publication = (block_frames - HOP) as u64;
        assert_eq!(state.publish_at - state.epoch_start, expected_publication);
        assert_eq!(ring.coverage(), Some((0, expected_publication)));
        assert!(!state.first);
        assert_eq!(ring.frame(3, 0), (1001.0, 1001.0));
        assert_eq!(ring.frame(3, expected_publication - 1), (1003.0, 1003.0));
    }

    #[test]
    fn multi_hop_pacing_waits_for_window_and_preserves_unread_frames() {
        const BLOCK_HOPS: usize = 4;
        let block_frames = BLOCK_HOPS * HOP;
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        let pacing = pacing_ahead(&ring);
        assert!(pacing > block_frames as u64);

        let playhead = 10_000u64;
        let publish_at = playhead + pacing - 100;
        let frame = publish_at + HOP as u64;
        let total = frame + 10 * block_frames as u64;
        let pcm = vec![0.0f32; total as usize * 2];
        ring.set_playhead(playhead);

        // Fill contiguous coverage up to the pending publication point with a
        // sentinel that must survive any later block publication.
        let sentinel = 0.75f32;
        let prefix_frames = (publish_at - playhead) as usize;
        let sentinel_stem = vec![sentinel; prefix_frames * 2];
        ring.publish(
            playhead,
            prefix_frames,
            &[
                &sentinel_stem,
                &sentinel_stem,
                &sentinel_stem,
                &sentinel_stem,
            ],
        );

        let stop = AtomicBool::new(false);
        let mut runner = BlockStubRunner::new(BLOCK_HOPS);
        let mut state = ProducerState {
            frame,
            publish_at,
            epoch_start: 0,
            first: false,
            flushed: false,
            last_playhead: Some(playhead),
        };

        // The next block's publication would exceed the pacing window.
        pump(&mut runner, &pcm, total, &ring, &stop, &mut state, 1);
        assert_eq!(runner.calls, 0, "runner must wait at the pacing bound");
        assert_eq!(state.publish_at, publish_at);
        assert_eq!(state.frame, frame);
        assert_eq!(ring.coverage(), Some((playhead, publish_at)));
        assert_eq!(ring.frame(0, playhead), (sentinel, sentinel));

        // Advance the playhead enough for one block publication to fit.
        let new_playhead = playhead + block_frames as u64;
        ring.set_playhead(new_playhead);
        pump(&mut runner, &pcm, total, &ring, &stop, &mut state, 2);
        assert_eq!(runner.calls, 1);

        let bound = pacing_ahead(&ring);
        assert!(state.publish_at >= new_playhead);
        assert!(
            state.publish_at - new_playhead <= bound,
            "published ahead {} exceeds pacing bound {bound}",
            state.publish_at - new_playhead
        );
        assert_eq!(
            ring.coverage(),
            Some((playhead, publish_at + block_frames as u64))
        );
        // Unread frames at both the old and advanced playhead survive.
        assert_eq!(ring.frame(0, playhead), (sentinel, sentinel));
        assert_eq!(ring.frame(0, new_playhead), (sentinel, sentinel));
        assert_eq!(ring.frame(3, new_playhead), (sentinel, sentinel));
    }

    #[test]
    fn measure_hops_rounds_block_hops_and_reports_progress() {
        let mut runner = BlockStubRunner::new(4);
        let progress = std::cell::RefCell::new(Vec::new());
        let benchmark = measure_hops(
            &mut runner,
            5,
            3,
            Some(&|completed, total| {
                progress.borrow_mut().push((completed, total));
            }),
        )
        .expect("block hops succeed");
        // One warm-up block (4 hops) and two timed blocks (8 hops), 12 total.
        assert_eq!(runner.calls, 3);
        assert_eq!(benchmark.hops, 8);
        assert_eq!(progress.into_inner(), vec![(4, 12), (8, 12), (12, 12)]);
    }

    #[test]
    fn state_shape_dims_rejects_invalid_and_bounds_allocation() {
        assert_eq!(
            state_shape_dims(&[1, 2], "state_a").expect("valid"),
            (vec![1, 2], 2)
        );
        assert_eq!(
            state_shape_dims(&[], "scalar").expect("scalar"),
            (Vec::new(), 1)
        );
        assert!(state_shape_dims(&[0], "state_a").is_err());
        assert!(state_shape_dims(&[-1], "state_a").is_err());
        let overflow = state_shape_dims(&[MAX_STATE_ELEMENTS as i64, i64::MAX], "state_a")
            .expect_err("overflow rejected")
            .to_string();
        assert!(overflow.contains("overflow"), "{overflow}");
        let huge = state_shape_dims(&[MAX_STATE_ELEMENTS as i64 + 1], "state_a")
            .expect_err("cap rejected")
            .to_string();
        assert!(huge.contains("max"), "{huge}");
    }

    #[test]
    fn pump_nonzero_startup_reepochs_at_current_playhead() {
        const BLOCK_HOPS: usize = 4;
        let block_frames = BLOCK_HOPS * HOP;
        let frames = 3 * MAX_AHEAD as usize;
        let pcm = vec![0.0f32; frames * 2];
        let ring = block_ring();
        let playhead = MAX_AHEAD;
        ring.set_playhead(playhead);
        let stop = AtomicBool::new(false);
        let mut runner = BlockStubRunner::new(BLOCK_HOPS);
        let mut state = ProducerState::new();
        pump(
            &mut runner,
            &pcm,
            frames as u64,
            &ring,
            &stop,
            &mut state,
            2,
        );
        let expected_start = playhead - WARMUP;
        let published = (block_frames - HOP) as u64;
        assert_eq!(runner.resets, 1, "nonzero start must re-epoch once");
        assert_eq!(
            ring.coverage(),
            Some((expected_start, expected_start + published))
        );
        assert_eq!(state.frame, expected_start + block_frames as u64);
        assert_eq!(ring.frame(3, expected_start), (1001.0, 1001.0));
    }

    #[test]
    fn pump_flushes_eof_tail_on_block_boundary_when_only_tail_fits() {
        const BLOCK_HOPS: usize = 4;
        let block_frames = BLOCK_HOPS * HOP;
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        let pacing = pacing_ahead(&ring);
        let total = 600 * block_frames as u64; // exact block boundary
        let playhead = total - (pacing - 1);
        ring.set_playhead(playhead);
        let pcm = vec![0.0f32; total as usize * 2];
        let stop = AtomicBool::new(false);
        let mut runner = BlockStubRunner::new(BLOCK_HOPS);
        let mut state = ProducerState {
            frame: total,
            publish_at: total - HOP as u64,
            epoch_start: 0,
            first: false,
            flushed: false,
            last_playhead: Some(playhead),
        };
        // Full-block pacing would exceed the window, but the clamped end
        // (total) fits, so the all-zero flush block must run.
        let old_end = state
            .publish_at
            .saturating_sub(playhead)
            .saturating_add(block_frames as u64);
        assert!(old_end > pacing);
        pump(&mut runner, &pcm, total, &ring, &stop, &mut state, 1);
        assert_eq!(runner.calls, 1, "EOF flush must not be parked by pacing");
        assert!(
            runner.inputs[0].iter().all(|&sample| sample == 0.0),
            "last hop must run on a zero-padded all-zero input block"
        );
        assert_eq!(ring.coverage(), Some((total - HOP as u64, total)));
        assert_eq!(ring.frame(3, total - HOP as u64), (1000.0, 1000.0));
        assert_eq!(ring.frame(3, total - 1), (1000.0, 1000.0));
        assert_eq!(state.publish_at, total);
    }

    struct RewindDuringRunRunner<'a> {
        ring: &'a LiveStemRing,
        target: u64,
        calls: usize,
        resets: usize,
    }

    impl HopRunner for RewindDuringRunRunner<'_> {
        fn block_hops(&self) -> usize {
            4
        }

        fn run(&mut self, audio: &[f32]) -> Result<[Vec<f32>; STEMS]> {
            self.calls += 1;
            // The reader rewinds while inference is in flight.
            self.ring.set_playhead(self.target);
            let frames = 4 * HOP;
            assert_eq!(audio.len(), 2 * frames);
            Ok(std::array::from_fn(|_| vec![0.0; frames * 2]))
        }

        fn reset(&mut self) {
            self.resets += 1;
        }
    }

    #[test]
    fn pump_revalidates_boundary_after_rewind_during_inference() {
        const BLOCK_HOPS: usize = 4;
        let block_frames = BLOCK_HOPS * HOP;
        let ring = LiveStemRing::new(SAMPLE_RATE, 1 << 19);
        let capacity = ring.capacity_frames() as u64;
        let pacing = pacing_ahead(&ring);
        let total = capacity * 2;

        // Resident coverage spans the whole ring; the playhead starts within
        // the pacing window so the next block would fit without a rewind.
        let sentinel = 0.75f32;
        let sentinel_stem = vec![sentinel; capacity as usize * 2];
        ring.publish(
            0,
            capacity as usize,
            &[
                &sentinel_stem,
                &sentinel_stem,
                &sentinel_stem,
                &sentinel_stem,
            ],
        );
        let playhead = capacity + block_frames as u64 - pacing + 10;
        assert!(playhead < capacity);
        ring.set_playhead(playhead);
        let pcm = vec![0.0f32; total as usize * 2];
        let stop = AtomicBool::new(false);
        let mut runner = RewindDuringRunRunner {
            ring: &ring,
            target: 500,
            calls: 0,
            resets: 0,
        };
        let mut state = ProducerState {
            frame: capacity,
            publish_at: capacity,
            epoch_start: 0,
            first: false,
            flushed: false,
            last_playhead: Some(playhead),
        };
        pump(&mut runner, &pcm, total, &ring, &stop, &mut state, 1);
        assert_eq!(runner.calls, 1);
        assert_eq!(runner.resets, 1, "boundary violation must re-epoch");
        // The in-flight block must not have been published over the ring.
        assert_ne!(ring.coverage(), Some((0, capacity + block_frames as u64)));
        assert_eq!(
            ring.frame(0, 500),
            (sentinel, sentinel),
            "frames selected by the rewind must not be overwritten"
        );
        assert_eq!(state.frame, 0);
        assert_eq!(state.publish_at, 0);
        assert!(state.first);
    }
}
