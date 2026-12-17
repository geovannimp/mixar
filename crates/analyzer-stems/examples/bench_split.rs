//! Offline stem-split benchmark: real WAV in, x-realtime and output hashes out.
//!
//! ```text
//! cargo run --release -p analyzer-stems --manifest-path crates/Cargo.toml \
//!   --example bench_split -- \
//!   --audio samples/Z8phyR*.wav --seconds 60 --dump /tmp/stems-baseline
//! ```
//!
//! `--dump` writes the four interleaved stereo stems as raw `f32` little-endian
//! plus a `sha256` file, so two builds can be compared for byte-identical output.
//! It also writes `mix.f32` (the input mix at 44.1 kHz) and `rate` (`44100`).
//! `manifest.json` is published last and binds those files to the teacher run.
//! `--scnet-overlap <percent>` (SCNet only) separates at that segment overlap
//! instead of the default 75 %; the model resolves from `--models-root`.
//! `--jsonl <path>` appends one benchmark record per run (`--experiment`,
//! `--label`, `--device`, `--threads`, `--git-sha` fill its metadata).
//! Only `--git-sha` or `MIXAR_GIT_SHA` pins the commit; otherwise `git_sha` is null.
//! Every row also carries `source_sha256`, the SHA-256 of `--audio`.
//! `--live [--preload]` measures the live producer (time-to-first-window and
//! sustained throughput) instead of the offline split.
//! Force an execution provider with `MIXAR_STEMS_ORT_EP=cpu|webgpu`.

use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use analyzer_stems::{
    append_jsonl, detect_git_sha, latency_stats, peak_rss_mib, preload_session,
    resample_interleaved_stereo, resolve_model, separate_interleaved, separate_scnet_interleaved,
    separate_with_model, set_ort_intra_threads, sha256_file_hex, start_live_separator, BenchRecord,
    ScnetConfig, DEFAULT_MODEL, SCNET_MODEL, STEM_SAMPLE_RATE,
};
use anyhow::{anyhow, bail, Context, Result};
use audio_core::{LiveStemRing, LoadedAudio, DEFAULT_LIVE_STEM_CAPACITY};
use sha2::{Digest, Sha256};

#[path = "support/dump_manifest.rs"]
mod dump_manifest;
use dump_manifest::{
    dump_stem_file, DumpManifest, DUMP_MANIFEST_FILE, DUMP_MIX_FILE, DUMP_RATE_FILE, DUMP_SCHEMA,
};

struct Args {
    audio: PathBuf,
    seconds: f64,
    models_root: PathBuf,
    model: String,
    dump: Option<PathBuf>,
    weights: Option<PathBuf>,
    repeat: usize,
    live: bool,
    preload: bool,
    jsonl: Option<PathBuf>,
    scnet_overlap: Option<u8>,
    experiment: String,
    label: String,
    device: Option<String>,
    threads: Option<u32>,
    git_sha: Option<String>,
}

fn parse_args() -> Result<Args> {
    let mut audio = None;
    let mut seconds = 60.0;
    let mut models_root = std::env::var_os("HOME")
        .map(|home| Path::new(&home).join(".local/share/top.mixar.app/models"))
        .unwrap_or_else(|| PathBuf::from("models"));
    let mut model = DEFAULT_MODEL.to_string();
    let mut dump = None;
    let mut weights = None;
    let mut repeat = 1usize;
    let mut live = false;
    let mut preload = false;
    let mut jsonl = None;
    let mut scnet_overlap = None;
    let mut experiment = "E01".to_string();
    let mut label = String::new();
    let mut device = None;
    let mut threads = None;
    let mut git_sha = None;

    let mut it = std::env::args().skip(1);
    while let Some(arg) = it.next() {
        let mut value = || it.next().ok_or_else(|| anyhow!("{arg} needs a value"));
        match arg.as_str() {
            "--audio" => audio = Some(PathBuf::from(value()?)),
            "--seconds" => seconds = value()?.parse().context("--seconds")?,
            "--models-root" => models_root = PathBuf::from(value()?),
            "--model" => model = value()?,
            "--dump" => dump = Some(PathBuf::from(value()?)),
            "--weights" => weights = Some(PathBuf::from(value()?)),
            "--repeat" => repeat = value()?.parse().context("--repeat")?,
            "--live" => live = true,
            "--preload" => preload = true,
            "--jsonl" => jsonl = Some(PathBuf::from(value()?)),
            "--scnet-overlap" => scnet_overlap = Some(value()?.parse().context("--scnet-overlap")?),
            "--experiment" => experiment = value()?,
            "--label" => label = value()?,
            "--device" => device = Some(value()?),
            "--threads" => threads = Some(value()?.parse().context("--threads")?),
            "--git-sha" => git_sha = Some(value()?),
            other => bail!("unknown argument '{other}'"),
        }
    }

    Ok(Args {
        audio: audio.ok_or_else(|| anyhow!("--audio <path.wav> is required"))?,
        seconds,
        models_root,
        model,
        dump,
        weights,
        repeat,
        live,
        preload,
        jsonl,
        scnet_overlap,
        experiment,
        label,
        device,
        threads,
        git_sha,
    })
}

fn main() -> Result<()> {
    let args = parse_args()?;
    // Configure the ORT thread pool and the OpenMP limit before either benchmark
    // path creates a session. The setter validates the count first.
    set_ort_intra_threads(args.threads.map(|count| count as usize))?;
    if let Some(threads) = args.threads {
        // SAFETY: Startup is still single-threaded; no ORT session or live worker has started.
        unsafe { std::env::set_var("OMP_NUM_THREADS", threads.to_string()) };
    }
    let (mut pcm, sample_rate, source_sha256) =
        read_wav(&args.audio, args.dump.is_some() || args.jsonl.is_some())?;
    let frames = ((args.seconds * f64::from(sample_rate)) as usize).min(pcm.len() / 2);
    pcm.truncate(frames * 2);
    if frames == 0 {
        bail!(
            "--seconds {} yields 0 frames at {} Hz; refusing to benchmark an empty run",
            args.seconds,
            sample_rate
        );
    }

    println!(
        "audio={} duration_s={:.2} rate={} frames={} ep={:?}",
        args.audio.display(),
        frames as f64 / f64::from(sample_rate),
        sample_rate,
        frames,
        std::env::var("MIXAR_STEMS_ORT_EP").ok()
    );

    if args.live {
        if args.scnet_overlap.is_some() {
            bail!("--scnet-overlap applies to the offline split only");
        }
        return run_live(&args, pcm, sample_rate, source_sha256);
    }
    if args.scnet_overlap.is_some() && args.model != SCNET_MODEL {
        bail!("--scnet-overlap requires --model {SCNET_MODEL}");
    }
    if args.scnet_overlap.is_some() && args.weights.is_some() {
        bail!("--scnet-overlap and --weights are mutually exclusive");
    }

    let pcm = pcm.as_slice();
    let mut result = None;
    let overlap = args
        .scnet_overlap
        .map(ScnetConfig::from_overlap_percent)
        .transpose()?;
    let (handle, model_load_ms) = if args.weights.is_none() {
        let started = Instant::now();
        let handle = resolve_model(&args.models_root, &args.model, None)?;
        let load_ms = started.elapsed().as_secs_f64() * 1000.0;
        if handle.manifest.sample_rate != STEM_SAMPLE_RATE {
            bail!(
                "stem model sample rate must be {STEM_SAMPLE_RATE} (got {})",
                handle.manifest.sample_rate
            );
        }
        (Some(handle), Some(load_ms))
    } else {
        (None, None)
    };
    // Every offline row must be warm: create and probe the ORT session once,
    // before the timing loop, from either the resolved handle or explicit
    // `--weights`. Row 0 reports that cold-start cost in `model_load_ms`
    // (added to the model resolve time when there is a handle); later rows
    // are null.
    let model_artifact = handle
        .as_ref()
        .map(|handle| handle.local_path.as_path())
        .or(args.weights.as_deref());
    let session_load_ms = if let Some(path) = model_artifact {
        let started = Instant::now();
        preload_session(path)?;
        Some(started.elapsed().as_secs_f64() * 1000.0)
    } else {
        None
    };
    let model_load_ms = session_load_ms.map(|session_ms| model_load_ms.unwrap_or(0.0) + session_ms);
    let mut record = if args.dump.is_some() || args.jsonl.is_some() {
        let mut record = new_record(&args, source_sha256.as_deref());
        if let Some(handle) = &handle {
            record.model = Some(handle.manifest.name.clone());
            record.model_sha256 = Some(handle.manifest.resolve_primary_artifact()?.sha256.clone());
            if handle.manifest.name == SCNET_MODEL {
                record.overlap_percent = Some(args.scnet_overlap.unwrap_or(75));
            }
        } else if let Some(weights) = &args.weights {
            record.model = weights
                .file_name()
                .map(|name| name.to_string_lossy().into_owned());
            let sha =
                sha256_file_hex(weights).with_context(|| format!("hash {}", weights.display()))?;
            record.model_sha256 = Some(sha);
        }
        record.model_load_ms = None;
        record.device = args.device.clone();
        record.threads = args.threads;
        record.notes = Some("offline".into());
        Some(record)
    } else {
        None
    };
    for run in 0..args.repeat.max(1) {
        let starts = std::cell::RefCell::new(Vec::new());
        let on_progress = |_, _| starts.borrow_mut().push(Instant::now());
        let progress = Some(&on_progress as &dyn Fn(usize, usize));
        let started = Instant::now();
        let (stems, ep) = match (&handle, overlap) {
            (Some(handle), Some(config)) => {
                separate_scnet_interleaved(&handle.local_path, pcm, sample_rate, config, progress)?
            }
            (Some(handle), None) => separate_with_model(
                &handle.manifest.name,
                &handle.local_path,
                pcm,
                sample_rate,
                None,
                progress,
            )?,
            (None, _) => separate_interleaved(
                args.weights.as_deref().expect("explicit weights"),
                pcm,
                sample_rate,
                progress,
            )?,
        };
        // A sub-model-window input can resample to zero frames: report the
        // measurement failure instead of writing empty stems and a row.
        if stems.iter().any(|stem| stem.is_empty()) {
            bail!(
                "separation returned an empty stem for {frames} source frames at {sample_rate} Hz; \
                 the input may resample to zero model-rate frames"
            );
        }
        let elapsed = started.elapsed();
        let starts = starts.into_inner();
        let backend = handle
            .as_ref()
            .map_or("bench", |handle| handle.manifest.name.as_str());
        let audio_seconds = frames as f64 / f64::from(sample_rate);
        let wall_seconds = elapsed.as_secs_f64();
        let speed = audio_seconds / wall_seconds;
        println!(
            "run={run} backend={backend}/{ep} chunks={} total_ms={} audio_s={audio_seconds:.2} realtime_x={speed:.3}",
            starts.len().saturating_sub(1),
            elapsed.as_millis(),
        );
        let gaps_ms: Vec<f64> = starts
            .windows(2)
            .map(|pair| pair[1].duration_since(pair[0]).as_secs_f64() * 1000.0)
            .collect();
        let chunk_ms = latency_stats(&gaps_ms);
        if let Some(stats) = chunk_ms {
            println!(
                "chunk_ms count={} min={:.1} p50={:.1} p95={:.1} p99={:.1} max={:.1}",
                stats.count,
                gaps_ms.iter().fold(f64::INFINITY, |m, v| m.min(*v)),
                stats.p50_ms,
                stats.p95_ms,
                stats.p99_ms,
                stats.max_ms
            );
        }

        if let Some(record) = &mut record {
            record.ep = Some(ep.to_string());
            if let Some(dir) = &args.dump {
                record.storage_bytes = Some(dump_outputs(
                    dir,
                    &stems,
                    pcm,
                    sample_rate,
                    &args.audio,
                    source_sha256.as_deref().expect("source WAV hash for dump"),
                    record,
                )?);
            }
            if let Some(jsonl) = &args.jsonl {
                // Cold start (model resolve, ORT session creation and probe)
                // is reported only on row 0; every row is timed warm.
                record.model_load_ms = if run == 0 { model_load_ms } else { None };
                record.audio_seconds = audio_seconds;
                record.wall_seconds = wall_seconds;
                record.speed = speed;
                record.rtf = wall_seconds / audio_seconds;
                record.chunk_ms = chunk_ms;
                record.peak_rss_mib = peak_rss_mib();
                append_jsonl(jsonl, record)
                    .with_context(|| format!("append {}", jsonl.display()))?;
            }
        }
        result = Some(stems);
    }
    let result = result.expect("at least one run");

    for (i, stem) in result.iter().enumerate() {
        let mut hasher = Sha256::new();
        hasher.update(bytemuck_f32(stem));
        println!(
            "stem[{}] samples={} peak={:.4} sha256={:x}",
            i,
            stem.len(),
            stem.iter().fold(0.0f32, |m, s| m.max(s.abs())),
            hasher.finalize()
        );
    }

    Ok(())
}

/// Write the dump directory and return the number of bytes persisted.
fn dump_outputs(
    dir: &Path,
    stems: &[Vec<f32>; 4],
    pcm: &[f32],
    sample_rate: u32,
    source_audio: &Path,
    source_sha256: &str,
    record: &BenchRecord,
) -> Result<u64> {
    let resampled;
    let mix = if sample_rate == STEM_SAMPLE_RATE {
        pcm
    } else {
        resampled = resample_interleaved_stereo(pcm, sample_rate, STEM_SAMPLE_RATE)
            .context("resample dump mix")?;
        &resampled
    };
    if mix.is_empty() || stems.iter().any(|stem| stem.len() != mix.len()) {
        bail!("dump mix and stems must contain the same nonzero number of frames");
    }
    std::fs::create_dir_all(dir).with_context(|| format!("create {}", dir.display()))?;
    let mut bytes = 0u64;
    let mut stem_list = String::new();
    let mut stems_sha256 = std::array::from_fn(|_| String::new());
    for (i, (stem, hash)) in stems.iter().zip(&mut stems_sha256).enumerate() {
        let data = bytemuck_f32(stem);
        let path = dir.join(dump_stem_file(i));
        std::fs::write(&path, &data).with_context(|| format!("write {}", path.display()))?;
        bytes += data.len() as u64;
        *hash = hex::encode(Sha256::digest(&data));
        stem_list.push_str(&format!("stem{i} {hash}\n"));
        println!("dump={}", path.display());
    }
    std::fs::write(dir.join("sha256"), &stem_list)?;
    bytes += stem_list.len() as u64;

    let mix_data = bytemuck_f32(mix);
    let mix_path = dir.join(DUMP_MIX_FILE);
    std::fs::write(&mix_path, &mix_data)
        .with_context(|| format!("write {}", mix_path.display()))?;
    bytes += mix_data.len() as u64;
    let rate = STEM_SAMPLE_RATE.to_string();
    std::fs::write(dir.join(DUMP_RATE_FILE), &rate)?;
    bytes += rate.len() as u64;
    println!(
        "dump={} samples={} rate={}",
        mix_path.display(),
        mix.len(),
        rate
    );
    let frames = mix.len() / 2;
    let manifest = DumpManifest {
        schema: DUMP_SCHEMA,
        git_sha: record.git_sha.clone(),
        source_audio: source_audio.display().to_string(),
        source_sha256: source_sha256.to_string(),
        seconds: frames as f64 / f64::from(STEM_SAMPLE_RATE),
        model: record.model.clone(),
        model_sha256: record.model_sha256.clone(),
        ep: record.ep.clone(),
        overlap_percent: record.overlap_percent,
        sample_rate: STEM_SAMPLE_RATE,
        frames,
        rate_file: rate,
        mix_sha256: hex::encode(Sha256::digest(&mix_data)),
        stems_sha256,
    };
    // Commit the manifest only after all files it describes are in place.
    let data = serde_json::to_vec(&manifest)?;
    let path = dir.join(DUMP_MANIFEST_FILE);
    let tmp = path.with_extension("json.tmp");
    std::fs::write(&tmp, &data).with_context(|| format!("write {}", tmp.display()))?;
    std::fs::rename(&tmp, &path).with_context(|| format!("publish {}", path.display()))?;
    bytes += data.len() as u64;
    Ok(bytes)
}

/// Start a benchmark record with the provenance every offline/live run shares:
/// the experiment revision and the already-computed input WAV digest.
fn new_record(args: &Args, source_sha256: Option<&str>) -> BenchRecord {
    let mut record = BenchRecord::new(&args.experiment, &args.label);
    record.git_sha = args.git_sha.clone().or_else(detect_git_sha);
    record.source_sha256 = source_sha256.map(str::to_string);
    record
}

/// Measure the live producer: time-to-first-window and sustained throughput.
fn run_live(
    args: &Args,
    pcm: Vec<f32>,
    sample_rate: u32,
    source_sha256: Option<String>,
) -> Result<()> {
    let handle = resolve_model(&args.models_root, &args.model, None)?;
    let ring = std::sync::Arc::new(LiveStemRing::new(
        STEM_SAMPLE_RATE,
        DEFAULT_LIVE_STEM_CAPACITY,
    ));
    let preload = if args.preload {
        let preload_started = Instant::now();
        let ep = analyzer_stems::preload_session(&handle.local_path)?;
        let elapsed = preload_started.elapsed();
        println!("preload ep={ep} ms={}", elapsed.as_millis());
        Some((ep, elapsed))
    } else {
        None
    };
    let started = Instant::now();
    // A 48 kHz input publishes fewer frames at 44.1 kHz. Resample once for both
    // the completion target and the producer, keeping the work in the timing.
    let samples = if sample_rate == STEM_SAMPLE_RATE {
        pcm
    } else {
        resample_interleaved_stereo(&pcm, sample_rate, STEM_SAMPLE_RATE)
            .context("resample live benchmark audio")?
    };
    let model_frames = (samples.len() / 2) as u64;
    let audio = std::sync::Arc::new(LoadedAudio {
        samples,
        sample_rate: STEM_SAMPLE_RATE,
        channels: 2,
        source_id: "bench".into(),
    });
    let separator = start_live_separator(
        handle.local_path.clone(),
        audio,
        std::sync::Arc::clone(&ring),
    )?;
    ring.set_playhead(0);

    let mut first_window = None;
    let mut last_end = 0u64;
    let mut window_times = Vec::new();
    let final_end = loop {
        if let Some((start, end)) = ring.coverage() {
            if first_window.is_none() && end > start {
                first_window = Some(started.elapsed());
            }
            if end > last_end {
                last_end = end;
                window_times.push(started.elapsed());
                if end >= model_frames {
                    break end;
                }
                // Let the producer keep going at full speed.
                ring.set_playhead(end.saturating_sub(1));
            }
        }
        if started.elapsed() > Duration::from_secs(1800) {
            anyhow::bail!("live producer timed out");
        }
        if ring.is_closed() {
            anyhow::bail!("live producer closed early");
        }
        std::thread::sleep(Duration::from_millis(5));
    };
    let total = started.elapsed();
    separator.join();

    let audio_seconds = model_frames as f64 / f64::from(STEM_SAMPLE_RATE);
    let gaps_ms: Vec<f64> = window_times
        .windows(2)
        .map(|pair| pair[1].saturating_sub(pair[0]).as_secs_f64() * 1000.0)
        .collect();
    // Publications are sampled by 5 ms coverage polls, so several chunks can
    // collapse into one observation and a gap is a poll interval, not a chunk
    // latency.
    let coverage_poll_ms = latency_stats(&gaps_ms);
    if let Some(stats) = coverage_poll_ms {
        println!(
            "live coverage_poll_ms count={} min={:.1} p50={:.1} p95={:.1} max={:.1}",
            stats.count,
            gaps_ms.iter().fold(f64::INFINITY, |m, v| m.min(*v)),
            stats.p50_ms,
            stats.p95_ms,
            stats.max_ms
        );
    }
    println!(
        "live first_window_ms={} total_ms={} audio_s={audio_seconds:.2} realtime_x={:.3} model_end_frames={final_end}",
        first_window.unwrap_or_default().as_millis(),
        total.as_millis(),
        audio_seconds / total.as_secs_f64()
    );
    if let Some(jsonl) = &args.jsonl {
        let mut record = new_record(args, source_sha256.as_deref());
        record.model = Some(handle.manifest.name.clone());
        record.model_sha256 = handle
            .manifest
            .resolve_primary_artifact()
            .ok()
            .map(|artifact| artifact.sha256.clone());
        record.ep = preload
            .map(|(ep, _)| ep)
            .or_else(|| analyzer_stems::preload_session(&handle.local_path).ok())
            .map(str::to_string);
        record.device = args.device.clone();
        record.threads = args.threads;
        record.audio_seconds = audio_seconds;
        record.wall_seconds = total.as_secs_f64();
        record.speed = audio_seconds / total.as_secs_f64();
        record.rtf = total.as_secs_f64() / audio_seconds;
        record.chunk_ms = None;
        record.coverage_poll_ms = coverage_poll_ms;
        record.preload = args.preload;
        record.preload_ms = preload.map(|(_, elapsed)| elapsed.as_secs_f64() * 1000.0);
        record.first_ready_ms = first_window.map(|elapsed| elapsed.as_secs_f64() * 1000.0);
        record.peak_rss_mib = peak_rss_mib();
        record.notes = Some("live".into());
        append_jsonl(jsonl, &record).with_context(|| format!("append {}", jsonl.display()))?;
    }
    Ok(())
}

fn bytemuck_f32(samples: &[f32]) -> Vec<u8> {
    samples.iter().flat_map(|s| s.to_le_bytes()).collect()
}

/// Minimal RIFF/WAVE reader: PCM 16/24/32-bit and IEEE float32, any channel count.
fn read_wav(path: &Path, hash_source: bool) -> Result<(Vec<f32>, u32, Option<String>)> {
    let bytes = std::fs::read(path).with_context(|| format!("read {}", path.display()))?;
    if bytes.len() < 12 || &bytes[..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        bail!("{} is not a RIFF/WAVE file", path.display());
    }

    let mut pos = 12;
    let mut format = None;
    let mut channels = 0usize;
    let mut sample_rate = 0u32;
    let mut bits = 0u16;
    let mut data = None;

    while pos + 8 <= bytes.len() {
        let id = &bytes[pos..pos + 4];
        let len = u32::from_le_bytes(bytes[pos + 4..pos + 8].try_into()?) as usize;
        let body = pos + 8;
        let end = (body + len).min(bytes.len());
        match id {
            b"fmt " => {
                if end - body < 16 {
                    bail!("short fmt chunk");
                }
                format = Some(u16::from_le_bytes(bytes[body..body + 2].try_into()?));
                channels = u16::from_le_bytes(bytes[body + 2..body + 4].try_into()?) as usize;
                sample_rate = u32::from_le_bytes(bytes[body + 4..body + 8].try_into()?);
                bits = u16::from_le_bytes(bytes[body + 14..body + 16].try_into()?);
            }
            b"data" => data = Some(&bytes[body..end]),
            _ => {}
        }
        pos = body + len + (len & 1);
    }

    let data = data.ok_or_else(|| anyhow!("no data chunk"))?;
    let channels = channels.max(1);
    let width = usize::from(bits / 8);
    if width == 0 || data.len() < width {
        bail!("unsupported WAV bit depth {bits}");
    }

    let frames = data.len() / (width * channels);
    let mut pcm = Vec::with_capacity(frames * 2);
    let mut frame_buf = vec![0.0f32; channels];
    for frame in 0..frames {
        for (ch, slot) in frame_buf.iter_mut().enumerate() {
            let offset = (frame * channels + ch) * width;
            *slot = match (format, width) {
                (Some(3), 4) => f32::from_le_bytes(data[offset..offset + 4].try_into()?),
                (Some(3), 8) => f64::from_le_bytes(data[offset..offset + 8].try_into()?) as f32,
                (_, 2) => {
                    f32::from(i16::from_le_bytes(data[offset..offset + 2].try_into()?)) / 32768.0
                }
                (_, 3) => {
                    let b = &data[offset..offset + 3];
                    let v = i32::from_le_bytes([
                        b[0],
                        b[1],
                        b[2],
                        if b[2] & 0x80 != 0 { 0xff } else { 0 },
                    ]);
                    v as f32 / 8_388_608.0
                }
                (_, 4) => {
                    i32::from_le_bytes(data[offset..offset + 4].try_into()?) as f32
                        / 2_147_483_648.0
                }
                _ => bail!("unsupported WAV sample width {width}"),
            };
        }
        // Interleaved stereo: mono duplicates, >2 channels take the first two.
        pcm.push(frame_buf[0]);
        pcm.push(if channels > 1 {
            frame_buf[1]
        } else {
            frame_buf[0]
        });
    }

    let sha = hash_source.then(|| hex::encode(Sha256::digest(&bytes)));
    Ok((pcm, sample_rate, sha))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn args_for(audio: PathBuf) -> Args {
        Args {
            audio,
            seconds: 1.0,
            models_root: PathBuf::from("models"),
            model: DEFAULT_MODEL.to_string(),
            dump: None,
            weights: None,
            repeat: 1,
            live: false,
            preload: false,
            jsonl: Some(PathBuf::from("runs.jsonl")),
            scnet_overlap: None,
            experiment: "E01".into(),
            label: "jsonl-only".into(),
            device: None,
            threads: None,
            git_sha: None,
        }
    }

    #[test]
    fn offline_records_carry_the_input_wav_digest() {
        let dir = tempfile::tempdir().expect("tmp");
        let wav = dir.path().join("fixture.wav");
        // One stereo PCM16 frame in a valid RIFF container.
        let bytes = b"RIFF\x28\x00\x00\x00WAVE\
                      fmt \x10\x00\x00\x00\x01\x00\x02\x00\
                      \x44\xac\x00\x00\x10\xb1\x02\x00\x04\x00\x10\x00\
                      data\x04\x00\x00\x00\x00\x40\x00\xc0";
        std::fs::write(&wav, bytes).expect("write wav");
        let expected = sha256_file_hex(&wav).expect("hash file bytes");
        let (_, _, digest) = read_wav(&wav, true).expect("read and hash wav");
        assert_eq!(digest.as_deref(), Some(expected.as_str()));
        let record = new_record(&args_for(wav), digest.as_deref());
        assert_eq!(record.source_sha256.as_deref(), Some(expected.as_str()));
    }

    #[test]
    fn record_digest_is_null_when_the_wav_was_not_hashed() {
        let record = new_record(&args_for(PathBuf::from("missing.wav")), None);
        assert_eq!(record.source_sha256, None);
    }
}
