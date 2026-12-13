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
//! It also writes `mix.f32` (the input mix at 44.1 kHz) and `rate` (`44100`), the
//! alignment contract later benchmarks read.
//! `--scnet-overlap <percent>` (SCNet only) separates at that segment overlap
//! instead of the default 75 %; the model resolves from `--models-root`.
//! `--jsonl <path>` appends one benchmark record per run (`--experiment`,
//! `--label`, `--device`, `--threads`, `--git-sha` fill its metadata).
//! `--live [--preload]` measures the live producer (time-to-first-window and
//! sustained throughput) instead of the offline split.
//! Force an execution provider with `MIXAR_STEMS_ORT_EP=cpu|webgpu`.

use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use analyzer_stems::{
    append_jsonl, cached_model, detect_git_sha, latency_stats, peak_rss_mib,
    resample_interleaved_stereo, resolve_model, separate_interleaved, separate_scnet_interleaved,
    sha256_file_hex, split_interleaved_stereo, start_live_separator, BenchRecord, ScnetConfig,
    StemSplitRequest, DEFAULT_MODEL, SCNET_MODEL, STEM_SAMPLE_RATE,
};
use anyhow::{anyhow, bail, Context, Result};
use audio_core::{LiveStemRing, LoadedAudio, DEFAULT_LIVE_STEM_CAPACITY};
use sha2::{Digest, Sha256};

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
    let (mut pcm, sample_rate) = read_wav(&args.audio)?;
    let frames = ((args.seconds * f64::from(sample_rate)) as usize).min(pcm.len() / 2);
    pcm.truncate(frames * 2);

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
        return run_live(&args, pcm, sample_rate);
    }
    if args.scnet_overlap.is_some() && args.model != SCNET_MODEL {
        bail!("--scnet-overlap requires --model {SCNET_MODEL}");
    }
    if args.scnet_overlap.is_some() && args.weights.is_some() {
        bail!("--scnet-overlap and --weights are mutually exclusive");
    }

    let pcm = pcm.as_slice();
    let mut result = None;
    let mut identity = None;
    let git_sha = args.git_sha.clone().or_else(detect_git_sha);
    let overlap = match args.scnet_overlap {
        Some(percent) => Some((
            resolve_model(&args.models_root, &args.model, None)?,
            ScnetConfig::from_overlap_percent(percent)?,
        )),
        None => None,
    };
    for run in 0..args.repeat.max(1) {
        let starts = std::sync::Mutex::new(Vec::new());
        let started = Instant::now();
        let (stems, backend) = if let Some((handle, config)) = &overlap {
            let (stems, ep) = separate_scnet_interleaved(
                &handle.local_path,
                pcm,
                sample_rate,
                *config,
                Some(&|done, _total| {
                    if done > 0 {
                        starts.lock().expect("chunk times").push(Instant::now());
                    }
                }),
            )?;
            (stems, format!("bench/{ep}"))
        } else {
            match &args.weights {
                Some(weights) => {
                    let (stems, ep) = separate_interleaved(
                        weights,
                        pcm,
                        sample_rate,
                        Some(&|done, _total| {
                            if done > 0 {
                                starts.lock().expect("chunk times").push(Instant::now());
                            }
                        }),
                    )?;
                    (stems, format!("bench/{ep}"))
                }
                None => {
                    let split = split_interleaved_stereo(StemSplitRequest {
                        interleaved_stereo: pcm,
                        sample_rate,
                        models_root: &args.models_root,
                        model_name: &args.model,
                        on_window_progress: Some(Box::new(|done, _total| {
                            if done > 0 {
                                starts.lock().expect("chunk times").push(Instant::now());
                            }
                        })),
                    })?;
                    (split.stems, split.backend)
                }
            }
        };
        let elapsed = started.elapsed();
        let mut starts = starts.into_inner().expect("chunk times");
        starts.sort_unstable();
        let audio_seconds = frames as f64 / f64::from(sample_rate);
        let wall_seconds = elapsed.as_secs_f64();
        let speed = audio_seconds / wall_seconds;
        println!(
            "run={run} backend={backend} chunks={} total_ms={} audio_s={audio_seconds:.2} realtime_x={speed:.3}",
            starts.len(),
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

        let storage_bytes = match &args.dump {
            Some(dir) => Some(dump_outputs(dir, &stems, pcm, sample_rate)?),
            None => None,
        };
        if let Some(jsonl) = &args.jsonl {
            // A cold-cache model is only available after separation has resolved it.
            let (model, model_sha256) = identity.get_or_insert_with(|| model_identity(&args));
            let mut record = BenchRecord::new(&args.experiment, &args.label);
            record.git_sha = git_sha.clone();
            record.model = model.clone();
            record.model_sha256 = model_sha256.clone();
            record.device = args.device.clone();
            record.ep = backend.rsplit_once('/').map(|(_, ep)| ep.to_string());
            record.threads = args.threads;
            record.overlap_percent = args.scnet_overlap;
            record.audio_seconds = audio_seconds;
            record.wall_seconds = wall_seconds;
            record.speed = speed;
            record.rtf = wall_seconds / audio_seconds;
            record.chunk_ms = chunk_ms;
            record.peak_rss_mib = peak_rss_mib();
            record.storage_bytes = storage_bytes;
            record.notes = Some("offline".into());
            append_jsonl(jsonl, &record).with_context(|| format!("append {}", jsonl.display()))?;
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

/// Model name and artifact hash for the record, resolved without downloading.
fn model_identity(args: &Args) -> (Option<String>, Option<String>) {
    if let Some(weights) = &args.weights {
        let name = weights
            .file_name()
            .and_then(|name| name.to_str())
            .map(str::to_string);
        return (name, sha256_file_hex(weights).ok());
    }
    match cached_model(&args.models_root, &args.model) {
        Ok(Some(handle)) => {
            let sha256 = handle
                .manifest
                .resolve_primary_artifact()
                .ok()
                .map(|artifact| artifact.sha256.clone());
            (Some(handle.manifest.name), sha256)
        }
        _ => (None, None),
    }
}

/// Write the dump directory and return the number of bytes persisted.
fn dump_outputs(dir: &Path, stems: &[Vec<f32>; 4], pcm: &[f32], sample_rate: u32) -> Result<u64> {
    std::fs::create_dir_all(dir).with_context(|| format!("create {}", dir.display()))?;
    let mut bytes = 0u64;
    let mut manifest = String::new();
    for (i, stem) in stems.iter().enumerate() {
        let data = bytemuck_f32(stem);
        let path = dir.join(format!("stem{i}.f32"));
        std::fs::write(&path, &data).with_context(|| format!("write {}", path.display()))?;
        bytes += data.len() as u64;
        let mut hasher = Sha256::new();
        hasher.update(&data);
        manifest.push_str(&format!("stem{i} {:x}\n", hasher.finalize()));
        println!("dump={}", path.display());
    }
    std::fs::write(dir.join("sha256"), &manifest)?;
    bytes += manifest.len() as u64;

    let mix = resample_interleaved_stereo(pcm, sample_rate, STEM_SAMPLE_RATE)
        .context("resample dump mix")?;
    let mix_data = bytemuck_f32(&mix);
    let mix_path = dir.join("mix.f32");
    std::fs::write(&mix_path, &mix_data)
        .with_context(|| format!("write {}", mix_path.display()))?;
    bytes += mix_data.len() as u64;
    let rate = STEM_SAMPLE_RATE.to_string();
    std::fs::write(dir.join("rate"), &rate)?;
    bytes += rate.len() as u64;
    println!(
        "dump={} samples={} rate={}",
        mix_path.display(),
        mix.len(),
        rate
    );
    Ok(bytes)
}

/// Measure the live producer: time-to-first-window and sustained throughput.
fn run_live(args: &Args, pcm: Vec<f32>, sample_rate: u32) -> Result<()> {
    let handle = resolve_model(&args.models_root, &args.model, None)?;
    let ring = std::sync::Arc::new(LiveStemRing::new(
        STEM_SAMPLE_RATE,
        DEFAULT_LIVE_STEM_CAPACITY,
    ));
    if args.preload {
        let preload_started = Instant::now();
        let ep = analyzer_stems::preload_session(&handle.local_path)?;
        println!(
            "preload ep={ep} ms={}",
            preload_started.elapsed().as_millis()
        );
    }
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
    let chunk_ms = latency_stats(&gaps_ms);
    if let Some(stats) = chunk_ms {
        println!(
            "live window_ms count={} min={:.1} p50={:.1} p95={:.1} max={:.1}",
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
        let mut record = BenchRecord::new(&args.experiment, &args.label);
        record.git_sha = args.git_sha.clone().or_else(detect_git_sha);
        record.model = Some(handle.manifest.name.clone());
        record.model_sha256 = handle
            .manifest
            .resolve_primary_artifact()
            .ok()
            .map(|artifact| artifact.sha256.clone());
        record.ep = analyzer_stems::preload_session(&handle.local_path)
            .ok()
            .map(str::to_string);
        record.device = args.device.clone();
        record.threads = args.threads;
        record.audio_seconds = audio_seconds;
        record.wall_seconds = total.as_secs_f64();
        record.speed = audio_seconds / total.as_secs_f64();
        record.rtf = total.as_secs_f64() / audio_seconds;
        record.chunk_ms = chunk_ms;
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
fn read_wav(path: &Path) -> Result<(Vec<f32>, u32)> {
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

    Ok((pcm, sample_rate))
}
