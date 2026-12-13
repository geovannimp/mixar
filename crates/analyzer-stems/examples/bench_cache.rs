//! E05 — Opus stem-cache rate-distortion control.
//!
//! Reads a `bench_split --dump` directory (`stem0.f32` … `stem3.f32`: raw
//! interleaved stereo f32 at 44.1 kHz), then for every bitrate resamples each
//! stem to 48 kHz, encodes it as Ogg Opus, decodes it back and measures payload
//! bytes, encode/decode cost and SDR / SI-SNR against the teacher.
//!
//! ```text
//! cargo run --release -p analyzer-stems --manifest-path crates/Cargo.toml \
//!   --example bench_cache -- --dump /tmp/stems-baseline --out /tmp/e05 \
//!   --jsonl /tmp/e05.jsonl --label scnet
//! ```
//!
//! One JSON line is printed per bitrate (and appended to `--jsonl` when given).
//! Non-finite metrics become `null`.

use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use analyzer_stems::resample_interleaved_stereo;
use anyhow::{anyhow, bail, Context, Result};
use ruopus::{decode_ogg_opus, encode_ogg_opus};
use serde_json::{json, Value};

const EXPERIMENT: &str = "E05";
/// `bench_split --dump` sample rate.
const DUMP_RATE: u32 = 44_100;
/// Opus encodes at 48 kHz only.
const CACHE_RATE: u32 = 48_000;
const STEMS: usize = 4;
const DEFAULT_BITRATES: &str = "32000,48000,64000,96000,160000";
/// 100 ms at 48 kHz, dropped from both ends before comparing.
const TRIM_FRAMES: usize = 4_800;

struct Args {
    dump: PathBuf,
    out: PathBuf,
    bitrates: Vec<u32>,
    jsonl: Option<PathBuf>,
    label: Option<String>,
    mix_frames: Option<usize>,
}

fn parse_args() -> Result<Args> {
    let mut dump = None;
    let mut out = None;
    let mut bitrates = DEFAULT_BITRATES.to_string();
    let mut jsonl = None;
    let mut label = None;
    let mut mix_frames = None;

    let mut it = std::env::args().skip(1);
    while let Some(arg) = it.next() {
        let mut value = || it.next().ok_or_else(|| anyhow!("{arg} needs a value"));
        match arg.as_str() {
            "--dump" => dump = Some(PathBuf::from(value()?)),
            "--out" => out = Some(PathBuf::from(value()?)),
            "--bitrates" => bitrates = value()?,
            "--jsonl" => jsonl = Some(PathBuf::from(value()?)),
            "--label" => label = Some(value()?),
            "--mix-frames" => mix_frames = Some(value()?.parse().context("--mix-frames")?),
            other => bail!("unknown argument '{other}'"),
        }
    }

    let bitrates = bitrates
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.parse::<u32>().with_context(|| format!("bitrate '{s}'")))
        .collect::<Result<Vec<_>>>()?;
    if bitrates.is_empty() {
        bail!("--bitrates needs at least one rate");
    }

    Ok(Args {
        dump: dump.ok_or_else(|| anyhow!("--dump <dir> is required"))?,
        out: out.ok_or_else(|| anyhow!("--out <dir> is required"))?,
        bitrates,
        jsonl,
        label,
        mix_frames,
    })
}

fn main() -> Result<()> {
    let args = parse_args()?;
    let stems = read_dump(&args.dump, args.mix_frames)?;

    let mut jsonl = match &args.jsonl {
        Some(path) => Some(
            std::fs::OpenOptions::new()
                .create(true)
                .append(true)
                .open(path)
                .with_context(|| format!("open {}", path.display()))?,
        ),
        None => None,
    };

    for &bitrate in &args.bitrates {
        let line = run_bitrate(bitrate, &stems, &args)?;
        let text = serde_json::to_string(&line)?;
        println!("{text}");
        if let Some(file) = jsonl.as_mut() {
            writeln!(file, "{text}")?;
        }
    }
    Ok(())
}

/// Encode, decode and score every stem at one bitrate.
fn run_bitrate(bitrate: u32, teachers: &[Vec<f32>], args: &Args) -> Result<Value> {
    let dir = args.out.join(bitrate.to_string());
    std::fs::create_dir_all(&dir).with_context(|| format!("create {}", dir.display()))?;

    let mut encode = Duration::ZERO;
    let mut decode = Duration::ZERO;
    let mut payload_bytes = 0usize;
    let mut cache_frames = 0usize;
    let mut sdr = Vec::with_capacity(STEMS);
    let mut si_snr = Vec::with_capacity(STEMS);

    for (i, teacher) in teachers.iter().enumerate() {
        let teacher48 = resample_interleaved_stereo(teacher, DUMP_RATE, CACHE_RATE)
            .with_context(|| format!("resample stem{i}"))?;
        cache_frames = cache_frames.max(teacher48.len() / 2);

        let started = Instant::now();
        let bytes = encode_ogg_opus(&teacher48, 2, bitrate);
        encode += started.elapsed();
        payload_bytes += bytes.len();

        let path = dir.join(format!("stem{i}.ogg"));
        std::fs::write(&path, &bytes).with_context(|| format!("write {}", path.display()))?;

        let started = Instant::now();
        let (decoded, _head) =
            decode_ogg_opus(&bytes).with_context(|| format!("decode stem{i}"))?;
        decode += started.elapsed();

        // Opus pads its last 20 ms frame, so score the common trimmed window.
        let reference = trim_pcm(&teacher48, 2 * TRIM_FRAMES);
        let estimate = trim_pcm(&decoded, 2 * TRIM_FRAMES);
        let samples = reference.len().min(estimate.len());
        let reference = &reference[..samples];
        let estimate = &estimate[..samples];
        sdr.push(metric(sdr_db(reference, estimate)));
        si_snr.push(metric(si_snr_db(reference, estimate)));
    }

    let audio_seconds = cache_frames as f64 / f64::from(CACHE_RATE);
    let decode_seconds = decode.as_secs_f64();
    Ok(json!({
        "experiment": EXPERIMENT,
        "label": args.label.as_deref(),
        "bitrate_bps": bitrate,
        "stems": STEMS,
        "audio_seconds": metric(Some(audio_seconds)),
        "encode_ms": metric(Some(encode.as_secs_f64() * 1e3)),
        "decode_ms": metric(Some(decode_seconds * 1e3)),
        "decode_rtf": metric(Some(decode_seconds / (audio_seconds * STEMS as f64))),
        "payload_bytes": payload_bytes,
        "mb_per_5min": metric(Some(payload_bytes as f64 / audio_seconds * 300.0 / 1e6)),
        "sdr_db_by_stem": sdr,
        "si_snr_db_by_stem": si_snr,
    }))
}

/// Read `stem0.f32` … `stem3.f32`, optionally capped to `mix_frames` frames.
fn read_dump(dir: &Path, mix_frames: Option<usize>) -> Result<Vec<Vec<f32>>> {
    let mut stems = Vec::with_capacity(STEMS);
    for i in 0..STEMS {
        let path = dir.join(format!("stem{i}.f32"));
        let bytes = std::fs::read(&path).with_context(|| format!("read {}", path.display()))?;
        if bytes.is_empty() || !bytes.len().is_multiple_of(8) {
            bail!("{} is not non-empty interleaved stereo f32", path.display());
        }
        let mut pcm: Vec<f32> = bytes
            .as_chunks::<4>()
            .0
            .iter()
            .map(|b| f32::from_le_bytes(*b))
            .collect();
        if let Some(frames) = mix_frames {
            pcm.truncate(frames.saturating_mul(2));
        }
        if pcm.is_empty() {
            bail!("{} has no frames left after --mix-frames", path.display());
        }
        stems.push(pcm);
    }
    Ok(stems)
}

/// SDR in dB: absolute error against the reference. `None` on a length
/// mismatch, an empty input or a silent reference.
fn sdr_db(reference: &[f32], estimate: &[f32]) -> Option<f64> {
    if reference.len() != estimate.len() || reference.is_empty() {
        return None;
    }
    let target = energy(reference);
    if target <= 0.0 || !target.is_finite() {
        return None;
    }
    let error = reference
        .iter()
        .zip(estimate)
        .map(|(&r, &e)| {
            let d = f64::from(e) - f64::from(r);
            d * d
        })
        .sum();
    capped_db(target, error)
}

/// Scale-invariant SNR in dB: the estimate is first fitted to the reference.
/// Same `None` and cap rules as [`sdr_db`].
fn si_snr_db(reference: &[f32], estimate: &[f32]) -> Option<f64> {
    if reference.len() != estimate.len() || reference.is_empty() {
        return None;
    }
    let target = energy(reference);
    if target <= 0.0 || !target.is_finite() {
        return None;
    }
    let cross: f64 = reference
        .iter()
        .zip(estimate)
        .map(|(&r, &e)| f64::from(r) * f64::from(e))
        .sum();
    let scale = cross / target;
    let error = reference
        .iter()
        .zip(estimate)
        .map(|(&r, &e)| {
            let d = f64::from(e) - scale * f64::from(r);
            d * d
        })
        .sum();
    capped_db(target, error)
}

fn energy(samples: &[f32]) -> f64 {
    samples
        .iter()
        .map(|&s| {
            let s = f64::from(s);
            s * s
        })
        .sum()
}

/// `10 log10(target / error)`, capped at 200 dB once the residual is negligible.
fn capped_db(target: f64, error: f64) -> Option<f64> {
    if !error.is_finite() {
        return None;
    }
    if error < 1e-20 * target {
        return Some(200.0);
    }
    Some(10.0 * (target / error).log10())
}

/// Drop `trim_frames` samples (not frames — interleaved stereo passes twice
/// the frame count) from both ends.
fn trim_pcm(pcm: &[f32], trim_frames: usize) -> &[f32] {
    let len = pcm.len();
    if trim_frames.saturating_mul(2) >= len {
        return &[];
    }
    &pcm[trim_frames..len - trim_frames]
}

/// JSON number, or `null` when the metric is unavailable or not finite.
fn metric(value: Option<f64>) -> Value {
    match value {
        Some(v) if v.is_finite() => Value::from(v),
        _ => Value::Null,
    }
}

#[cfg(test)]
mod tests {
    use super::{sdr_db, si_snr_db, trim_pcm};

    #[test]
    fn si_snr_identical_is_capped_high() {
        let x: Vec<f32> = (0..4800).map(|i| (i as f32 * 0.01).sin()).collect();
        assert_eq!(si_snr_db(&x, &x), Some(200.0));
    }

    #[test]
    fn si_snr_is_scale_invariant_and_rejects_bad_input() {
        let x: Vec<f32> = (0..4800).map(|i| (i as f32 * 0.01).sin()).collect();
        let y: Vec<f32> = x.iter().map(|s| s * 2.0).collect();
        assert_eq!(si_snr_db(&x, &y), Some(200.0));
        assert_eq!(si_snr_db(&x[..10], &x), None);
        assert_eq!(si_snr_db(&[0.0; 16], &[0.0; 16]), None);
    }

    #[test]
    fn sdr_is_absolute_and_rejects_bad_input() {
        let x: Vec<f32> = (0..4800).map(|i| (i as f32 * 0.01).sin()).collect();
        let y: Vec<f32> = x.iter().map(|s| s * 2.0).collect();
        assert_eq!(sdr_db(&x, &x), Some(200.0));
        let doubled = sdr_db(&x, &y).expect("sdr");
        assert!(
            doubled.abs() < 1e-3,
            "doubling the estimate is 0 dB SDR: {doubled}"
        );
        assert_eq!(sdr_db(&x[..10], &x), None);
        assert_eq!(sdr_db(&[0.0; 16], &[0.0; 16]), None);
    }

    #[test]
    fn trim_removes_frames_from_both_ends() {
        let pcm = vec![0.0f32; 100];
        assert_eq!(trim_pcm(&pcm, 10).len(), 80);
        assert!(trim_pcm(&pcm, 60).is_empty());
    }
}
