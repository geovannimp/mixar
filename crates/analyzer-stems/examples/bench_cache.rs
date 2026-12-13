//! E05 — Opus stem-cache rate-distortion control.
//!
//! Reads a `bench_split --dump` directory (a mixture and four matching stereo
//! `f32` stems at 44.1 kHz). For every bitrate it resamples each stem to 48 kHz,
//! encodes and decodes Ogg Opus, then measures payload bytes, timing and
//! SDR / SI-SNR. `scored_frames` is the shortest post-trim interval at 48 kHz.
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
const FRAME_BYTES: usize = 2 * std::mem::size_of::<f32>();
const DEFAULT_BITRATES: &str = "32000,48000,64000,96000,160000";
/// 100 ms at 48 kHz, dropped from both ends before comparing.
const TRIM_FRAMES: usize = 4_800;
/// Maximum decoded length difference permitted for Opus pre-skip and padding.
const MAX_OPUS_LENGTH_DELTA: usize = 5_760;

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
    let mut scored_frames = usize::MAX;
    let mut sdr = Vec::with_capacity(STEMS);
    let mut si_snr = Vec::with_capacity(STEMS);

    for (i, teacher) in teachers.iter().enumerate() {
        let teacher48 = resample_interleaved_stereo(teacher, DUMP_RATE, CACHE_RATE)
            .with_context(|| format!("resample stem{i}"))?;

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

        let (reference, estimate) = score_interval(&teacher48, &decoded)
            .with_context(|| format!("align decoded stem{i}"))?;
        scored_frames = scored_frames.min(reference.len() / 2);
        sdr.push(metric(sdr_db(reference, estimate)));
        si_snr.push(metric(si_snr_db(reference, estimate)));
    }

    let audio_seconds = (teachers[0].len() / 2) as f64 / f64::from(DUMP_RATE);
    let decode_seconds = decode.as_secs_f64();
    Ok(json!({
        "experiment": EXPERIMENT,
        "label": args.label.as_deref(),
        "bitrate_bps": bitrate,
        "stems": STEMS,
        "scored_frames": scored_frames,
        "audio_seconds": metric(Some(audio_seconds)),
        "encode_ms": metric(Some(encode.as_secs_f64() * 1e3)),
        "decode_ms": metric(Some(decode_seconds * 1e3)),
        "decode_rtf": metric(Some(decode_seconds / audio_seconds)),
        "decode_rtf_per_stem": metric(Some(decode_seconds / (audio_seconds * STEMS as f64))),
        "payload_bytes": payload_bytes,
        "mb_per_5min": metric(Some(payload_bytes as f64 / audio_seconds * 300.0 / 1e6)),
        "sdr_db_by_stem": sdr,
        "si_snr_db_by_stem": si_snr,
    }))
}

/// Validate the dump's original alignment before applying the same cap to every stem.
fn read_dump(dir: &Path, mix_frames: Option<usize>) -> Result<Vec<Vec<f32>>> {
    let rate_path = dir.join("rate");
    let rate = std::fs::read_to_string(&rate_path)
        .with_context(|| format!("read {}", rate_path.display()))?;
    if rate.trim() != "44100" {
        bail!("{} must contain {DUMP_RATE}", rate_path.display());
    }
    let mix_path = dir.join("mix.f32");
    let mix =
        std::fs::metadata(&mix_path).with_context(|| format!("read {}", mix_path.display()))?;
    let mix_bytes = mix.len();
    if !mix.is_file() || mix_bytes == 0 || !mix_bytes.is_multiple_of(FRAME_BYTES as u64) {
        bail!(
            "{} is not non-empty interleaved stereo f32",
            mix_path.display()
        );
    }
    if mix_frames == Some(0) {
        bail!("no frames left after --mix-frames");
    }
    let mut stems = Vec::with_capacity(STEMS);
    for i in 0..STEMS {
        let path = dir.join(format!("stem{i}.f32"));
        let bytes = std::fs::read(&path).with_context(|| format!("read {}", path.display()))?;
        if bytes.is_empty() || !bytes.len().is_multiple_of(FRAME_BYTES) {
            bail!("{} is not non-empty interleaved stereo f32", path.display());
        }
        if bytes.len() as u64 != mix_bytes {
            bail!(
                "{} has {} frames but mix.f32 has {}",
                path.display(),
                bytes.len() / FRAME_BYTES,
                mix_bytes / FRAME_BYTES as u64
            );
        }
        let keep = mix_frames.map_or(bytes.len(), |frames| {
            frames.saturating_mul(FRAME_BYTES).min(bytes.len())
        });
        stems.push(
            bytes[..keep]
                .as_chunks::<4>()
                .0
                .iter()
                .map(|b| f32::from_le_bytes(*b))
                .collect(),
        );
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

/// Scale-invariant SNR in dB, using the energy of the projected reference.
/// Returns `None` if the estimate has no component along the reference.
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
    if scale == 0.0 {
        return None;
    }
    let error = reference
        .iter()
        .zip(estimate)
        .map(|(&r, &e)| {
            let d = f64::from(e) - scale * f64::from(r);
            d * d
        })
        .sum();
    capped_db(scale * scale * target, error)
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

/// Compare the common trimmed interval only after bounding codec length differences.
fn score_interval<'a>(reference: &'a [f32], estimate: &'a [f32]) -> Result<(&'a [f32], &'a [f32])> {
    let difference = (reference.len() / 2).abs_diff(estimate.len() / 2);
    if difference > MAX_OPUS_LENGTH_DELTA {
        bail!("Opus length differs by {difference} frames (maximum {MAX_OPUS_LENGTH_DELTA})");
    }
    let reference = trim_pcm(reference, TRIM_FRAMES);
    let estimate = trim_pcm(estimate, TRIM_FRAMES);
    let samples = reference.len().min(estimate.len());
    Ok((&reference[..samples], &estimate[..samples]))
}

/// Drop `trim_frames` interleaved stereo frames from both ends.
fn trim_pcm(pcm: &[f32], trim_frames: usize) -> &[f32] {
    let len = pcm.len();
    let trim_samples = trim_frames * 2;
    if trim_samples * 2 >= len {
        return &[];
    }
    &pcm[trim_samples..len - trim_samples]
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
    use super::{read_dump, run_bitrate, score_interval, sdr_db, si_snr_db, trim_pcm, Args, STEMS};

    fn dump_fixture() -> tempfile::TempDir {
        let dir = tempfile::tempdir().expect("temp dump");
        std::fs::write(dir.path().join("rate"), "44100\n").expect("write rate");
        std::fs::write(dir.path().join("mix.f32"), [0; 16]).expect("write mix");
        for i in 0..STEMS {
            std::fs::write(dir.path().join(format!("stem{i}.f32")), [0; 16]).expect("write stem");
        }
        dir
    }

    #[test]
    fn read_dump_rejects_mismatched_stems_before_truncation() {
        let dir = dump_fixture();
        let stems = read_dump(dir.path(), Some(1)).expect("valid capped dump");
        assert!(stems.iter().all(|stem| stem == &[0.0, 0.0]));
        std::fs::write(dir.path().join("stem3.f32"), [0; 24]).expect("write mismatched stem");
        assert!(read_dump(dir.path(), Some(1)).is_err());
    }

    #[test]
    fn read_dump_requires_mix_and_44k1_rate() {
        let dir = dump_fixture();
        let rate = dir.path().join("rate");
        std::fs::write(&rate, "48000\n").expect("write wrong rate");
        assert!(read_dump(dir.path(), None).is_err());
        std::fs::remove_file(&rate).expect("remove rate");
        assert!(read_dump(dir.path(), None).is_err());
        std::fs::write(&rate, "44100\n").expect("restore rate");
        std::fs::remove_file(dir.path().join("mix.f32")).expect("remove mix");
        assert!(read_dump(dir.path(), None).is_err());
    }

    #[test]
    fn read_dump_rejects_partial_stereo_frames() {
        let dir = dump_fixture();
        std::fs::write(dir.path().join("mix.f32"), [0; 17]).expect("write partial mix");
        assert!(read_dump(dir.path(), None).is_err());
        std::fs::write(dir.path().join("mix.f32"), [0; 16]).expect("restore mix");
        std::fs::write(dir.path().join("stem0.f32"), [0; 17]).expect("write partial stem");
        assert!(read_dump(dir.path(), None).is_err());
    }

    #[test]
    fn cache_row_scores_trimmed_frames_and_reports_decode_rtf() {
        let dir = tempfile::tempdir().expect("temp cache");
        let args = Args {
            dump: dir.path().join("dump"),
            out: dir.path().join("cache"),
            bitrates: vec![48_000],
            jsonl: None,
            label: None,
            mix_frames: None,
        };
        let pcm: Vec<f32> = (0..44_100).map(|i| (i as f32 * 0.05).sin() * 0.1).collect();
        let row = run_bitrate(48_000, &vec![pcm; STEMS], &args).expect("Opus control row");
        let seconds = row["decode_ms"].as_f64().expect("decode_ms") / 1000.0;
        assert!(seconds > 0.0);
        assert_eq!(row["audio_seconds"].as_f64(), Some(0.5));
        let rtf = row["decode_rtf"].as_f64().expect("decode_rtf");
        assert!((rtf - seconds / 0.5).abs() < 1e-12, "{rtf}");
        let per_stem = row["decode_rtf_per_stem"].as_f64().expect("per-stem RTF");
        assert!((per_stem - seconds / 2.0).abs() < 1e-12, "{per_stem}");
        let scored = row["scored_frames"].as_u64().expect("scored_frames");
        assert!((13_440..=14_400).contains(&scored), "{scored}");
    }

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
    fn si_snr_zero_estimate_has_no_projected_target() {
        assert_eq!(si_snr_db(&[1.0, -1.0], &[0.0, 0.0]), None);
    }

    #[test]
    fn si_snr_is_gain_invariant_with_residual() {
        let reference = [1.0, -1.0, 1.0, -1.0];
        let half_gain = [0.6, -0.4, 0.4, -0.6];
        let full_gain = [1.2, -0.8, 0.8, -1.2];
        let half_score = si_snr_db(&reference, &half_gain).expect("half gain");
        let full_score = si_snr_db(&reference, &full_gain).expect("full gain");
        assert!((half_score - full_score).abs() < 0.05);
    }

    #[test]
    fn si_snr_lower_gain_does_not_hide_larger_relative_residual() {
        let reference = [1.0, -1.0, 1.0, -1.0];
        let lower_gain = [0.575, -0.425, 0.425, -0.575];
        let matched = [1.1, -0.9, 0.9, -1.1];
        assert!(
            si_snr_db(&reference, &lower_gain).expect("lower gain")
                < si_snr_db(&reference, &matched).expect("matched gain")
        );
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
        assert_eq!(trim_pcm(&pcm, 10).len(), 60);
        assert!(trim_pcm(&pcm, 60).is_empty());
    }

    #[test]
    fn opus_score_interval_allows_only_codec_length_delta() {
        let plain = vec![0.0f32; 9_700 * 2];
        let padded = vec![0.0f32; 15_461 * 2];
        let at_limit = &padded[..padded.len() - 2];
        for (reference, estimate) in [(plain.as_slice(), at_limit), (at_limit, plain.as_slice())] {
            let (reference, estimate) = score_interval(reference, estimate).expect("codec padding");
            assert_eq!(reference.len(), 200);
            assert_eq!(estimate.len(), 200);
        }
        assert!(score_interval(&plain, &padded).is_err());
    }
}
