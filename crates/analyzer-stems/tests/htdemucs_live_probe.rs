//! Optional end-to-end check for the HTDemucs WebGPU live probe.
//!
//! ```text
//! MIXAR_STEMS_MODEL_DIR=/path/to/models \
//! cargo nextest run -p analyzer-stems --manifest-path crates/Cargo.toml \
//!   --features webgpu --test htdemucs_live_probe --run-ignored=only --no-capture
//! ```

use analyzer_stems::{benchmark_htdemucs_live, resolve_model, DEFAULT_MODEL};

fn test_model() -> (tempfile::TempDir, analyzer_stems::ModelHandle) {
    let dir = tempfile::tempdir().expect("tempdir");
    let models = std::env::var_os("MIXAR_STEMS_MODEL_DIR")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| dir.path().join("models"));
    std::fs::create_dir_all(&models).expect("models dir");
    let handle = resolve_model(&models, DEFAULT_MODEL, None).expect("model");
    (dir, handle)
}

#[test]
#[ignore = "requires HTDemucs ONNX (~304MB) and WebGPU ORT session"]
fn htdemucs_live_probe_reports_webgpu() {
    let (_dir, handle) = test_model();
    let benchmark = benchmark_htdemucs_live(&handle.local_path, 1, None).expect("probe");
    assert_eq!(benchmark.ep, "webgpu");
    assert_eq!(benchmark.windows, 1);
    assert!(
        benchmark.realtime.is_finite() && benchmark.realtime > 0.0,
        "realtime: {}",
        benchmark.realtime
    );
    assert!(
        benchmark.first_ready_ms.is_finite() && benchmark.first_ready_ms > 0.0,
        "first_ready_ms: {}",
        benchmark.first_ready_ms
    );
    assert!(
        benchmark.avg_window_ms.is_finite() && benchmark.avg_window_ms > 0.0,
        "avg_window_ms: {}",
        benchmark.avg_window_ms
    );
}
