//! Offline and live stem separation for Mixar.
//!
//! Mixar-owned ort Session + Mixxx HTDemucs ONNX on already-decoded
//! interleaved stereo PCM (no second file decode).

mod bench;
mod ep;
mod format;
mod infer;
mod live;
mod manifest;
mod resample_pcm;
mod scnet;
mod session;
mod split;
mod stemgen;
mod stemgen_multi;
mod window;

pub use bench::{
    append_jsonl, benchmark_htdemucs_live, benchmark_stemgen, detect_git_sha, latency_stats,
    parse_vm_hwm_kib, peak_rss_mib, sha256_file_hex, BenchRecord, HopBenchmark, HtDemucsBenchmark,
    LatencyStats, DEFAULT_BENCH_HOPS, HOP_BUDGET_MS, HOP_FRAMES, HTDEMUCS_BENCH_WINDOWS,
    WARMUP_HOPS,
};

pub use ep::{
    ep_label, execution_provider, force_ep_from_env, preferred_ep_labels,
    preferred_execution_providers, preferred_live_ep_labels, ACL_EP_LABEL, AZURE_EP_LABEL,
    CPU_EP_LABEL, FORCE_EP_ENV, NNAPI_EP_LABEL, QNN_EP_LABEL, TVM_EP_LABEL, WEBGPU_EP_LABEL,
    XNNPACK_EP_LABEL,
};
pub use session::{set_ort_intra_threads, ANDROID_ORT_DYLIB, ORT_DYLIB_PATH_ENV};
pub use stemgen::{
    intra_threads_for, live_intra_threads, publish_stems, publish_stems_range, HopProfile,
    LiveHopSession, LIVE_SEEK_WARMUP_FRAMES, STEMGEN_AUDIO_INPUT, STEMGEN_STATE_OUTPUT_PREFIX,
};
pub use stemgen_multi::{
    unroll_stemgen_model, MultiHopSession, DEFAULT_STEMGEN_BLOCK_HOPS, MAX_STEMGEN_BLOCK_HOPS,
};

pub use format::{encode_stem_file, StemAudioFormat, OPUS_BITRATE_BPS, OPUS_SAMPLE_RATE};

pub use infer::{separate_interleaved, SAMPLE_RATE as STEM_SAMPLE_RATE};

/// Which separation pipeline a built-in model id selects.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SeparationModel {
    /// Mixxx HTDemucs waveform model.
    HtDemucs,
    /// SCNet int8 spectrogram model.
    ScNet,
}

/// Map a model id to its separation pipeline.
///
/// Unknown ids fall back to HTDemucs, which is the default offline model.
pub(crate) fn separation_model(model_name: &str) -> SeparationModel {
    match model_name {
        SCNET_MODEL => SeparationModel::ScNet,
        _ => SeparationModel::HtDemucs,
    }
}

/// Separate with a built-in model kind (offline path).
pub fn separate_with_model(
    model_name: &str,
    weights: &std::path::Path,
    pcm: &[f32],
    sample_rate: u32,
    scnet_config: Option<ScnetConfig>,
    on_progress: Option<&dyn Fn(usize, usize)>,
) -> anyhow::Result<([Vec<f32>; 4], &'static str)> {
    match separation_model(model_name) {
        SeparationModel::ScNet => scnet::separate_scnet_interleaved(
            weights,
            pcm,
            sample_rate,
            scnet_config.unwrap_or(ScnetConfig::DEFAULT),
            on_progress,
        ),
        SeparationModel::HtDemucs => {
            infer::separate_interleaved(weights, pcm, sample_rate, on_progress)
        }
    }
}

pub use live::{start_live_separator, start_live_separator_on_ep, LiveSeparator};

/// Start the StemgenRT streaming producer (CPU, 128-sample hops).
pub fn start_stemgen_live_separator(
    weights: std::path::PathBuf,
    audio: std::sync::Arc<audio_core::LoadedAudio>,
    ring: std::sync::Arc<audio_core::LiveStemRing>,
) -> anyhow::Result<LiveSeparator> {
    stemgen::start_live_separator(weights, audio, ring)
}

pub use manifest::{
    builtin_manifest, cached_model, ensure_from_manifest, ensure_model, resolve_model,
    with_model_cache_clear, Artifact, ModelHandle, ModelManifest, DEFAULT_MODEL, SCNET_MODEL,
    STEMGEN_MODEL, STEM_MODELS,
};

pub use scnet::{separate_scnet_interleaved, ScnetConfig};

pub use resample_pcm::resample_interleaved_stereo;

pub use split::{split_interleaved_stereo, StemSplitRequest, StemSplitResult, STEM_NAMES};

/// Load the process-global ORT session ahead of the first separation.
///
/// Returns the execution-provider label that won the cascade. Safe to call on
/// a background thread; the session is shared by offline and live separation.
pub fn preload_session(weights: &std::path::Path) -> anyhow::Result<&'static str> {
    session::with_session(weights, |_, ep, _, _| Ok(ep))
}

pub use window::{audio_frame_count, fill_stereo_window};

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn model_selection_routes_to_the_matching_pipeline() {
        assert_eq!(separation_model(DEFAULT_MODEL), SeparationModel::HtDemucs);
        assert_eq!(separation_model(SCNET_MODEL), SeparationModel::ScNet);
        // Unknown ids keep the default HTDemucs pipeline.
        assert_eq!(separation_model("nope"), SeparationModel::HtDemucs);
        assert_eq!(separation_model(""), SeparationModel::HtDemucs);
    }
}
