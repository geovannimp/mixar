//! E05 — Opus stem-cache rate-distortion control.
//!
//! Reads a `bench_split --dump` directory (a mixture and four matching stereo
//! `f32` stems at 44.1 kHz). For every bitrate it resamples each stem to 48 kHz,
//! encodes and decodes Ogg Opus, then measures payload bytes, timing and
//! SDR / SI-SNR. Encoding is CELT-only with the codec's single 120-sample
//! delay (see [`encode_celt_ogg_opus`]). Frame counts are at 48 kHz and
//! `scored_frames` excludes 100 ms from each end of the common decoded
//! interval.
//!
//! ```text
//! cargo run --release -p analyzer-stems --manifest-path crates/Cargo.toml \
//!   --example bench_cache -- --dump /tmp/stems-baseline --out /tmp/e05 \
//!   --jsonl /tmp/e05.jsonl --label scnet
//! ```
//!
//! One JSON line is printed per bitrate (and appended to `--jsonl` when given).
//! `--git-sha` (or `MIXAR_GIT_SHA`) records the experiment revision as
//! `experiment_git_sha`, distinct from the dump's `teacher_git_sha`.
//! Non-finite metrics become `null`.

use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use analyzer_stems::{detect_git_sha, resample_interleaved_stereo, sha256_file_hex};
use anyhow::{anyhow, bail, Context, Result};
use ruopus::ogg::{OggOpusWriter, OpusHead, OpusTags};
use ruopus::{decode_ogg_opus, Bandwidth, OpusEncoder};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

#[path = "support/dump_manifest.rs"]
mod dump_manifest;
use dump_manifest::{DumpManifest, DUMP_MANIFEST_FILE, DUMP_SCHEMA};

const EXPERIMENT: &str = "E05";
/// `bench_split --dump` sample rate.
const DUMP_RATE: u32 = 44_100;
/// Opus encodes at 48 kHz only.
const CACHE_RATE: u32 = 48_000;
const STEMS: usize = 4;
const FRAME_BYTES: usize = 2 * std::mem::size_of::<f32>();
const DEFAULT_BITRATES: &str = "32000,48000,64000,96000,160000";
/// Opus supports 6 kb/s to 510 kb/s (RFC 6716 §2); the CELT encoder narrows
/// the target to `i32`, so anything outside this range would be mislabeled.
const MIN_BITRATE: u32 = 6_000;
const MAX_BITRATE: u32 = 510_000;
/// 100 ms at 48 kHz, dropped from both ends before comparing.
const TRIM_FRAMES: usize = 4_800;
/// Maximum decoded frame loss permitted for Opus pre-skip and padding.
const MAX_OPUS_LENGTH_DELTA: usize = 5_760;
/// CELT MDCT delay at 48 kHz; the only mode delay the encoder emits.
const CELT_DELAY_FRAMES: usize = 120;

struct Args {
    dump: PathBuf,
    out: PathBuf,
    bitrates: Vec<u32>,
    jsonl: Option<PathBuf>,
    label: Option<String>,
    mix_frames: Option<usize>,
    /// Experiment revision; the manifest's `git_sha` is the dump producer.
    git_sha: Option<String>,
}

#[derive(Debug)]
struct Dump {
    stems: Vec<Vec<f32>>,
    manifest: DumpManifest,
    manifest_sha256: String,
}

fn parse_args() -> Result<Args> {
    let mut dump = None;
    let mut out = None;
    let mut bitrates = DEFAULT_BITRATES.to_string();
    let mut jsonl = None;
    let mut label = None;
    let mut mix_frames = None;
    let mut git_sha = None;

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
            "--git-sha" => git_sha = Some(value()?),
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
    validate_bitrates(&bitrates)?;

    Ok(Args {
        dump: dump.ok_or_else(|| anyhow!("--dump <dir> is required"))?,
        out: out.ok_or_else(|| anyhow!("--out <dir> is required"))?,
        bitrates,
        jsonl,
        label,
        mix_frames,
        git_sha: git_sha.or_else(detect_git_sha),
    })
}

/// Reject bitrates the Opus encoder cannot represent faithfully, naming the
/// offending value before any output directory is created.
fn validate_bitrates(bitrates: &[u32]) -> Result<()> {
    for &bitrate in bitrates {
        if !(MIN_BITRATE..=MAX_BITRATE).contains(&bitrate) {
            bail!(
                "bitrate {bitrate} bps is outside the Opus range \
                 {MIN_BITRATE}..={MAX_BITRATE} bps"
            );
        }
    }
    Ok(())
}

fn main() -> Result<()> {
    let args = parse_args()?;
    let dump = read_dump(&args.dump, args.mix_frames)?;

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
        let line = run_bitrate(bitrate, &dump, &args)?;
        let text = serde_json::to_string(&line)?;
        println!("{text}");
        if let Some(file) = jsonl.as_mut() {
            writeln!(file, "{text}")?;
        }
    }
    Ok(())
}

/// Encode, decode and score every stem at one bitrate.
fn run_bitrate(bitrate: u32, dump: &Dump, args: &Args) -> Result<Value> {
    let dir = args.out.join(bitrate.to_string());
    std::fs::create_dir_all(&dir).with_context(|| format!("create {}", dir.display()))?;

    let mut encode = Duration::ZERO;
    let mut decode = Duration::ZERO;
    let mut payload_bytes = 0usize;
    let mut codec_frames = None;
    let mut sdr = Vec::with_capacity(STEMS);
    let mut si_snr = Vec::with_capacity(STEMS);

    for (i, teacher) in dump.stems.iter().enumerate() {
        let teacher48 = resample_interleaved_stereo(teacher, DUMP_RATE, CACHE_RATE)
            .with_context(|| format!("resample stem{i}"))?;

        let started = Instant::now();
        let bytes = encode_celt_ogg_opus(&teacher48, 2, bitrate)
            .with_context(|| format!("encode stem{i} at {bitrate} bps"))?;
        encode += started.elapsed();
        payload_bytes += bytes.len();

        let path = dir.join(format!("stem{i}.ogg"));
        std::fs::write(&path, &bytes).with_context(|| format!("write {}", path.display()))?;

        let started = Instant::now();
        let (decoded, _head) =
            decode_ogg_opus(&bytes).with_context(|| format!("decode stem{i}"))?;
        decode += started.elapsed();

        let (trimmed, pad_frames) = trim_celt_decode(&teacher48, &decoded)
            .with_context(|| format!("align decoded stem{i}"))?;
        let (reference, estimate, _, lost_frames) = score_interval(&teacher48, trimmed)
            .with_context(|| format!("score decoded stem{i}"))?;
        let frames = (
            decoded.len() / 2,
            pad_frames,
            lost_frames,
            reference.len() / 2,
        );
        if let Some(previous) = codec_frames {
            if frames != previous {
                bail!("Opus decoded length for stem{i} differs from stem0");
            }
        } else {
            codec_frames = Some(frames);
        }
        sdr.push(metric(sdr_db(reference, estimate)));
        si_snr.push(metric(si_snr_db(reference, estimate)));
    }

    let (decoded_frames, pad_frames, lost_frames, scored_frames) =
        codec_frames.expect("four teacher stems");
    let audio_seconds = (dump.stems[0].len() / 2) as f64 / f64::from(DUMP_RATE);
    let decode_seconds = decode.as_secs_f64();
    Ok(json!({
        "experiment": EXPERIMENT,
        "label": args.label.as_deref(),
        "dump_manifest_sha256": dump.manifest_sha256,
        "teacher_model": dump.manifest.model,
        "teacher_model_sha256": dump.manifest.model_sha256,
        "teacher_ep": dump.manifest.ep,
        "teacher_git_sha": dump.manifest.git_sha,
        "experiment_git_sha": args.git_sha,
        "bitrate_bps": bitrate,
        "stems": STEMS,
        "decoded_frames": decoded_frames,
        "pad_frames": pad_frames,
        "lost_frames": lost_frames,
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

/// Encode interleaved 48 kHz PCM as an Ogg Opus stream with a fixed codec
/// delay: CELT-only [`OpusEncoder::encode`] frames, never `encode_auto`.
///
/// `encode_auto` can mix SILK/hybrid (69-sample delay) and CELT (120-sample
/// delay) frames inside one stream, but the decoder applies the single
/// pre-skip in `OpusHead`, so mixed-mode frames drift inside the scored
/// interval. CELT-only coding has one 120-sample MDCT delay, matching
/// `OpusHead::family0(channels, 120, 48_000)`.
///
/// The input is padded with [`CELT_DELAY_FRAMES`] zero frames before framing so
/// the last real samples' MDCT overlap is coded in a following packet instead
/// of being truncated; the decoder then leaves the input plus whole-packet
/// padding, which [`trim_celt_decode`] removes.
fn encode_celt_ogg_opus(pcm: &[f32], channels: usize, bitrate: u32) -> Result<Vec<u8>> {
    const FRAME_FRAMES: usize = 960; // 20 ms at 48 kHz

    let head = OpusHead::family0(channels as u8, CELT_DELAY_FRAMES as u16, CACHE_RATE);
    let tags = OpusTags {
        vendor: b"analyzer-stems".to_vec(),
        comments: Vec::new(),
    };
    let mut writer = OggOpusWriter::new(&head, &tags, 1);
    let mut encoder = OpusEncoder::new(channels);
    encoder.set_bandwidth(Bandwidth::FullBand);
    encoder.set_bitrate(Some(bitrate));

    let input_frames = pcm.len() / channels;
    let padded_frames = (input_frames + CELT_DELAY_FRAMES).div_ceil(FRAME_FRAMES) * FRAME_FRAMES;
    let packets = padded_frames / FRAME_FRAMES;
    let mut partial = Vec::new();
    for packet in 0..packets {
        let start = packet * FRAME_FRAMES;
        let end = start + FRAME_FRAMES;
        let frame: &[f32] = if end <= input_frames {
            &pcm[start * channels..end * channels]
        } else {
            // A tail packet holds at most the remaining input plus zeros.
            partial.clear();
            partial.resize(FRAME_FRAMES * channels, 0.0);
            let available = input_frames.saturating_sub(start).min(FRAME_FRAMES);
            // Once the input ends mid-packet, a whole later packet can start
            // past `input_frames`; only copy input that actually exists.
            if available > 0 {
                partial[..available * channels]
                    .copy_from_slice(&pcm[start * channels..(start + available) * channels]);
            }
            &partial
        };
        let encoded = encoder
            .encode(frame, 1275)
            .with_context(|| format!("CELT Opus encode at {bitrate} bps"))?;
        writer.push(&encoded, packet + 1 == packets);
    }
    Ok(writer.finish())
}

/// Validate the dump's original alignment before applying the same cap to every stem.
fn read_dump(dir: &Path, mix_frames: Option<usize>) -> Result<Dump> {
    let manifest_path = dir.join(DUMP_MANIFEST_FILE);
    let manifest_bytes = std::fs::read(&manifest_path)
        .with_context(|| format!("read {}", manifest_path.display()))?;
    let manifest: DumpManifest = serde_json::from_slice(&manifest_bytes)
        .with_context(|| format!("parse {}", manifest_path.display()))?;
    if manifest.schema != DUMP_SCHEMA {
        bail!("{} schema must be {DUMP_SCHEMA}", manifest_path.display());
    }
    if manifest.sample_rate != DUMP_RATE {
        bail!(
            "{} sample_rate must be {DUMP_RATE}",
            manifest_path.display()
        );
    }
    let rate_path = dir.join("rate");
    let rate = std::fs::read_to_string(&rate_path)
        .with_context(|| format!("read {}", rate_path.display()))?;
    if rate.trim() != "44100" {
        bail!("{} must contain {DUMP_RATE}", rate_path.display());
    }
    if manifest.rate_file != rate.trim() {
        bail!(
            "{} rate_file does not match {}",
            manifest_path.display(),
            rate_path.display()
        );
    }
    let mix_path = dir.join("mix.f32");
    let mix =
        std::fs::metadata(&mix_path).with_context(|| format!("read {}", mix_path.display()))?;
    if !mix.is_file() {
        bail!("{} is not a regular file", mix_path.display());
    }
    check_frames(&mix_path, mix.len(), manifest.frames)?;
    let mix_sha256 =
        sha256_file_hex(&mix_path).with_context(|| format!("hash {}", mix_path.display()))?;
    check_hash(&mix_path, &mix_sha256, &manifest.mix_sha256)?;
    if mix_frames == Some(0) {
        bail!("no frames left after --mix-frames");
    }
    let keep =
        mix_frames.map_or(manifest.frames, |frames| frames.min(manifest.frames)) * FRAME_BYTES;
    let mut stems = Vec::with_capacity(STEMS);
    for (i, stem_hash) in manifest.stems_sha256.iter().enumerate() {
        let path = dir.join(format!("stem{i}.f32"));
        let bytes = std::fs::read(&path).with_context(|| format!("read {}", path.display()))?;
        check_frames(&path, bytes.len() as u64, manifest.frames)?;
        check_hash(&path, &hex::encode(Sha256::digest(&bytes)), stem_hash)?;
        stems.push(
            bytes[..keep]
                .as_chunks::<4>()
                .0
                .iter()
                .map(|b| f32::from_le_bytes(*b))
                .collect(),
        );
    }
    Ok(Dump {
        stems,
        manifest,
        manifest_sha256: hex::encode(Sha256::digest(&manifest_bytes)),
    })
}

fn check_frames(path: &Path, bytes: u64, frames: usize) -> Result<()> {
    if bytes == 0 || !bytes.is_multiple_of(FRAME_BYTES as u64) {
        bail!("{} is not non-empty interleaved stereo f32", path.display());
    }
    let actual = bytes / FRAME_BYTES as u64;
    if actual != frames as u64 {
        bail!(
            "{} has {actual} frames but manifest.json declares {frames}",
            path.display()
        );
    }
    Ok(())
}

fn check_hash(path: &Path, actual: &str, expected: &str) -> Result<()> {
    if actual != expected {
        bail!(
            "{} SHA-256 does not match manifest.json (stale dump)",
            path.display()
        );
    }
    Ok(())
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

/// Scale-invariant SNR in dB after removing both signals' DC offsets.
/// Returns `None` if the estimate has no component along the reference.
fn si_snr_db(reference: &[f32], estimate: &[f32]) -> Option<f64> {
    if reference.len() != estimate.len() || reference.is_empty() {
        return None;
    }
    let mean = |samples: &[f32]| {
        samples.iter().map(|&sample| f64::from(sample)).sum::<f64>() / samples.len() as f64
    };
    let reference_mean = mean(reference);
    let estimate_mean = mean(estimate);
    let centered = || {
        reference
            .iter()
            .zip(estimate)
            .map(|(&r, &e)| (f64::from(r) - reference_mean, f64::from(e) - estimate_mean))
    };
    let (target, signal, cross) = centered()
        .fold((0.0, 0.0, 0.0), |(target, signal, cross), (r, e)| {
            (target + r * r, signal + e * e, cross + r * e)
        });
    if target <= 1e-12 || !target.is_finite() || signal <= 1e-12 || !signal.is_finite() {
        return None;
    }
    let scale = cross / target;
    if scale == 0.0 {
        return None;
    }
    let error = centered()
        .map(|(r, e)| {
            let d = e - scale * r;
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

/// `10 log10(target / error)`, capped at 120 dB by a `1e-12` relative error floor.
fn capped_db(target: f64, error: f64) -> Option<f64> {
    if !error.is_finite() {
        return None;
    }
    if error <= 1e-12 * target {
        return Some(120.0);
    }
    Some(10.0 * (target / error).log10())
}

/// Bound the fixed-delay CELT stream's length delta and trim its whole-packet
/// padding back to the input frame count.
///
/// The decoder's pre-skip removes exactly the 120 warm-up samples, so the
/// decoded stream is never shorter than the input; anything longer is the
/// zero-padded final packet. The trimmed estimate is then safe to score.
fn trim_celt_decode<'a>(reference: &[f32], estimate: &'a [f32]) -> Result<(&'a [f32], usize)> {
    let input_frames = reference.len() / 2;
    let decoded_frames = estimate.len() / 2;
    let Some(pad_frames) = decoded_frames.checked_sub(input_frames) else {
        bail!(
            "CELT-only Opus decode is shorter than its input \
             ({decoded_frames} < {input_frames} frames)"
        );
    };
    if pad_frames > MAX_OPUS_LENGTH_DELTA {
        bail!("CELT-only Opus padding {pad_frames} frames exceeds {MAX_OPUS_LENGTH_DELTA}");
    }
    Ok((&estimate[..input_frames * 2], pad_frames))
}

/// Compare the common trimmed interval only after bounding the decoded frame delta.
fn score_interval<'a>(
    reference: &'a [f32],
    estimate: &'a [f32],
) -> Result<(&'a [f32], &'a [f32], usize, usize)> {
    let input_frames = reference.len() / 2;
    let decoded_frames = estimate.len() / 2;
    // The decoder can pad the final packet or lose pre-skip samples, so the
    // length difference is signed. Both directions are covered by the 100 ms
    // end trims as long as they stay within one 120 ms Opus packet.
    let delta = decoded_frames as i64 - input_frames as i64;
    let pad_frames = delta.max(0) as usize;
    let lost_frames = (-delta).max(0) as usize;
    if pad_frames.max(lost_frames) > MAX_OPUS_LENGTH_DELTA {
        bail!(
            "Opus length delta {delta} frames exceeds {MAX_OPUS_LENGTH_DELTA} \
             (pad {pad_frames}, lost {lost_frames})"
        );
    }
    let reference = trim_pcm(reference, TRIM_FRAMES);
    let estimate = trim_pcm(estimate, TRIM_FRAMES);
    if reference.is_empty() || estimate.is_empty() {
        bail!(
            "scored interval is empty after the 100 ms trim at each end; \
             --mix-frames must keep more than 200 ms of audio"
        );
    }
    let samples = reference.len().min(estimate.len());
    Ok((
        &reference[..samples],
        &estimate[..samples],
        pad_frames,
        lost_frames,
    ))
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
    use super::{
        encode_celt_ogg_opus, read_dump, run_bitrate, score_interval, sdr_db, si_snr_db,
        trim_celt_decode, trim_pcm, validate_bitrates, Args, MAX_OPUS_LENGTH_DELTA, STEMS,
    };
    use ruopus::decode_ogg_opus;
    use sha2::{Digest, Sha256};

    fn write_pcm_dump(dir: &std::path::Path, bytes: &[u8]) {
        use serde_json::json;

        std::fs::write(dir.join("rate"), "44100\n").expect("write rate");
        std::fs::write(dir.join("mix.f32"), bytes).expect("write mix");
        for i in 0..STEMS {
            std::fs::write(dir.join(format!("stem{i}.f32")), bytes).expect("write stem");
        }
        let digest = hex::encode(Sha256::digest(bytes));
        let stem_hashes = [&digest; STEMS];
        let manifest = json!({
            "schema": 1,
            "git_sha": null,
            "source_audio": "fixture.wav",
            "source_sha256": "a".repeat(64),
            "seconds": (bytes.len() / 8) as f64 / 44_100.0,
            "model": "fixture-model",
            "model_sha256": "b".repeat(64),
            "ep": "cpu",
            "overlap_percent": 75,
            "sample_rate": 44_100,
            "frames": bytes.len() / 8,
            "rate_file": "44100",
            "mix_sha256": digest,
            "stems_sha256": stem_hashes,
        });
        std::fs::write(
            dir.join("manifest.json"),
            serde_json::to_vec(&manifest).expect("serialize manifest"),
        )
        .expect("write manifest");
    }

    fn dump_fixture() -> tempfile::TempDir {
        let dir = tempfile::tempdir().expect("temp dump");
        write_pcm_dump(dir.path(), &[0; 16]);
        dir
    }

    #[test]
    fn read_dump_rejects_mismatched_stems_before_truncation() {
        let dir = dump_fixture();
        let dump = read_dump(dir.path(), Some(1)).expect("valid capped dump");
        assert!(dump.stems.iter().all(|stem| stem == &[0.0, 0.0]));
        std::fs::write(dir.path().join("stem3.f32"), [0; 24]).expect("write mismatched stem");
        assert!(read_dump(dir.path(), Some(1)).is_err());
    }

    #[test]
    fn read_dump_rejects_stale_mix_and_stem_hashes_before_truncation() {
        let dir = dump_fixture();
        let mut replacement = [0; 16];
        replacement[15] = 1;
        for name in ["mix.f32", "stem3.f32"] {
            let path = dir.path().join(name);
            std::fs::write(&path, replacement).expect("overwrite beyond frame cap");
            let error = read_dump(dir.path(), Some(1)).expect_err("stale manifest");
            let message = error.to_string();
            assert!(
                message.contains(name) && message.contains("SHA-256"),
                "{message}"
            );
            std::fs::write(&path, [0; 16]).expect("restore original");
        }
    }

    #[test]
    fn read_dump_requires_matching_manifest_header() {
        let dir = dump_fixture();
        let path = dir.path().join("manifest.json");
        let original: serde_json::Value =
            serde_json::from_slice(&std::fs::read(&path).expect("manifest")).expect("JSON");
        for (field, value) in [("schema", 2), ("sample_rate", 48_000), ("frames", 1)] {
            let mut manifest = original.clone();
            manifest[field] = value.into();
            std::fs::write(&path, serde_json::to_vec(&manifest).expect("JSON")).expect("manifest");
            let error = read_dump(dir.path(), Some(1)).expect_err("bad manifest header");
            assert!(error.to_string().contains(field), "{error}");
        }
        std::fs::remove_file(&path).expect("remove manifest");
        let error = read_dump(dir.path(), None).expect_err("missing manifest");
        assert!(error.to_string().contains("manifest.json"), "{error}");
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
    fn celt_opus_stream_has_fixed_delay_and_exact_trimmed_length() {
        let input_frames = 960 * 8;
        let impulse_frame = 960 * 2 + 240;
        for bitrate in [32_000, 160_000] {
            let mut pcm = vec![0.0f32; input_frames * 2];
            pcm[impulse_frame * 2] = 0.9;
            let bytes = encode_celt_ogg_opus(&pcm, 2, bitrate).expect("CELT Opus encode");
            let (decoded, head) = decode_ogg_opus(&bytes).expect("decode Ogg Opus");
            assert_eq!(head.pre_skip, 120, "fixed CELT delay at {bitrate} bps");
            let (trimmed, pad) = trim_celt_decode(&pcm, &decoded).expect("bounded CELT decode");
            assert_eq!(
                trimmed.len(),
                pcm.len(),
                "{bitrate} bps decoded-after-trim length"
            );
            assert!(
                pad > 0 && pad <= MAX_OPUS_LENGTH_DELTA,
                "{bitrate} bps pad {pad}"
            );
            let peak = trimmed
                .iter()
                .enumerate()
                .filter(|(i, _)| i % 2 == 0)
                .max_by(|a, b| a.1.abs().partial_cmp(&b.1.abs()).expect("finite"))
                .map(|(i, _)| i / 2)
                .expect("left channel");
            assert!(
                (peak as i64 - impulse_frame as i64).abs() <= 1,
                "{bitrate} bps impulse moved from {impulse_frame} to {peak} (pad {pad})"
            );
        }
    }

    #[test]
    fn bitrates_must_stay_inside_the_opus_range() {
        for bitrate in [0, 5_999, 510_001] {
            let error = validate_bitrates(&[bitrate]).expect_err("out-of-range bitrate");
            assert!(
                error.to_string().contains(&bitrate.to_string()),
                "{error} does not name {bitrate}"
            );
        }
        validate_bitrates(&[32_000, 160_000]).expect("supported bitrates");
        validate_bitrates(&[6_000, 510_000]).expect("range bounds are supported");
    }

    #[test]
    fn celt_opus_encoding_handles_a_packet_that_starts_past_the_input() {
        // 11,518 frames plus the 120-frame warm-up flush needs 13 packets; the
        // last starts at frame 11,520, past the input, so it is all zeros.
        let input_frames = 11_518;
        let pcm: Vec<f32> = (0..input_frames * 2)
            .map(|i| (i as f32 * 0.01).sin() * 0.1)
            .collect();
        let bytes = encode_celt_ogg_opus(&pcm, 2, 32_000).expect("CELT Opus encode");
        let (decoded, _) = decode_ogg_opus(&bytes).expect("decode Ogg Opus");
        let (trimmed, pad) = trim_celt_decode(&pcm, &decoded).expect("bounded CELT decode");
        assert_eq!(trimmed.len(), pcm.len());
        assert!(pad > 0 && pad <= MAX_OPUS_LENGTH_DELTA, "pad {pad}");
        let (_, _, _, lost) = score_interval(&pcm, trimmed).expect("score CELT interval");
        assert_eq!(lost, 0);
    }

    #[test]
    fn cache_row_reports_fixed_delay_opus_padding_and_scores_the_trimmed_interval() {
        let dir = tempfile::tempdir().expect("temp cache");
        let dump = dir.path().join("dump");
        std::fs::create_dir(&dump).expect("create dump");
        let args = Args {
            dump,
            out: dir.path().join("cache"),
            bitrates: vec![32_000],
            jsonl: None,
            label: None,
            mix_frames: None,
            git_sha: None,
        };
        // Twelve 20 ms packets leave audio after the 100 ms trim at each end.
        let pcm: Vec<f32> = (0..882 * 12 * 2)
            .map(|i| (i as f32 * 0.05).sin() * 0.1)
            .collect();
        let bytes: Vec<u8> = pcm.iter().flat_map(|sample| sample.to_le_bytes()).collect();
        write_pcm_dump(&args.dump, &bytes);
        let dump = read_dump(&args.dump, None).expect("valid Opus fixture");
        let row = run_bitrate(32_000, &dump, &args).expect("Opus control row");
        let lost = row["lost_frames"].as_u64().expect("lost_frames");
        assert_eq!(lost, 0, "CELT-only coding never loses pre-skip frames");
        let decoded = row["decoded_frames"].as_u64().expect("decoded_frames");
        let pad = row["pad_frames"].as_u64().expect("pad_frames");
        assert_eq!(decoded - pad, 960 * 12);
        assert!(
            pad > 0 && pad <= MAX_OPUS_LENGTH_DELTA as u64,
            "the 120-frame warm-up flush pads in whole packets: {row}"
        );
        let seconds = row["decode_ms"].as_f64().expect("decode_ms") / 1000.0;
        assert!(seconds > 0.0);
        assert_eq!(row["audio_seconds"].as_f64(), Some(0.24));
        let rtf = row["decode_rtf"].as_f64().expect("decode_rtf");
        assert!((rtf - seconds / 0.24).abs() < 1e-12, "{rtf}");
        let per_stem = row["decode_rtf_per_stem"].as_f64().expect("per-stem RTF");
        assert!((per_stem - seconds / 0.96).abs() < 1e-12, "{per_stem}");
        let scored = row["scored_frames"].as_u64().expect("scored_frames");
        assert!(scored > 0);
        assert_eq!(scored, 960 * 12 - 2 * 4_800);
        let manifest = std::fs::read(args.dump.join("manifest.json")).expect("read manifest");
        assert_eq!(
            row["dump_manifest_sha256"],
            hex::encode(Sha256::digest(manifest))
        );
        assert_eq!(row["teacher_model"], "fixture-model");
        assert_eq!(row["teacher_model_sha256"], "b".repeat(64));
        assert_eq!(row["teacher_ep"], "cpu");
        assert_eq!(row.get("teacher_git_sha"), Some(&serde_json::Value::Null));
    }

    #[test]
    fn si_snr_identical_is_capped_high() {
        let x: Vec<f32> = (0..4800).map(|i| (i as f32 * 0.01).sin()).collect();
        assert_eq!(si_snr_db(&x, &x), Some(120.0));
    }

    #[test]
    fn si_snr_is_scale_invariant_and_rejects_bad_input() {
        let x: Vec<f32> = (0..4800).map(|i| (i as f32 * 0.01).sin()).collect();
        let y: Vec<f32> = x.iter().map(|s| s * 2.0).collect();
        assert_eq!(si_snr_db(&x, &y), Some(120.0));
        assert_eq!(si_snr_db(&x[..10], &x), None);
        assert_eq!(si_snr_db(&[0.0; 16], &[0.0; 16]), None);
    }

    #[test]
    fn si_snr_zero_estimate_has_no_projected_target() {
        assert_eq!(si_snr_db(&[1.0, -1.0], &[0.0, 0.0]), None);
    }

    #[test]
    fn si_snr_ignores_constant_offsets_but_sdr_does_not() {
        let reference = [3.0, 1.0, 3.0, 1.0];
        let estimate = [4.5, 2.5, 3.5, 1.5];
        let shifted = estimate.map(|sample| sample + 8.0);
        let expected = 10.0 * 4.0_f64.log10();
        for estimate in [&estimate, &shifted] {
            assert!((si_snr_db(&reference, estimate).expect("SI-SNR") - expected).abs() < 1e-12);
        }
        assert!(sdr_db(&reference, &shifted) < sdr_db(&reference, &estimate));
    }

    #[test]
    fn si_snr_caps_a_1e_minus_13_relative_residual() {
        let reference = [1.0, -1.0, 1.0, -1.0];
        let noise = 1e-13_f32.sqrt();
        let estimate = [1.0 + noise, -1.0 + noise, 1.0 - noise, -1.0 - noise];
        assert_eq!(si_snr_db(&reference, &estimate), Some(120.0));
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
        assert_eq!(sdr_db(&x, &x), Some(120.0));
        let doubled = sdr_db(&x, &y).expect("sdr");
        assert!(
            doubled.abs() < 1e-3,
            "doubling the estimate is 0 dB SDR: {doubled}"
        );
        assert_eq!(sdr_db(&x[..10], &x), None);
        assert_eq!(sdr_db(&[0.0; 16], &[0.0; 16]), None);
    }

    #[test]
    fn score_interval_rejects_a_clip_fully_consumed_by_the_trim() {
        // `--mix-frames 4410` is 100 ms at 44.1 kHz, i.e. 4800 frames after
        // resampling to 48 kHz: the 100 ms trim at each end leaves nothing.
        let clip = vec![0.0f32; 4_800 * 2];
        let error = score_interval(&clip, &clip).expect_err("empty scored interval");
        let message = error.to_string();
        assert!(
            message.contains("--mix-frames") && message.contains("100 ms"),
            "{message}"
        );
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
        let (reference, estimate, pad, lost) =
            score_interval(at_limit, &plain).expect("maximum frame loss");
        assert_eq!((pad, lost), (0, 5_760));
        assert_eq!(reference.len(), 200);
        assert_eq!(estimate.len(), 200);
        let (reference, estimate, pad, lost) =
            score_interval(&plain, at_limit).expect("maximum decoded padding");
        assert_eq!((pad, lost), (5_760, 0));
        assert_eq!(reference.len(), 200);
        assert_eq!(estimate.len(), 200);
        assert!(
            score_interval(&plain, &padded).is_err(),
            "decoded padding over the limit"
        );
        assert!(
            score_interval(&padded, &plain).is_err(),
            "lost over the limit"
        );
    }

    #[test]
    fn cache_row_allows_opus_padding_the_final_packet() {
        let dir = tempfile::tempdir().expect("temp cache");
        let dump = dir.path().join("dump");
        std::fs::create_dir(&dump).expect("create dump");
        let args = Args {
            dump,
            out: dir.path().join("cache"),
            bitrates: vec![32_000],
            jsonl: None,
            label: None,
            mix_frames: None,
            git_sha: None,
        };
        // 44,541 dump frames resample to exactly 48,480 frames at 48 kHz, which
        // is 50.5 Opus packets: the encoder zero-pads the last packet, so the
        // decode is longer than the input instead of losing frames.
        let pcm: Vec<f32> = (0..44_541 * 2)
            .map(|i| (i as f32 * 0.05).sin() * 0.1)
            .collect();
        let bytes: Vec<u8> = pcm.iter().flat_map(|sample| sample.to_le_bytes()).collect();
        write_pcm_dump(&args.dump, &bytes);
        let dump = read_dump(&args.dump, None).expect("valid Opus fixture");
        let row = run_bitrate(32_000, &dump, &args).expect("padded Opus control row");
        let pad = row["pad_frames"].as_u64().expect("pad_frames");
        let decoded = row["decoded_frames"].as_u64().expect("decoded_frames");
        assert!(pad > 0, "expected decoded padding: {row}");
        assert_eq!(row["lost_frames"].as_u64(), Some(0));
        assert_eq!(decoded - pad, 48_480);
        assert!(row["scored_frames"].as_u64().expect("scored_frames") > 0);
    }

    #[test]
    fn cache_row_records_experiment_git_sha_separately_from_the_teacher() {
        let dir = tempfile::tempdir().expect("temp cache");
        let dump_dir = dir.path().join("dump");
        std::fs::create_dir(&dump_dir).expect("create dump");
        let args = Args {
            dump: dump_dir.clone(),
            out: dir.path().join("cache"),
            bitrates: vec![32_000],
            jsonl: None,
            label: None,
            mix_frames: None,
            git_sha: Some("experiment123".into()),
        };
        let pcm: Vec<f32> = (0..882 * 12 * 2)
            .map(|i| (i as f32 * 0.05).sin() * 0.1)
            .collect();
        let bytes: Vec<u8> = pcm.iter().flat_map(|sample| sample.to_le_bytes()).collect();
        write_pcm_dump(&dump_dir, &bytes);
        // The dump producer and the experiment are different revisions.
        let manifest_path = dump_dir.join("manifest.json");
        let mut manifest: serde_json::Value =
            serde_json::from_slice(&std::fs::read(&manifest_path).expect("read manifest"))
                .expect("parse manifest");
        manifest["git_sha"] = "teacher456".into();
        std::fs::write(
            &manifest_path,
            serde_json::to_vec(&manifest).expect("serialize manifest"),
        )
        .expect("write manifest");
        let dump = read_dump(&dump_dir, None).expect("valid fixture");
        let row = run_bitrate(32_000, &dump, &args).expect("Opus control row");
        assert_eq!(row["experiment_git_sha"], "experiment123");
        assert_eq!(row["teacher_git_sha"], "teacher456");
        assert_ne!(row["experiment_git_sha"], row["teacher_git_sha"]);
    }
}
