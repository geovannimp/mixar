//! SCNet int8 offline separation (spectrogram I/O, 11 s segments, configurable
//! segment overlap, 75 % by default).
//!
//! Mirrors Music-Source-Separation-Training's `demix()` for this model:
//! whole-track mean/std normalization, reflect border padding, configurable
//! overlap with a 10 % linear fade, rectangular 4096/1024 STFT, and per-stem
//! denormalization. The ONNX graph consumes `mix_spec [1,4,2049,476]`
//! (L re/im, R re/im) and returns `stems_spec [1,16,2049,476]`
//! (drums, bass, other, vocals × channel × re/im).

use std::path::Path;

use anyhow::{bail, Context, Result};
use ort::session::Session;
use ort::value::Tensor;
use realfft::num_complex::Complex32;
use realfft::{ComplexToReal, RealFftPlanner, RealToComplex};
use tracing::info;

use crate::resample_pcm::resample_interleaved_stereo;
use crate::session;

/// Model sample rate.
const SAMPLE_RATE: u32 = 44_100;
/// 11 s at 44.1 kHz.
const CHUNK: usize = 485_100;
/// STFT hop.
const HOP: usize = 1024;
/// STFT size.
const N_FFT: usize = 4096;
/// One-sided bins (`0..=N_FFT/2`).
const N_BINS: usize = N_FFT / 2 + 1;
/// Frames after the model's zero pad to 486 400 samples.
const FRAMES: usize = 476;
/// Zero pad the model applies before its STFT (`486 400 - 485 100`).
const ZERO_PAD: usize = 1300;
/// Segment stride, fade and whole-track border for SCNet.
///
/// [`ScnetConfig::DEFAULT`] reproduces MSST's `inference.num_overlap = 4`:
/// step 121 275 (75 % overlap), fade 48 510, border 363 825. The three fields
/// are independent: [`ScnetConfig::from_overlap_percent`] derives
/// `border = chunk - step`, but a directly built configuration only needs
/// `border <= chunk`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ScnetConfig {
    /// Stride between segments, in samples.
    pub step: usize,
    /// Linear fade region at each segment edge, in samples (`0` = hard cut).
    pub fade: usize,
    /// Whole-track reflect border on each side, in samples (`0` = none).
    pub border: usize,
}

impl ScnetConfig {
    /// Historical 75 % overlap configuration.
    pub const DEFAULT: Self = Self {
        step: CHUNK / 4,
        fade: CHUNK / 10,
        border: CHUNK - CHUNK / 4,
    };

    /// Build a configuration for a given segment overlap percentage.
    ///
    /// The fade is capped at a tenth of the chunk and at the region the next
    /// segment does not cover, so 0 % overlap has neither fade nor border.
    pub fn from_overlap_percent(percent: u8) -> Result<Self> {
        if percent > 100 {
            bail!("SCNet overlap percent {percent} exceeds 100");
        }
        let step = CHUNK * (100 - usize::from(percent)) / 100;
        let fade = if step >= CHUNK {
            0
        } else {
            (CHUNK / 10).min(CHUNK - step)
        };
        let config = Self {
            step,
            fade,
            border: CHUNK - step,
        };
        config.validate()?;
        Ok(config)
    }

    /// Reject configurations that cannot cover every sample.
    pub fn validate(&self) -> Result<()> {
        if self.step == 0 || self.step > CHUNK {
            bail!("SCNet step {} must be in 1..={CHUNK}", self.step);
        }
        if self.fade > CHUNK / 2 {
            bail!("SCNet fade {} must be <= {}", self.fade, CHUNK / 2);
        }
        if self.fade > 0 && CHUNK - self.step < 2 {
            bail!(
                "SCNet fade {} needs at least two overlapping samples",
                self.fade
            );
        }
        if self.border > CHUNK {
            bail!("SCNet border {} must be <= {CHUNK}", self.border);
        }
        Ok(())
    }
}

/// Four sources in NI order.
const SOURCES: usize = 4;
/// Stereo.
const CHANNELS: usize = 2;
/// Full iSTFT timeline length.
const FULL: usize = (FRAMES - 1) * HOP + N_FFT;
/// Length after centre-trim, before the model's trailing zero pad is removed.
const OUT_LEN: usize = CHUNK + ZERO_PAD;

/// Separate interleaved stereo PCM with an explicit segment overlap.
pub fn separate_scnet_interleaved(
    weights: &Path,
    pcm: &[f32],
    sample_rate: u32,
    config: ScnetConfig,
    on_progress: Option<&dyn Fn(usize, usize)>,
) -> Result<([Vec<f32>; 4], &'static str)> {
    config.validate()?;
    separate_with_config(weights, pcm, sample_rate, config, on_progress)
}

fn separate_with_config(
    weights: &Path,
    pcm: &[f32],
    sample_rate: u32,
    config: ScnetConfig,
    on_progress: Option<&dyn Fn(usize, usize)>,
) -> Result<([Vec<f32>; SOURCES], &'static str)> {
    if !pcm.len().is_multiple_of(2) {
        bail!(
            "SCNet input PCM length {} is not interleaved stereo",
            pcm.len()
        );
    }
    if sample_rate == 0 {
        bail!("SCNet input sample rate must be > 0");
    }

    let pcm = resample_interleaved_stereo(pcm, sample_rate, SAMPLE_RATE)?;
    let frames = pcm.len() / 2;
    if frames == 0 {
        let ep = session::with_session(weights, |_, ep, _, _| Ok(ep))?;
        return Ok((std::array::from_fn(|_| Vec::new()), ep));
    }

    info!(frames, "scnet: start");

    // MSST `normalize_audio`: mono mean/std over the whole track.
    let mut left = Vec::with_capacity(frames);
    let mut right = Vec::with_capacity(frames);
    for i in (0..pcm.len()).step_by(2) {
        left.push(pcm[i]);
        right.push(pcm[i + 1]);
    }
    let mono_sum: f64 = left
        .iter()
        .zip(&right)
        .map(|(l, r)| (f64::from(*l) + f64::from(*r)) * 0.5)
        .sum();
    let mean = mono_sum / frames as f64;
    let variance: f64 = left
        .iter()
        .zip(&right)
        .map(|(l, r)| {
            let m = (f64::from(*l) + f64::from(*r)) * 0.5 - mean;
            m * m
        })
        .sum::<f64>()
        / frames as f64;
    let std = variance.sqrt().max(1e-8);
    for sample in left.iter_mut().chain(right.iter_mut()) {
        *sample = ((f64::from(*sample) - mean) / std) as f32;
    }

    // MSST pads the whole track by `border` on both sides for long inputs.
    // `frames > 2 * border` implies `border < frames - 1` for any positive
    // border, which is what `pad_reflect_both` requires.
    let (padded_left, padded_right) = if config.border > 0 && frames > 2 * config.border {
        (
            pad_reflect_both(&left, config.border),
            pad_reflect_both(&right, config.border),
        )
    } else {
        (left.clone(), right.clone())
    };
    let length = padded_left.len();

    let mut planner = RealFftPlanner::<f32>::new();
    let forward = planner.plan_fft_forward(N_FFT);
    let inverse = planner.plan_fft_inverse(N_FFT);
    let mut forward_scratch = vec![Complex32::ZERO; forward.get_scratch_len()];
    let mut inverse_scratch = vec![Complex32::ZERO; inverse.get_scratch_len()];

    let window = chunk_window(config.fade);
    // Interleaved per source: four buffers instead of eight channel buffers
    // plus a second full output copy at the end.
    let mut result: [Vec<f32>; SOURCES] = std::array::from_fn(|_| vec![0.0f32; length * 2]);
    let mut counter = vec![0.0f32; length];
    let total = length.div_ceil(config.step);
    if let Some(report) = on_progress {
        report(0, total);
    }

    let mut ep_label = None;
    let mut done = 0usize;
    for offset in scnet_offsets(length, config.step) {
        let chunk_len = (length - offset).min(CHUNK);
        let chunk_left = fit_chunk(&padded_left, offset, chunk_len);
        let chunk_right = fit_chunk(&padded_right, offset, chunk_len);

        let stems = session::with_session(weights, |sess, ep, input, output| {
            ep_label = Some(ep);
            run_segment(
                sess,
                &chunk_left,
                &chunk_right,
                input,
                output,
                forward.as_ref(),
                inverse.as_ref(),
                &mut forward_scratch,
                &mut inverse_scratch,
            )
        })?;

        let first = offset == 0;
        let last = offset + config.step >= length;
        let weight = segment_weights(&window, config.fade, first, last);
        for (out, channels) in result.iter_mut().zip(stems.iter()) {
            for i in 0..chunk_len {
                out[(offset + i) * 2] += channels[0][i] * weight[i];
                out[(offset + i) * 2 + 1] += channels[1][i] * weight[i];
            }
        }
        for i in 0..chunk_len {
            counter[offset + i] += weight[i];
        }

        done += 1;
        if let Some(report) = on_progress {
            report(done, total);
        }
    }

    let start = if config.border > 0 && length != frames {
        config.border
    } else {
        0
    };
    let mut stems = result;
    for out in stems.iter_mut() {
        for frame in 0..frames {
            let idx = start + frame;
            let w = counter[idx].max(1e-8);
            let left = f64::from(out[idx * 2] / w) * std + mean;
            let right = f64::from(out[idx * 2 + 1] / w) * std + mean;
            out[frame * 2] = left as f32;
            out[frame * 2 + 1] = right as f32;
        }
        out.truncate(frames * 2);
    }

    let ep = ep_label.context("SCNet separation produced no segments")?;
    info!(frames, ep, "scnet: done");
    Ok((stems, ep))
}

/// One MSST chunk window: 1.0 in the middle, linear `fade` fades at the edges.
fn chunk_window(fade: usize) -> Vec<f32> {
    let mut window = vec![1.0f32; CHUNK];
    if fade == 0 {
        return window;
    }
    let denom = fade.saturating_sub(1) as f32;
    for i in 0..fade {
        window[i] = if denom > 0.0 { i as f32 / denom } else { 0.0 };
        window[CHUNK - fade + i] = if denom > 0.0 {
            (fade - 1 - i) as f32 / denom
        } else {
            0.0
        };
    }
    window
}

/// Per-segment weights: the chunk window with first/last edge fills applied.
///
/// The first segment's fade-in and the last segment's fade-out cover regions
/// no other segment reaches, so those edges are set to 1.0.
fn segment_weights(window: &[f32], fade: usize, first: bool, last: bool) -> Vec<f32> {
    let mut weight = window.to_vec();
    if fade == 0 {
        return weight;
    }
    if first {
        weight[..fade].fill(1.0);
    }
    if last {
        weight[CHUNK - fade..].fill(1.0);
    }
    weight
}

/// Segment start offsets: `0, step, 2 * step, ...` while below `length`.
fn scnet_offsets(length: usize, step: usize) -> impl Iterator<Item = usize> {
    (0..length).step_by(step)
}

/// PyTorch `F.pad(mode="reflect")` for a whole signal, both sides.
fn pad_reflect_both(signal: &[f32], pad: usize) -> Vec<f32> {
    let n = signal.len();
    debug_assert!(pad > 0 && pad < n.saturating_sub(1));
    let mut out = vec![0.0f32; n + 2 * pad];
    out[pad..pad + n].copy_from_slice(signal);
    for k in 0..pad {
        out[pad - 1 - k] = signal[k + 1];
        out[pad + n + k] = signal[n - 2 - k];
    }
    out
}

/// PyTorch `F.pad(..., mode="reflect")` on the right edge only.
fn pad_reflect_right(signal: &[f32], target: usize) -> Vec<f32> {
    let n = signal.len();
    let wanted = target.saturating_sub(n);
    // Reflect indices stay in range while `pad < n`; anything beyond that has
    // no source to mirror and is left zero-padded.
    let pad = wanted.min(n.saturating_sub(1));
    let mut out = vec![0.0f32; target];
    out[..n].copy_from_slice(signal);
    for k in 0..pad {
        out[n + k] = signal[n - 2 - k];
    }
    out
}

/// Copy or reflect-pad a chunk into the model's [`CHUNK`]-sample window.
fn fit_chunk(signal: &[f32], offset: usize, len: usize) -> Vec<f32> {
    if len > CHUNK / 2 {
        pad_reflect_right(&signal[offset..offset + len], CHUNK)
    } else {
        let mut out = vec![0.0f32; CHUNK];
        out[..len].copy_from_slice(&signal[offset..offset + len]);
        out
    }
}

/// Run one 11 s segment through the ONNX and return four stereo stems.
#[allow(clippy::too_many_arguments)]
fn run_segment(
    sess: &mut Session,
    left: &[f32],
    right: &[f32],
    input_name: &str,
    output_name: &str,
    forward: &dyn RealToComplex<f32>,
    inverse: &dyn ComplexToReal<f32>,
    forward_scratch: &mut [Complex32],
    inverse_scratch: &mut [Complex32],
) -> Result<[[Vec<f32>; CHANNELS]; SOURCES]> {
    debug_assert_eq!(left.len(), CHUNK);
    debug_assert_eq!(right.len(), CHUNK);

    // Model pre-pads to 486 400 samples before its centered STFT.
    let mut padded_left = vec![0.0f32; OUT_LEN];
    let mut padded_right = vec![0.0f32; OUT_LEN];
    padded_left[..CHUNK].copy_from_slice(left);
    padded_right[..CHUNK].copy_from_slice(right);

    let left_spec = stft(&padded_left, forward, forward_scratch)?;
    let right_spec = stft(&padded_right, forward, forward_scratch)?;
    let mut spec_tensor = vec![0.0f32; 4 * N_BINS * FRAMES];
    fill_tensor_channel(&mut spec_tensor, 0, &left_spec, false);
    fill_tensor_channel(&mut spec_tensor, 1, &left_spec, true);
    fill_tensor_channel(&mut spec_tensor, 2, &right_spec, false);
    fill_tensor_channel(&mut spec_tensor, 3, &right_spec, true);

    let tensor = Tensor::from_array(([1usize, 4, N_BINS, FRAMES], spec_tensor))
        .context("scnet input tensor")?;
    let outputs = sess
        .run(ort::inputs![input_name => tensor])
        .context("scnet ort run")?;
    let value = outputs
        .get(output_name)
        .ok_or_else(|| anyhow::anyhow!("SCNet output missing '{output_name}'"))?;
    let (shape, data) = value
        .try_extract_tensor::<f32>()
        .context("extract SCNet output")?;
    let dims: Vec<usize> = shape.iter().map(|d| *d as usize).collect();
    if dims != [1, 16, N_BINS, FRAMES] {
        bail!("unexpected SCNet output shape {dims:?}");
    }

    let plane = N_BINS * FRAMES;
    let mut stems: [[Vec<f32>; CHANNELS]; SOURCES] =
        std::array::from_fn(|_| std::array::from_fn(|_| Vec::new()));
    for (stem, channels) in stems.iter_mut().enumerate() {
        for (channel, out) in channels.iter_mut().enumerate() {
            let re = (stem * CHANNELS + channel) * 2;
            let im = re + 1;
            let mut spec = vec![Complex32::ZERO; plane];
            for f in 0..N_BINS {
                for t in 0..FRAMES {
                    spec[f * FRAMES + t] = Complex32::new(
                        data[re * plane + f * FRAMES + t],
                        data[im * plane + f * FRAMES + t],
                    );
                }
            }
            *out = istft(&spec, inverse, inverse_scratch)?;
        }
    }
    Ok(stems)
}

fn fill_tensor_channel(out: &mut [f32], channel: usize, spec: &[Complex32], imaginary: bool) {
    let plane = N_BINS * FRAMES;
    let base = channel * plane;
    for f in 0..N_BINS {
        for t in 0..FRAMES {
            let value = spec[f * FRAMES + t];
            out[base + f * FRAMES + t] = if imaginary { value.im } else { value.re };
        }
    }
}

/// Rectangular centered STFT, `normalized=True` (divide by sqrt(N)).
fn stft(
    signal: &[f32],
    fft: &dyn RealToComplex<f32>,
    scratch: &mut [Complex32],
) -> Result<Vec<Complex32>> {
    debug_assert_eq!(signal.len(), OUT_LEN);
    let padded = pad_reflect_both(signal, N_FFT / 2);
    let scale = 1.0 / (N_FFT as f32).sqrt();
    let mut input = vec![0.0f32; N_FFT];
    let mut spec = vec![Complex32::ZERO; N_BINS];
    let mut out = vec![Complex32::ZERO; N_BINS * FRAMES];
    for t in 0..FRAMES {
        let start = t * HOP;
        input.copy_from_slice(&padded[start..start + N_FFT]);
        fft.process_with_scratch(&mut input, &mut spec, scratch)?;
        for f in 0..N_BINS {
            out[f * FRAMES + t] = spec[f] * scale;
        }
    }
    Ok(out)
}

/// Inverse of [`stft`] with overlap-add and per-sample frame-count normalization.
fn istft(
    spec: &[Complex32],
    fft: &dyn ComplexToReal<f32>,
    scratch: &mut [Complex32],
) -> Result<Vec<f32>> {
    debug_assert_eq!(spec.len(), N_BINS * FRAMES);
    let sqrt_n = (N_FFT as f32).sqrt();
    let inv_n = 1.0 / N_FFT as f32;
    let mut input = vec![Complex32::ZERO; N_BINS];
    let mut frame = vec![0.0f32; N_FFT];
    let mut acc = vec![0.0f32; FULL];
    let mut count = vec![0u16; FULL];
    for t in 0..FRAMES {
        for f in 0..N_BINS {
            let value = spec[f * FRAMES + t] * sqrt_n;
            // The DC and Nyquist bins must be real for an inverse real FFT.
            input[f] = if f == 0 || f == N_BINS - 1 {
                Complex32::new(value.re, 0.0)
            } else {
                value
            };
        }
        fft.process_with_scratch(&mut input, &mut frame, scratch)?;
        let start = t * HOP;
        for k in 0..N_FFT {
            acc[start + k] += frame[k] * inv_n;
            count[start + k] += 1;
        }
    }
    let mut out = Vec::with_capacity(CHUNK);
    let start = N_FFT / 2;
    for i in 0..OUT_LEN {
        let idx = start + i;
        out.push(if count[idx] > 0 {
            acc[idx] / f32::from(count[idx])
        } else {
            0.0
        });
    }
    out.truncate(CHUNK);
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stft_istft_round_trip() {
        let mut planner = RealFftPlanner::<f32>::new();
        let forward = planner.plan_fft_forward(N_FFT);
        let inverse = planner.plan_fft_inverse(N_FFT);
        let mut fscratch = vec![Complex32::ZERO; forward.get_scratch_len()];
        let mut iscratch = vec![Complex32::ZERO; inverse.get_scratch_len()];
        let signal: Vec<f32> = (0..OUT_LEN)
            .map(|i| ((i as f32) * 0.013).sin() * 0.3 + ((i as f32) * 0.0031).cos() * 0.1)
            .collect();
        let spec = stft(&signal, forward.as_ref(), &mut fscratch).expect("stft");
        let back = istft(&spec, inverse.as_ref(), &mut iscratch).expect("istft");
        let worst = signal[..CHUNK]
            .iter()
            .zip(&back)
            .map(|(a, b)| (a - b).abs())
            .fold(0.0f32, f32::max);
        assert!(worst < 1e-4, "round-trip worst {worst}");
    }

    #[test]
    fn reflect_padding_matches_pytorch() {
        let input = [1.0f32, 2.0, 3.0, 4.0];
        assert_eq!(
            pad_reflect_both(&input, 2),
            vec![3.0, 2.0, 1.0, 2.0, 3.0, 4.0, 3.0, 2.0]
        );
        assert_eq!(
            pad_reflect_right(&input, 6),
            vec![1.0, 2.0, 3.0, 4.0, 3.0, 2.0]
        );
    }

    #[test]
    fn reflect_padding_handles_short_tails() {
        let input = [1.0f32, 2.0, 3.0, 4.0];
        // `pad == n - 1` is the longest reflection that stays in range.
        assert_eq!(
            pad_reflect_right(&input, 2 * input.len() - 1),
            vec![1.0, 2.0, 3.0, 4.0, 3.0, 2.0, 1.0]
        );
        // A pad longer than the signal has nothing left to mirror and zero-fills.
        let out = pad_reflect_right(&input, 5 * input.len());
        assert_eq!(out.len(), 20);
        assert_eq!(out[..7], [1.0, 2.0, 3.0, 4.0, 3.0, 2.0, 1.0]);
        assert!(out[7..].iter().all(|&sample| sample == 0.0));

        let tail_len = CHUNK / 2 + 1;
        let tail = vec![0.5f32; tail_len];
        let chunk = fit_chunk(&tail, 0, tail_len);
        assert_eq!(chunk.len(), CHUNK);
        assert!(chunk.iter().all(|&sample| sample == 0.5));
    }

    #[test]
    fn chunk_window_fades_only_at_edges() {
        let fade = ScnetConfig::DEFAULT.fade;
        let w = chunk_window(fade);
        assert_eq!(w.len(), CHUNK);
        assert_eq!(w[0], 0.0);
        assert_eq!(w[fade - 1], 1.0);
        assert_eq!(w[CHUNK / 2], 1.0);
        assert_eq!(w[CHUNK - 1], 0.0);
    }

    #[test]
    fn default_config_matches_historical_constants() {
        let c = ScnetConfig::DEFAULT;
        assert_eq!(c.step, 121_275);
        assert_eq!(c.fade, 48_510);
        assert_eq!(c.border, 363_825);
        c.validate().expect("default valid");
    }

    #[test]
    fn overlap_percent_table() {
        for (percent, step) in [
            (75u8, 121_275usize),
            (50, 242_550),
            (25, 363_825),
            (10, 436_590),
            (0, 485_100),
        ] {
            let c = ScnetConfig::from_overlap_percent(percent).expect("config");
            assert_eq!(c.step, step, "{percent}%");
            assert_eq!(c.border, 485_100 - step, "{percent}%");
            if step >= 485_100 {
                assert_eq!(c.fade, 0, "no fade into uncovered region");
            } else {
                assert_eq!(c.fade, 48_510, "{percent}%");
            }
            c.validate().expect("valid");
        }
    }

    #[test]
    fn invalid_configs_are_rejected() {
        assert!(ScnetConfig {
            step: 0,
            fade: 0,
            border: 485_100
        }
        .validate()
        .is_err());
        assert!(ScnetConfig {
            step: 485_101,
            fade: 0,
            border: 0
        }
        .validate()
        .is_err());
        assert!(ScnetConfig {
            step: 485_100,
            fade: 1,
            border: 0
        }
        .validate()
        .is_err());
        assert!(ScnetConfig {
            step: 121_275,
            fade: 0,
            border: 485_101
        }
        .validate()
        .is_err());
        assert!(ScnetConfig {
            step: 1,
            fade: 242_551,
            border: 485_099
        }
        .validate()
        .is_err());
        assert!(ScnetConfig::from_overlap_percent(101).is_err());
    }

    #[test]
    fn border_is_independent_of_step() {
        // E02.1: step, fade and border are settable independently.
        ScnetConfig {
            step: CHUNK,
            fade: 0,
            border: 1,
        }
        .validate()
        .expect("explicit border need only fit the chunk");
        ScnetConfig {
            step: 121_275,
            fade: 48_510,
            border: 0,
        }
        .validate()
        .expect("the 75 % overlap preset is valid without a border");
        ScnetConfig {
            step: 121_275,
            fade: 48_510,
            border: CHUNK,
        }
        .validate()
        .expect("border may span the whole chunk");
    }

    #[test]
    fn faded_single_sample_overlap_is_rejected() {
        let config = ScnetConfig {
            step: CHUNK - 1,
            fade: 2,
            border: 1,
        };
        assert!(config.validate().is_err());
    }

    #[test]
    fn every_sample_receives_positive_weight() {
        let length = 3 * 485_100 + 12_345;
        let presets = [75u8, 50, 25, 10, 0]
            .map(|percent| ScnetConfig::from_overlap_percent(percent).expect("config"));
        let two_sample_overlap = ScnetConfig {
            step: CHUNK - 2,
            fade: 2,
            border: 2,
        };
        // An explicit zero border changes only the whole-track padding, so the
        // 75 % preset must still give every sample a positive weight.
        let borderless_preset = ScnetConfig {
            step: 121_275,
            fade: 48_510,
            border: 0,
        };
        for config in presets
            .into_iter()
            .chain([two_sample_overlap, borderless_preset])
        {
            config.validate().expect("valid overlap");
            let window = chunk_window(config.fade);
            let mut counter = vec![0.0f32; length];
            for offset in scnet_offsets(length, config.step) {
                let len = (length - offset).min(485_100);
                let first = offset == 0;
                let last = offset + config.step >= length;
                let weight = segment_weights(&window, config.fade, first, last);
                for i in 0..len {
                    counter[offset + i] += weight[i];
                }
            }
            assert!(
                counter.iter().all(|w| *w > 0.0),
                "{config:?} left a zero-weight sample"
            );
        }
    }

    #[test]
    fn adjacent_segments_cover_the_boundary() {
        for percent in [75u8, 50] {
            let config = ScnetConfig::from_overlap_percent(percent).expect("config");
            let window = chunk_window(config.fade);
            let first = segment_weights(&window, config.fade, true, false);
            let second = segment_weights(&window, config.fade, false, false);
            for i in config.step..CHUNK {
                let sum = first[i] + second[i - config.step];
                assert!(sum > 0.0, "{percent}% zero weight at boundary sample {i}");
            }
        }
    }
}
