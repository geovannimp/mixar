//! Realtime Stems capability probe.
//!
//! Runs the StemgenRT graph on the CPU execution provider and reports how much
//! real time one 128-frame hop costs. The live producer is untouched: this only
//! loads a private session and measures forward passes, so it can run while the
//! engine is playing (never on the audio callback).
//!
//! The numbers feed the settings gate: live stems stay CPU-only, and a machine
//! is only offered the feature when this probe reaches realtime with margin.

use std::fs::OpenOptions;
use std::io::{Read, Write};
use std::path::Path;
use std::time::Duration;

use anyhow::Result;
use serde::{Deserialize, Deserializer, Serialize};
use sha2::{Digest, Sha256};

use crate::stemgen;

/// Nearest-rank latency summary of a set of per-chunk timings.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct LatencyStats {
    /// Number of samples the percentiles were computed from.
    pub count: usize,
    /// Median.
    pub p50_ms: f64,
    /// 95th percentile.
    pub p95_ms: f64,
    /// 99th percentile.
    pub p99_ms: f64,
    /// Largest sample.
    pub max_ms: f64,
}

/// Percentile by nearest rank: index `ceil(p/100 * n) - 1`, clamped.
fn nearest_rank(sorted: &[f64], p: usize) -> f64 {
    let index = (p * sorted.len()).div_ceil(100).saturating_sub(1);
    sorted[index.min(sorted.len() - 1)]
}

/// Summarize `samples_ms` by nearest rank; `None` when there are no samples.
pub fn latency_stats(samples_ms: &[f64]) -> Option<LatencyStats> {
    if samples_ms.is_empty() {
        return None;
    }
    let mut sorted = samples_ms.to_vec();
    sorted.sort_by(f64::total_cmp);
    Some(LatencyStats {
        count: sorted.len(),
        p50_ms: nearest_rank(&sorted, 50),
        p95_ms: nearest_rank(&sorted, 95),
        p99_ms: nearest_rank(&sorted, 99),
        max_ms: sorted[sorted.len() - 1],
    })
}

/// Parse the `VmHWM:` line of `/proc/self/status` (peak resident set) into KiB.
pub fn parse_vm_hwm_kib(proc_status: &str) -> Option<u64> {
    proc_status.lines().find_map(|line| {
        let value = line.strip_prefix("VmHWM:")?;
        value.split_whitespace().next()?.parse().ok()
    })
}

/// Peak resident set of this process in MiB, on Linux only.
pub fn peak_rss_mib() -> Option<f64> {
    if !cfg!(target_os = "linux") {
        return None;
    }
    let status = std::fs::read_to_string("/proc/self/status").ok()?;
    let kib = parse_vm_hwm_kib(&status)?;
    Some(kib as f64 / 1024.0)
}

/// Explicit commit pin from `MIXAR_GIT_SHA`, if provided.
pub fn detect_git_sha() -> Option<String> {
    let sha = std::env::var("MIXAR_GIT_SHA").ok()?;
    let sha = sha.trim();
    (!sha.is_empty()).then(|| sha.to_string())
}

/// SHA-256 of a file as lowercase hex, read in 64 KiB chunks.
pub fn sha256_file_hex(path: &Path) -> std::io::Result<String> {
    let mut file = std::fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 64 * 1024];
    loop {
        let read = file.read(&mut buf)?;
        if read == 0 {
            break;
        }
        hasher.update(&buf[..read]);
    }
    Ok(hex::encode(hasher.finalize()))
}

fn deserialize_null_as_zero<'de, D>(deserializer: D) -> Result<f64, D::Error>
where
    D: Deserializer<'de>,
{
    Option::<f64>::deserialize(deserializer).map(Option::unwrap_or_default)
}

/// One benchmark observation, serialized as a JSONL line.
///
/// JSON writes non-finite floats as `null`. The duration and speed fields
/// read `null` or missing values as `0.0`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct BenchRecord {
    /// Backlog experiment id (e.g. `E01`).
    pub experiment: String,
    /// Free-form label distinguishing configurations.
    pub label: String,
    /// Commit under test.
    pub git_sha: Option<String>,
    /// SHA-256 of the input audio file, so a row identifies its own audio.
    pub source_sha256: Option<String>,
    /// Model id or weights file name.
    pub model: Option<String>,
    /// SHA-256 of the model artifact.
    pub model_sha256: Option<String>,
    /// Offline model artifact resolution time in milliseconds.
    pub model_load_ms: Option<f64>,
    /// Hardware description.
    pub device: Option<String>,
    /// Execution provider label.
    pub ep: Option<String>,
    /// ORT intra-op threads, when overridden.
    pub threads: Option<u32>,
    /// Effective SCNet overlap percentage, if applicable.
    pub overlap_percent: Option<u8>,
    /// Decks rendered concurrently.
    pub decks: u32,
    /// Playback speed multiplier the run targeted.
    #[serde(default, deserialize_with = "deserialize_null_as_zero")]
    pub source_speed: f64,
    /// Input audio duration in seconds.
    #[serde(default, deserialize_with = "deserialize_null_as_zero")]
    pub audio_seconds: f64,
    /// Wall time of the run in seconds.
    #[serde(default, deserialize_with = "deserialize_null_as_zero")]
    pub wall_seconds: f64,
    /// `audio_seconds / wall_seconds`.
    #[serde(default, deserialize_with = "deserialize_null_as_zero")]
    pub speed: f64,
    /// `wall_seconds / audio_seconds` (real-time factor).
    #[serde(default, deserialize_with = "deserialize_null_as_zero")]
    pub rtf: f64,
    /// Per-chunk latency summary (offline runs). Live runs measure coverage
    /// polls instead and fill [`BenchRecord::coverage_poll_ms`].
    pub chunk_ms: Option<LatencyStats>,
    /// Coverage-poll interval summary for live runs; `None` offline.
    #[serde(default)]
    pub coverage_poll_ms: Option<LatencyStats>,
    /// Whether the live session was loaded before the run timer started.
    #[serde(default)]
    pub preload: bool,
    /// Time spent preloading the live session in milliseconds.
    pub preload_ms: Option<f64>,
    /// Live time to first produced window, in milliseconds.
    pub first_ready_ms: Option<f64>,
    /// Seek-to-audio latency, in milliseconds.
    pub seek_ms: Option<f64>,
    /// Dropped windows.
    pub underruns: Option<u64>,
    /// Peak resident set in MiB.
    pub peak_rss_mib: Option<f64>,
    /// Bytes persisted by the run (e.g. dump output).
    pub storage_bytes: Option<u64>,
    /// SDR per stem in dB, NI order (drums, bass, other, vocals).
    pub sdr_by_stem_db: Option<[f64; 4]>,
    /// Teacher SDR per stem in dB, NI order.
    pub teacher_sdr_by_stem_db: Option<[f64; 4]>,
    /// Free-form run notes.
    pub notes: Option<String>,
}

impl BenchRecord {
    /// Start a record with the defaults every offline/live run shares.
    pub fn new(experiment: &str, label: &str) -> Self {
        Self {
            experiment: experiment.to_string(),
            label: label.to_string(),
            decks: 1,
            source_speed: 1.0,
            ..Self::default()
        }
    }
}

/// Append `record` as one compact JSON line, creating the file if needed.
pub fn append_jsonl(path: &Path, record: &BenchRecord) -> std::io::Result<()> {
    let mut file = OpenOptions::new().create(true).append(true).open(path)?;
    let mut line = serde_json::to_vec(record)
        .map_err(|err| std::io::Error::new(std::io::ErrorKind::InvalidData, err))?;
    line.push(b'\n');
    file.write_all(&line)
}

/// Frames per StemgenRT hop (the live ring publishes one hop at a time).
pub const HOP_FRAMES: usize = stemgen::HOP;

/// Audio budget for one hop, in milliseconds.
///
/// The producer has this much wall time to keep up with playback, so
/// `realtime = HOP_BUDGET_MS / avg_hop_ms`.
pub const HOP_BUDGET_MS: f64 = HOP_FRAMES as f64 / stemgen::SAMPLE_RATE as f64 * 1000.0;

/// Hops run (and discarded) before timing: the graph builds its recurrent
/// state during pre-roll, and a cold session would otherwise dominate.
pub const WARMUP_HOPS: u32 = 10;

/// Timed hops in the default probe.
pub const DEFAULT_BENCH_HOPS: u32 = 100;

/// Measured cost of one StemgenRT hop on the CPU EP.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct HopBenchmark {
    /// Mean wall time of one timed hop.
    pub avg_hop_ms: f64,
    /// How many times faster than realtime the graph ran (`budget / avg`).
    pub realtime: f64,
    /// Number of timed hops (warm-up excluded).
    pub hops: u32,
}

impl HopBenchmark {
    /// Build a result from the measured wall time of `hops` forward passes.
    ///
    /// A zero-hop or zero-duration run reports `0.0`, which never passes the
    /// realtime gate; callers still bail before that on a misconfiguration.
    pub fn from_elapsed(elapsed: Duration, hops: u32) -> Self {
        let avg_hop_ms = if hops == 0 {
            0.0
        } else {
            elapsed.as_secs_f64() * 1000.0 / f64::from(hops)
        };
        Self {
            avg_hop_ms,
            realtime: realtime_multiple(avg_hop_ms),
            hops,
        }
    }
}

/// `HOP_BUDGET_MS / avg_hop_ms`, or `0.0` for a non-positive/invalid average.
pub fn realtime_multiple(avg_hop_ms: f64) -> f64 {
    if avg_hop_ms.is_finite() && avg_hop_ms > 0.0 {
        HOP_BUDGET_MS / avg_hop_ms
    } else {
        0.0
    }
}

/// Benchmark a StemgenRT artifact already on disk.
///
/// `weights` must exist; this never downloads and never starts the live
/// producer. `on_progress(completed, total)` fires once per inference block
/// (the production unrolled runner reports N hops at a time, so counts advance
/// by the block size; warm-up is included) so a caller can surface a progress
/// bar. Reading, unrolling, and loading the graph emit no progress event.
pub fn benchmark_stemgen(
    weights: &Path,
    hops: u32,
    warmup: u32,
    on_progress: Option<&dyn Fn(u32, u32)>,
) -> Result<HopBenchmark> {
    stemgen::benchmark(weights, hops, warmup, on_progress)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hop_budget_is_one_128_frame_block_at_44k1() {
        assert!((HOP_BUDGET_MS - 2.902_494_331_065_759).abs() < 1e-12);
        assert!((realtime_multiple(HOP_BUDGET_MS) - 1.0).abs() < 1e-12);
        // Twice the budget is half realtime.
        assert!((realtime_multiple(2.0 * HOP_BUDGET_MS) - 0.5).abs() < 1e-12);
    }

    #[test]
    fn benchmark_derives_realtime_from_the_average_hop() {
        let benchmark = HopBenchmark::from_elapsed(Duration::from_millis(300), 100);
        assert!((benchmark.avg_hop_ms - 3.0).abs() < 1e-9);
        assert!((benchmark.realtime - HOP_BUDGET_MS / 3.0).abs() < 1e-9);
        assert_eq!(benchmark.hops, 100);
    }

    #[test]
    fn latency_stats_use_nearest_rank() {
        let samples: Vec<f64> = (1..=100).map(f64::from).collect();
        let stats = latency_stats(&samples).expect("stats");
        assert_eq!(stats.count, 100);
        assert_eq!(stats.p50_ms, 50.0);
        assert_eq!(stats.p95_ms, 95.0);
        assert_eq!(stats.p99_ms, 99.0);
        assert_eq!(stats.max_ms, 100.0);
        assert_eq!(latency_stats(&[]), None);
    }

    #[test]
    fn vm_hwm_parses_mib() {
        let status = "Name:\tbench\nVmHWM:\t  524288 kB\nVmRSS:\t  1 kB\n";
        assert_eq!(parse_vm_hwm_kib(status), Some(524_288));
        assert_eq!(parse_vm_hwm_kib("Name:\tbench\n"), None);
    }

    #[test]
    fn bench_record_json_has_nulls_not_nan() {
        let mut record = BenchRecord::new("E01", "unit");
        record.rtf = 0.25;
        record.speed = 4.0;
        record.source_sha256 = Some("ab".repeat(32));
        record.coverage_poll_ms = latency_stats(&[5.0, 7.5, 10.0]);
        let line = serde_json::to_string(&record).expect("json");
        assert!(line.contains(r#""rtf":0.25"#));
        assert!(line.contains(&format!(r#""source_sha256":"{}""#, "ab".repeat(32))));
        assert!(line.contains(r#""first_ready_ms":null"#));
        assert!(line.contains(r#""overlap_percent":null"#));
        assert!(line.contains(r#""coverage_poll_ms":{"count":3"#));
        let back: BenchRecord = serde_json::from_str(&line).expect("roundtrip");
        assert_eq!(back, record);
    }

    #[test]
    fn bench_record_null_and_missing_measurements_default_to_zero() {
        let record = BenchRecord {
            rtf: f64::NAN,
            speed: f64::INFINITY,
            wall_seconds: f64::NEG_INFINITY,
            audio_seconds: f64::NAN,
            source_speed: f64::INFINITY,
            ..BenchRecord::default()
        };
        let line = serde_json::to_string(&record).expect("serialize non-finite measurements");
        let mut row: serde_json::Value = serde_json::from_str(&line).expect("valid JSON");
        let fields = row.as_object_mut().expect("JSON object");
        for key in [
            "rtf",
            "speed",
            "wall_seconds",
            "audio_seconds",
            "source_speed",
        ] {
            assert_eq!(fields.remove(key), Some(serde_json::Value::Null), "{key}");
        }
        let from_null: BenchRecord = serde_json::from_str(&line).expect("read null measurements");
        let from_missing: BenchRecord =
            serde_json::from_value(row).expect("read missing measurements");
        assert_eq!(from_null, BenchRecord::default());
        assert_eq!(from_missing, BenchRecord::default());
    }

    #[test]
    fn append_jsonl_appends_one_line_per_record() {
        let dir = tempfile::tempdir().expect("tmp");
        let path = dir.path().join("runs.jsonl");
        append_jsonl(&path, &BenchRecord::new("E01", "a")).expect("first");
        append_jsonl(&path, &BenchRecord::new("E01", "b")).expect("second");
        let text = std::fs::read_to_string(&path).expect("read");
        assert_eq!(text.lines().count(), 2);
        assert!(text.ends_with('\n'));
    }

    #[test]
    fn zero_hops_and_invalid_durations_are_not_realtime() {
        let empty = HopBenchmark::from_elapsed(Duration::from_millis(10), 0);
        assert_eq!(empty.avg_hop_ms, 0.0);
        assert_eq!(empty.realtime, 0.0);

        assert_eq!(realtime_multiple(0.0), 0.0);
        assert_eq!(realtime_multiple(-1.0), 0.0);
        assert_eq!(realtime_multiple(f64::NAN), 0.0);
        assert_eq!(realtime_multiple(f64::INFINITY), 0.0);
    }
}
