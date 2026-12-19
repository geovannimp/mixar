//! Session settings host (mirrors Tauri `AppSettings` / `apply_settings`).

#[cfg(feature = "stems")]
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};

use crate::bridge::BridgeResult;
use crate::frb_generated::StreamSink;
use audio_core::{BusConfig, BusId, ChannelMapping, ChannelMode, DeviceId};
use bus_api::JogMode;
use engine_core::{
    fader_start::{FaderStartConfig, OnNonZeroAction, OnZeroAction},
    validate_buffer_size, AnalysisDurationMode, AudioConfig, EngineConfig,
    SamplerStripRouteSetting, DEFAULT_TEMPO_RANGE, DEFAULT_TEMPO_RANGE_STEPS,
};
use resampler::normalize_resampler_quality;

const MASTER_BUS_ID: &str = "master";
const PREVIEW_BUS_ID: &str = "cue";
const TARGET_LUFS_MIN: f32 = -24.0;
const TARGET_LUFS_MAX: f32 = -9.0;
const TARGET_LUFS_DEFAULT: f32 = -18.0;
/// Bounds for the cue-detection silence threshold, in dBFS (Settings → Analysis).
const CUE_THRESHOLD_DB_MIN: f32 = library_core::MIN_CUE_THRESHOLD_DB;
const CUE_THRESHOLD_DB_MAX: f32 = library_core::MAX_CUE_THRESHOLD_DB;
/// Bounds for the end-of-track warning window, in seconds. The window only
/// matters while `track_end_warning` is on; the toggle, not a zero window,
/// turns the cue off.
const TRACK_END_WARNING_SECS_MAX: u32 = 60;
const TRACK_END_WARNING_SECS_MIN: u32 = 5;
/// Sample rate `EngineConfig::default()` used before rates moved onto the buses.
const LEGACY_DEFAULT_SAMPLE_RATE: u32 = 48_000;

/// Realtime multiple a device must reach before Realtime Stems can be enabled.
///
/// `1.0` means the CPU keeps up exactly; the margin absorbs scheduler jitter and
/// the deck's own per-hop work, so a device reported at 0.97× is not offered the
/// feature even though it is close.
pub const REALTIME_STEMS_MIN_MULTIPLE: f64 = 1.1;

/// Persisted model ids for the live (realtime) separation filter.
pub const REALTIME_STEMS_MODEL_STEMGENRT: &str = "stemgenrt_v1";
pub const REALTIME_STEMS_MODEL_HTDEMUCS: &str = "htdemucs_mixxx_v1";

/// Whether this build can run HTDemucs live on the desktop WebGPU EP.
fn htdemucs_live_supported() -> bool {
    cfg!(all(
        feature = "stems",
        feature = "stems-webgpu",
        not(target_os = "android")
    ))
}

/// Live model ids this build can benchmark and run.
#[flutter_rust_bridge::frb(sync)]
pub fn realtime_stem_models() -> Vec<String> {
    let mut models = vec![REALTIME_STEMS_MODEL_STEMGENRT.to_string()];
    if htdemucs_live_supported() {
        models.push(REALTIME_STEMS_MODEL_HTDEMUCS.to_string());
    }
    models
}

#[cfg(feature = "stems")]
fn supported_realtime_stems_model(model: &str) -> Option<&'static str> {
    match model {
        REALTIME_STEMS_MODEL_STEMGENRT => Some(REALTIME_STEMS_MODEL_STEMGENRT),
        REALTIME_STEMS_MODEL_HTDEMUCS if htdemucs_live_supported() => {
            Some(REALTIME_STEMS_MODEL_HTDEMUCS)
        }
        _ => None,
    }
}

fn default_realtime_stems_model() -> String {
    REALTIME_STEMS_MODEL_STEMGENRT.to_string()
}

/// Normalize a persisted live model id.
///
/// Returns the canonical id and whether the saved `realtime_stems` opt-in must
/// be cleared because an explicit HTDemucs preference is unsupported on this
/// build. Missing, non-string and unknown values fall back to StemgenRT without
/// clearing the legacy opt-in.
fn normalize_realtime_stems_model(raw: &str) -> (String, bool) {
    match raw.trim() {
        REALTIME_STEMS_MODEL_STEMGENRT => (REALTIME_STEMS_MODEL_STEMGENRT.to_string(), false),
        REALTIME_STEMS_MODEL_HTDEMUCS if htdemucs_live_supported() => {
            (REALTIME_STEMS_MODEL_HTDEMUCS.to_string(), false)
        }
        REALTIME_STEMS_MODEL_HTDEMUCS => (default_realtime_stems_model(), true),
        _ => (default_realtime_stems_model(), false),
    }
}

fn deserialize_realtime_stems_model<'de, D>(deserializer: D) -> Result<String, D::Error>
where
    D: serde::Deserializer<'de>,
{
    use serde::Deserialize;

    let value = serde_json::Value::deserialize(deserializer)?;
    Ok(match value {
        serde_json::Value::String(raw) => {
            let (normalized, clear_realtime_opt_in) = normalize_realtime_stems_model(&raw);
            if clear_realtime_opt_in {
                // Keep the explicit preference until `parse_settings` can also
                // clear `realtime_stems` for this settings file.
                REALTIME_STEMS_MODEL_HTDEMUCS.to_string()
            } else {
                normalized
            }
        }
        _ => default_realtime_stems_model(),
    })
}

/// Device benchmark result backing the Realtime Stems gate.
///
/// Session-only: the probe answers whether this machine keeps up right now, so
/// the result is kept in memory and never written to settings or sent anywhere.
#[derive(Clone, Debug)]
pub struct RealtimeStemsCapability {
    /// Model id that was measured (`stemgenrt_v1` or `htdemucs_mixxx_v1`).
    pub model: String,
    /// Execution provider that ran the measurement (`cpu` or `webgpu`).
    pub ep: String,
    /// Mean wall time of one measured unit: a 128-frame hop for StemgenRT, or
    /// one stride window for HTDemucs.
    pub avg_unit_ms: f64,
    /// Speed relative to realtime: `hop budget / avg_hop_ms` for StemgenRT, or
    /// audio window duration / wall time for HTDemucs.
    pub realtime: f64,
    /// Timed units in the measurement; hops for StemgenRT, stride windows for
    /// HTDemucs (warm-up excluded).
    pub units: u32,
    /// SHA-256 of the model that was measured.
    pub model_sha: String,
    /// Whether the measurement passes this model's gate; the UI shows the
    /// switch only when true for the selected model.
    pub allowed: bool,
}

/// Progress or terminal result for one requested model.
///
/// Callbacks are block-granular for StemgenRT: the production runner executes
/// an 8-hop block per inference, so `completed` advances by the block size
/// (8, 16, …) rather than one hop at a time. The HTDemucs producer reports
/// each completed stride window; warm-up hops/units are included in the
/// completed/total counts for StemgenRT. Graph/session load happens before the
/// first callback and emits no progress event.
#[derive(Clone, Debug)]
pub struct RealtimeStemsBenchmarkProgress {
    pub model: String,
    pub completed: u32,
    pub total: u32,
    /// A completed measurement, including a measurement that was too slow.
    pub capability: Option<RealtimeStemsCapability>,
    /// A terminal error when the benchmark could not measure the model.
    pub error: Option<String>,
}

/// True when `completed` should be forwarded: at completion, or once it crosses
/// the next tenth threshold after `last_reported`.
#[cfg(any(feature = "stems", test))]
fn should_report_progress(completed: u32, total: u32, last_reported: u32) -> bool {
    if total == 0 {
        return false;
    }
    let completed = completed.min(total);
    let last_reported = last_reported.min(total);
    completed == total
        || u64::from(completed) * 10 / u64::from(total)
            > u64::from(last_reported) * 10 / u64::from(total)
}

/// Whether an enable request may be honoured.
///
/// Disabling is always allowed, and re-saving an opt-in that is already on for
/// the same model needs no fresh evidence, so a restart never re-prompts.
/// Turning Realtime Stems on or switching to a different model requires a
/// passing capability for the requested model.
fn enable_allowed(
    was_enabled: bool,
    was_model: &str,
    now_enabled: bool,
    now_model: &str,
    capability: Option<&RealtimeStemsCapability>,
) -> bool {
    !now_enabled
        || (was_enabled && was_model == now_model)
        || capability.is_some_and(|capability| capability.allows_for(now_model))
}

impl RealtimeStemsCapability {
    /// Whether a measured realtime multiple passes the gate.
    #[flutter_rust_bridge::frb(ignore)]
    pub fn realtime_allows(realtime: f64) -> bool {
        realtime.is_finite() && realtime >= REALTIME_STEMS_MIN_MULTIPLE
    }

    /// Whether this measurement permits `model` to be enabled.
    #[flutter_rust_bridge::frb(ignore)]
    pub fn allows_for(&self, model: &str) -> bool {
        self.allowed && self.model == model
    }

    #[cfg(feature = "stems")]
    fn from_stemgen_benchmark(benchmark: analyzer_stems::HopBenchmark, model_sha: String) -> Self {
        Self {
            model: REALTIME_STEMS_MODEL_STEMGENRT.to_string(),
            ep: analyzer_stems::CPU_EP_LABEL.to_string(),
            avg_unit_ms: benchmark.avg_hop_ms,
            realtime: benchmark.realtime,
            units: benchmark.hops,
            model_sha,
            allowed: Self::realtime_allows(benchmark.realtime),
        }
    }

    #[cfg(all(
        feature = "stems",
        feature = "stems-webgpu",
        not(target_os = "android")
    ))]
    fn from_htdemucs_benchmark(
        benchmark: analyzer_stems::HtDemucsBenchmark,
        model_sha: String,
    ) -> Self {
        Self {
            model: REALTIME_STEMS_MODEL_HTDEMUCS.to_string(),
            ep: benchmark.ep.to_string(),
            avg_unit_ms: benchmark.avg_window_ms,
            realtime: benchmark.realtime,
            units: benchmark.windows,
            model_sha,
            allowed: benchmark.ep == analyzer_stems::WEBGPU_EP_LABEL
                && Self::realtime_allows(benchmark.realtime),
        }
    }
}

/// SHA-256 of the built-in artifact matching `model`.
#[cfg(feature = "stems")]
fn model_sha(model: &str) -> Option<String> {
    let manifest = analyzer_stems::builtin_manifest(model).ok()?;
    let artifact = manifest.resolve_primary_artifact().ok()?;
    Some(artifact.sha256.clone())
}

/// Ensure the model and time the probe for that model.
#[cfg(feature = "stems")]
fn run_realtime_probe(
    models_root: &Path,
    model: &str,
    on_progress: Option<&dyn Fn(u32, u32)>,
) -> Result<RealtimeStemsCapability, String> {
    analyzer_stems::ensure_model(models_root, model).bridge()?;
    let model_sha = model_sha(model).ok_or_else(|| format!("{model} manifest has no artifact"))?;
    let handle = analyzer_stems::cached_model(models_root, model)
        .bridge()?
        .ok_or_else(|| format!("{model} model is missing after download"))?;

    Ok(match model {
        REALTIME_STEMS_MODEL_STEMGENRT => {
            let benchmark = analyzer_stems::benchmark_stemgen(
                &handle.local_path,
                analyzer_stems::DEFAULT_BENCH_HOPS,
                analyzer_stems::WARMUP_HOPS,
                on_progress,
            )
            .bridge()?;
            RealtimeStemsCapability::from_stemgen_benchmark(benchmark, model_sha)
        }
        #[cfg(all(
            feature = "stems",
            feature = "stems-webgpu",
            not(target_os = "android")
        ))]
        REALTIME_STEMS_MODEL_HTDEMUCS => {
            let benchmark = analyzer_stems::benchmark_htdemucs_live(
                &handle.local_path,
                analyzer_stems::HTDEMUCS_BENCH_WINDOWS,
                on_progress,
            )
            .bridge()?;
            RealtimeStemsCapability::from_htdemucs_benchmark(benchmark, model_sha)
        }
        other => return Err(format!("unsupported Realtime Stems model '{other}'")),
    })
}

static SETTINGS: OnceLock<Arc<Mutex<SettingsHost>>> = OnceLock::new();

fn shared_host() -> Arc<Mutex<SettingsHost>> {
    SETTINGS
        .get_or_init(|| Arc::new(Mutex::new(SettingsHost::default())))
        .clone()
}

/// Session settings host (mirrors Tauri `AppSettings` / `apply_settings`).
#[flutter_rust_bridge::frb(opaque)]
pub struct SettingsTransport {
    host: Arc<Mutex<SettingsHost>>,
}

impl SettingsTransport {
    /// Open the app-wide settings host (singleton per process).
    ///
    /// Persists `{app-support}/settings.json`, next to `library.db`.
    pub fn open() -> Self {
        Self::open_at(&crate::app_paths::settings_json())
    }

    /// Open against an explicit JSON path (tests: temp directories).
    pub(crate) fn open_at(path: &Path) -> Self {
        let persist = path.to_path_buf();
        let host = SETTINGS
            .get_or_init(|| Arc::new(Mutex::new(load_host(&persist))))
            .clone();
        if let Ok(mut locked) = host.lock() {
            bind_persist_path(&mut locked, persist);
        }
        Self { host }
    }

    /// Current session settings (schema-validated).
    pub fn get_settings(&self) -> Result<AppSettings, String> {
        let host = self.host.lock().bridge()?;
        parse_settings(settings_from_host(&host))
    }

    /// Apply settings. Does not restart the engine or update the library —
    /// callers apply those separately (mirrors Flutter `saveAppSettings`).
    pub fn save_settings(&self, settings: AppSettings) -> Result<AppSettings, String> {
        let mut host = self.host.lock().bridge()?;
        // Validate and normalize before the gate so an unsupported or unknown
        // model cannot slip past via a later coercion.
        let settings = parse_settings(settings)?;
        // Turning the live filter on is the gated action. Once enabled for the
        // same model it stays enabled across launches without re-benchmarking;
        // the dry-mix fallback covers a machine that cannot keep up later.
        #[cfg(feature = "stems")]
        let capability = host.realtime_capability_for(&settings.realtime_stems_model);
        #[cfg(not(feature = "stems"))]
        let capability = None;
        if !enable_allowed(
            host.realtime_stems,
            &host.realtime_stems_model,
            settings.realtime_stems,
            &settings.realtime_stems_model,
            capability,
        ) {
            return Err(
                "Realtime Stems needs a passing benchmark before it can be enabled.".to_string(),
            );
        }
        let mut candidate = host.clone();
        apply_to_host(&mut candidate, settings)?;
        let saved = parse_settings(settings_from_host(&candidate))?;
        if let Some(path) = host.persist_path.clone() {
            write_settings_file(&path, &saved)?;
        }
        *host = candidate;
        Ok(saved)
    }

    /// Measure this device's live separation cost for `model`.
    ///
    /// StemgenRT times hops on the CPU EP; HTDemucs (desktop WebGPU builds
    /// only) times real stride windows on the WebGPU EP and never falls back to
    /// CPU. Ensures the requested model is on disk first (downloading it if
    /// needed), then runs the probe on a private session. It never starts the
    /// deck's live producer and never touches playback state, and it runs on
    /// the FRB worker thread rather than the audio callback.
    ///
    /// The stream itself delivers the terminal measurement or error. Nothing
    /// is persisted; a new attempt supersedes the previous verdict for that
    /// model as soon as it starts.
    #[cfg(feature = "stems")]
    pub fn benchmark_realtime_stems(
        &self,
        model: String,
        sink: StreamSink<RealtimeStemsBenchmarkProgress>,
    ) -> Result<(), String> {
        let models_root = crate::app_paths::ensure().join("models");
        self.benchmark_realtime_stems_in(&models_root, &model, |event| {
            let _ = sink.add(event);
        });
        Ok(())
    }

    #[cfg(feature = "stems")]
    fn benchmark_realtime_stems_in(
        &self,
        models_root: &Path,
        model: &str,
        emit: impl Fn(RealtimeStemsBenchmarkProgress),
    ) {
        let last_reported = std::cell::Cell::new((0, 0));
        let outcome: Result<_, String> = (|| {
            let supported = supported_realtime_stems_model(model)
                .ok_or_else(|| format!("unsupported Realtime Stems model '{model}'"))?;
            let generation = self.host.lock().bridge()?.begin_realtime_probe(supported);
            let capability = run_realtime_probe(
                models_root,
                supported,
                Some(&|completed, total| {
                    // StemgenRT reports whole blocks; HTDemucs reports windows.
                    if should_report_progress(completed, total, last_reported.get().0) {
                        last_reported.set((completed, total));
                        emit(RealtimeStemsBenchmarkProgress {
                            model: model.to_string(),
                            completed,
                            total,
                            capability: None,
                            error: None,
                        });
                    }
                }),
            )?;
            self.host
                .lock()
                .bridge()?
                .finish_realtime_probe(supported, generation, &capability)?;
            Ok(capability)
        })();
        let (capability, error) = match outcome {
            Ok(capability) => (Some(capability), None),
            Err(error) => (None, Some(error)),
        };
        let (completed, total) = last_reported.get();
        emit(RealtimeStemsBenchmarkProgress {
            model: model.to_string(),
            completed,
            total,
            capability,
            error,
        });
    }

    /// Report an unsupported benchmark on builds without ONNX Runtime.
    #[cfg(not(feature = "stems"))]
    pub fn benchmark_realtime_stems(
        &self,
        model: String,
        sink: StreamSink<RealtimeStemsBenchmarkProgress>,
    ) -> Result<(), String> {
        let _ = sink.add(RealtimeStemsBenchmarkProgress {
            model,
            completed: 0,
            total: 0,
            capability: None,
            error: Some("Realtime Stems is not available in this build (no ONNX Runtime)".into()),
        });
        Ok(())
    }

    /// Replace the live controller audio override without touching disk.
    ///
    /// Callers restart the engine afterwards so the effective buses change.
    pub fn set_controller_audio_override(
        &self,
        override_settings: Option<ControllerAudioOverride>,
    ) -> Result<AppSettings, String> {
        let mut host = self.host.lock().bridge()?;
        let mut candidate = host.clone();
        candidate.controller_audio_override = override_settings;
        let saved = parse_settings(settings_from_host(&candidate))?;
        *host = candidate;
        Ok(saved)
    }

    /// Clear the live override only when [mapping_id] still owns it.
    ///
    /// Avoids a read-then-clear race when another controller switched audio in
    /// between the caller reading settings and clearing.
    pub fn clear_controller_audio_override(
        &self,
        mapping_id: String,
    ) -> Result<AppSettings, String> {
        let mut host = self.host.lock().bridge()?;
        if host
            .controller_audio_override
            .as_ref()
            .is_some_and(|override_settings| override_settings.mapping_id == mapping_id)
        {
            host.controller_audio_override = None;
        }
        parse_settings(settings_from_host(&host))
    }
}

/// Bus channel routing mode.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BusChannelMode {
    #[default]
    Stereo,
    Mono,
}

/// Output bus route (device + channels + rate).
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct BusRouteSettings {
    pub device_id: String,
    pub left_channel: u16,
    pub right_channel: u16,
    #[serde(default)]
    pub mode: BusChannelMode,
    /// Rate this bus's device stream runs at. `None` follows the rate the system
    /// mixes the device at (Settings → Audio shows it as "Device default").
    #[serde(default)]
    pub sample_rate: Option<u32>,
}

/// A controller mapping's live output override.
///
/// This is kept in memory only. The saved master/preview routes are never
/// replaced, so clearing the override simply resumes the saved configuration.
#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct ControllerAudioOverride {
    /// App-data mapping folder id that owns this override.
    pub mapping_id: String,
    /// Controller label for the Settings badge (e.g. `DDJ-400`).
    pub controller_label: String,
    /// OS output device id the buses are running on.
    pub output_device_id: String,
    pub master_overridden: bool,
    pub master_bus: BusRouteSettings,
    pub preview_overridden: bool,
    pub preview_bus: BusRouteSettings,
}

/// Jog platter policy (maps to [`JogMode`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JogModeSetting {
    Vinyl,
    PitchBend,
    Ignore,
}

impl From<JogModeSetting> for JogMode {
    fn from(value: JogModeSetting) -> Self {
        match value {
            JogModeSetting::Vinyl => Self::Vinyl,
            JogModeSetting::PitchBend => Self::PitchBend,
            JogModeSetting::Ignore => Self::Ignore,
        }
    }
}

impl From<JogMode> for JogModeSetting {
    fn from(value: JogMode) -> Self {
        match value {
            JogMode::Vinyl => Self::Vinyl,
            JogMode::PitchBend => Self::PitchBend,
            JogMode::Ignore => Self::Ignore,
        }
    }
}

/// Offline analysis depth (maps to [`AnalysisDurationMode`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AnalysisDurationSetting {
    Fast,
    Precise,
    Complete,
}

impl From<AnalysisDurationSetting> for AnalysisDurationMode {
    fn from(value: AnalysisDurationSetting) -> Self {
        match value {
            AnalysisDurationSetting::Fast => Self::Fast,
            AnalysisDurationSetting::Precise => Self::Precise,
            AnalysisDurationSetting::Complete => Self::Complete,
        }
    }
}

impl From<AnalysisDurationMode> for AnalysisDurationSetting {
    fn from(value: AnalysisDurationMode) -> Self {
        match value {
            AnalysisDurationMode::Fast => Self::Fast,
            AnalysisDurationMode::Precise => Self::Precise,
            AnalysisDurationMode::Complete => Self::Complete,
        }
    }
}

/// Default sampler pad play mode.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SamplerPlayModeSetting {
    Oneshot,
    Hold,
    Loop,
}

/// Persisted/FRB-facing channel-fader rising-edge setting.
///
/// The `Setting` suffix distinguishes this serialized DTO from the engine's
/// runtime [`OnNonZeroAction`]; the `From` implementations bridge the two.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FaderStartOnNonZeroSetting {
    Nothing,
    Play,
    TogglePlay,
}

impl From<FaderStartOnNonZeroSetting> for OnNonZeroAction {
    fn from(value: FaderStartOnNonZeroSetting) -> Self {
        match value {
            FaderStartOnNonZeroSetting::Nothing => Self::Nothing,
            FaderStartOnNonZeroSetting::Play => Self::Play,
            FaderStartOnNonZeroSetting::TogglePlay => Self::TogglePlay,
        }
    }
}

impl From<OnNonZeroAction> for FaderStartOnNonZeroSetting {
    fn from(value: OnNonZeroAction) -> Self {
        match value {
            OnNonZeroAction::Nothing => Self::Nothing,
            OnNonZeroAction::Play => Self::Play,
            OnNonZeroAction::TogglePlay => Self::TogglePlay,
        }
    }
}

/// Persisted/FRB-facing channel-fader falling-edge setting.
///
/// The `Setting` suffix distinguishes this serialized DTO from the engine's
/// runtime [`OnZeroAction`]; the `From` implementations bridge the two.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FaderStartOnZeroSetting {
    Nothing,
    Pause,
    PauseAndCue,
}

impl From<FaderStartOnZeroSetting> for OnZeroAction {
    fn from(value: FaderStartOnZeroSetting) -> Self {
        match value {
            FaderStartOnZeroSetting::Nothing => Self::Nothing,
            FaderStartOnZeroSetting::Pause => Self::Pause,
            FaderStartOnZeroSetting::PauseAndCue => Self::PauseAndCue,
        }
    }
}

impl From<OnZeroAction> for FaderStartOnZeroSetting {
    fn from(value: OnZeroAction) -> Self {
        match value {
            OnZeroAction::Nothing => Self::Nothing,
            OnZeroAction::Pause => Self::Pause,
            OnZeroAction::PauseAndCue => Self::PauseAndCue,
        }
    }
}

/// Sampler ↔ channel-strip routing.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SamplerStripRouteSettingFrb {
    Before,
    After,
}

impl From<SamplerStripRouteSettingFrb> for SamplerStripRouteSetting {
    fn from(value: SamplerStripRouteSettingFrb) -> Self {
        match value {
            SamplerStripRouteSettingFrb::Before => Self::Before,
            SamplerStripRouteSettingFrb::After => Self::After,
        }
    }
}

impl From<SamplerStripRouteSetting> for SamplerStripRouteSettingFrb {
    fn from(value: SamplerStripRouteSetting) -> Self {
        match value {
            SamplerStripRouteSetting::Before => Self::Before,
            SamplerStripRouteSetting::After => Self::After,
        }
    }
}

/// Waveform lane paint mode.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum WaveformDisplayModeSetting {
    Rgb,
    Filtered,
}

/// Musical vs Camelot key labels in the UI (maps to [`library_core::KeyDisplayMode`]).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum KeyDisplayModeSetting {
    #[default]
    Musical,
    Camelot,
}

impl From<KeyDisplayModeSetting> for library_core::KeyDisplayMode {
    fn from(value: KeyDisplayModeSetting) -> Self {
        match value {
            KeyDisplayModeSetting::Musical => Self::Musical,
            KeyDisplayModeSetting::Camelot => Self::Camelot,
        }
    }
}

impl From<library_core::KeyDisplayMode> for KeyDisplayModeSetting {
    fn from(value: library_core::KeyDisplayMode) -> Self {
        match value {
            library_core::KeyDisplayMode::Musical => Self::Musical,
            library_core::KeyDisplayMode::Camelot => Self::Camelot,
        }
    }
}

/// Track key color coding in deck chrome and library table (UI-only).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum KeyColorModeSetting {
    #[default]
    Off,
    Absolute,
    Harmonic,
}

/// Row layout of the library track list. `Compact` is the dense single line,
/// `Comfortable` the two-line default.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LibraryRowDensitySetting {
    Compact,
    #[default]
    Comfortable,
}

/// One metadata field a library track row can show (Settings → UI → Library
/// list → Visible fields).
///
/// The order of [`AppSettings::library_row_fields`] is the render order: chips
/// paint in that order on the row's single metadata line, and a chip that
/// cannot fit is left out on its own — the fields after it still get their
/// chance. The comment is the one exception: free text is cut to an ellipsized
/// snippet, because dropping it would hide the field rather than shorten it.
/// See [`default_library_row_fields`] for today's layout.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LibraryRowFieldSetting {
    Album,
    Genre,
    Year,
    TrackNumber,
    DiscNumber,
    Comment,
    Isrc,
    Duration,
    Rating,
    Color,
    Bpm,
    Key,
}

/// Row fields shown before the user changes them: the comfortable row's
/// album/genre/length pills on the left and rating/colour/BPM/key trailing.
fn default_library_row_fields() -> Vec<LibraryRowFieldSetting> {
    vec![
        LibraryRowFieldSetting::Album,
        LibraryRowFieldSetting::Genre,
        LibraryRowFieldSetting::Duration,
        LibraryRowFieldSetting::Rating,
        LibraryRowFieldSetting::Color,
        LibraryRowFieldSetting::Bpm,
        LibraryRowFieldSetting::Key,
    ]
}

/// Read the saved field order, dropping names this build does not know so a
/// settings file from a newer (or older) build still loads instead of falling
/// back to defaults wholesale.
fn deserialize_library_row_fields<'de, D>(
    deserializer: D,
) -> Result<Vec<LibraryRowFieldSetting>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    use serde::Deserialize;

    let values = Vec::<serde_json::Value>::deserialize(deserializer)?;
    Ok(values
        .into_iter()
        .filter_map(|value| serde_json::from_value(value).ok())
        .collect())
}

/// Select / dropdown presentation. `Auto` picks desktop vs mobile from the host OS.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SelectStyleSetting {
    #[default]
    Auto,
    Desktop,
    Mobile,
}

/// App UI language preference (Settings → UI).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum UiLanguageSetting {
    #[default]
    System,
    En,
    PtBr,
}

/// App colour theme preference (Settings → UI). `System` follows the host.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ThemeSetting {
    #[default]
    System,
    Light,
    Dark,
}

/// Accent palette for brand chrome (Settings → UI). Teal is the website
/// `--accent` hue and stays the default.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AccentPaletteSetting {
    #[default]
    Teal,
    Blue,
    Violet,
    Orange,
    Pink,
}

/// Edge the library drawer opens from (Settings → UI).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LibraryDrawerSideSetting {
    Left,
    Right,
    Top,
    #[default]
    Bottom,
}

/// Where the deck waveforms sit (Settings → Layout).
///
/// `top` is the full-width pane above the deck row, `bottom` the horizontal
/// band between the deck row and the library, and the two middle positions
/// replace the center mixer with the lanes inside the deck row.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum WaveformPositionSetting {
    #[default]
    Top,
    MiddleHorizontal,
    MiddleVertical,
    Bottom,
}

/// Deck VU meters between the mixer volume faders (Settings → Layout).
///
/// One value instead of a show flag plus a mono flag, so the Settings select can
/// offer `None` beside the two widths.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MixerMetersSetting {
    /// No deck meters; the channel columns drop the meter lane.
    None,
    /// One ladder per deck, max of left/right.
    #[default]
    Mono,
    /// Separate left and right ladders per deck.
    Stereo,
}

fn default_vinyl_brake_stop_secs() -> f32 {
    0.5
}
fn default_fader_start_enabled() -> bool {
    false
}
fn default_fader_start_threshold_pct() -> u8 {
    5
}
fn default_fader_start_on_non_zero() -> FaderStartOnNonZeroSetting {
    FaderStartOnNonZeroSetting::Play
}
fn default_fader_start_on_zero() -> FaderStartOnZeroSetting {
    FaderStartOnZeroSetting::PauseAndCue
}
fn default_show_waveform() -> bool {
    true
}
fn default_auto_cue() -> bool {
    true
}
fn default_cue_threshold_db() -> f32 {
    library_core::DEFAULT_CUE_THRESHOLD_DB
}
fn default_track_end_warning() -> bool {
    true
}

fn default_track_end_warning_secs() -> u32 {
    30
}

fn default_waveform_gain_eq_shaping() -> bool {
    true
}
fn default_show_mixer() -> bool {
    true
}
fn default_show_fx_bar() -> bool {
    true
}
fn default_show_crossfader() -> bool {
    true
}
fn default_num_decks() -> u8 {
    2
}
fn default_crossfader_curve() -> String {
    bus_api::DEFAULT_CROSSFADER_CURVE_ID.to_string()
}
fn default_tempo_curve() -> String {
    bus_api::DEFAULT_TEMPO_CURVE_ID.to_string()
}
fn default_fx_level_curve() -> String {
    bus_api::DEFAULT_FX_LEVEL_CURVE_ID.to_string()
}

/// Crossfader preset option for the Settings curve picker.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CrossfaderPresetOption {
    /// Canonical snake_case id (the value stored in settings).
    pub id: String,
    /// Human-readable name for the dropdown.
    pub display_name: String,
    /// Reserved names ship in the catalog but cannot be selected yet.
    pub available: bool,
}

/// Every crossfader preset the Settings dropdown lists, in catalog order.
///
/// Canonical ids are the only values settings persist; reserved names appear
/// disabled instead of being silently omitted.
#[flutter_rust_bridge::frb(sync)]
pub fn crossfader_preset_options() -> Vec<CrossfaderPresetOption> {
    engine_core::crossfader_preset_catalog()
        .iter()
        .map(|preset| CrossfaderPresetOption {
            id: preset.id.to_string(),
            display_name: preset.display_name.to_string(),
            available: preset.available,
        })
        .collect()
}

/// Full app settings DTO (mirrors Tauri `AppSettings`).
#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct AppSettings {
    pub buffer_size: u32,
    pub resampler_quality: String,
    pub master_bus: BusRouteSettings,
    pub preview_enabled: bool,
    pub preview_bus: BusRouteSettings,
    pub analysis_duration: AnalysisDurationSetting,
    #[serde(default)]
    pub library_row_density: LibraryRowDensitySetting,
    /// Metadata fields a library row shows, in render order. A chip that does
    /// not fit the row's single metadata line is dropped on its own, except the
    /// comment, which is cut to an ellipsized snippet; the trailing cluster
    /// keeps its fixed rating/colour/BPM/key order.
    #[serde(
        default = "default_library_row_fields",
        deserialize_with = "deserialize_library_row_fields"
    )]
    pub library_row_fields: Vec<LibraryRowFieldSetting>,
    /// Mirror app-managed BPM/key into the file's tags after analysis (off by default).
    #[serde(default)]
    pub tag_write_back: bool,
    pub volume_normalizer_enabled: bool,
    pub target_lufs: f32,
    pub sampler_play_mode: SamplerPlayModeSetting,
    pub sampler_strip_route: SamplerStripRouteSettingFrb,
    #[serde(default = "default_num_decks")]
    pub num_decks: u8,
    pub deck_default_sampler_bank_id: Vec<Option<String>>,
    pub default_top_jog_mode: JogModeSetting,
    pub default_outer_jog_mode: JogModeSetting,
    pub default_tempo_range: f32,
    pub tempo_range_steps: Vec<f32>,
    /// Default tempo-fader curve id applied to every deck on engine start.
    #[serde(default = "default_tempo_curve")]
    pub default_tempo_curve: String,
    /// Default FX level/depth curve id applied on every engine start.
    #[serde(default = "default_fx_level_curve")]
    pub default_fx_level_curve: String,
    /// Default crossfader curve id applied on every engine start.
    #[serde(default = "default_crossfader_curve")]
    pub default_crossfader_curve: String,
    /// Curve bypass and hamster flags applied on every engine start.
    #[serde(default)]
    pub crossfader_behavior: bus_api::CrossfaderBehaviorSetting,
    /// Named custom curve groups and the curve sets a knob can sweep.
    #[serde(default)]
    pub curve_library: bus_api::CurveLibrarySpec,
    #[serde(default)]
    pub default_key_lock: bool,
    #[serde(default)]
    pub vinyl_brake_pause: bool,
    #[serde(default = "default_vinyl_brake_stop_secs")]
    pub vinyl_brake_stop_secs: f32,
    /// On deck load, move the playhead to the track cue (CDJ Auto Cue).
    #[serde(default = "default_auto_cue")]
    pub auto_cue: bool,
    /// Silence threshold (dBFS) for analysis cue detection.
    #[serde(default = "default_cue_threshold_db")]
    pub cue_threshold_db: f32,
    #[serde(default = "default_fader_start_enabled")]
    pub fader_start_enabled: bool,
    /// Software fader zero-band threshold in percent; normalized to 1..=20 on save.
    #[serde(default = "default_fader_start_threshold_pct")]
    pub fader_start_threshold_pct: u8,
    #[serde(default = "default_fader_start_on_non_zero")]
    pub fader_start_on_non_zero: FaderStartOnNonZeroSetting,
    #[serde(default = "default_fader_start_on_zero")]
    pub fader_start_on_zero: FaderStartOnZeroSetting,
    pub waveform_display_mode: WaveformDisplayModeSetting,
    /// Shape the scrolling lane with the deck's channel gain and EQ
    /// (Settings → Waveform). Off draws the recorded peaks at unity, so the
    /// lane stays still while the knobs move.
    #[serde(default = "default_waveform_gain_eq_shaping")]
    pub waveform_gain_eq_shaping: bool,
    /// Blink the deck's waveform and track details once a playing track is
    /// close to its end (Settings → Deck).
    #[serde(default = "default_track_end_warning")]
    pub track_end_warning: bool,
    /// How close to the end the blink starts, in seconds.
    #[serde(default = "default_track_end_warning_secs")]
    pub track_end_warning_secs: u32,
    #[serde(default)]
    pub key_display_mode: KeyDisplayModeSetting,
    #[serde(default)]
    pub key_color_mode: KeyColorModeSetting,
    #[serde(default)]
    pub trusted_controller_device_ids: Vec<String>,
    /// Controllers whose audio interface is switched in automatically on attach.
    #[serde(default)]
    pub always_switch_audio_device_ids: Vec<String>,
    /// Live controller audio override; memory only, never persisted.
    #[serde(skip)]
    pub controller_audio_override: Option<ControllerAudioOverride>,
    #[serde(default = "default_history_enabled")]
    pub history_enabled: bool,
    #[serde(default = "default_history_session_idle_minutes")]
    pub history_session_idle_minutes: u32,
    #[serde(default = "default_history_min_play_seconds")]
    pub history_min_play_seconds: u32,
    #[serde(default = "default_history_min_deck_volume")]
    pub history_min_deck_volume: f32,
    #[serde(default = "default_show_tooltips")]
    pub show_tooltips: bool,
    /// Deck VU meters between the mixer volume faders.
    #[serde(default)]
    pub mixer_meters: MixerMetersSetting,
    #[serde(default)]
    pub select_style: SelectStyleSetting,
    #[serde(default = "default_dim_played_tracks")]
    pub dim_played_tracks: bool,
    /// Stem cache codec: `opus` (default) or `flac`.
    #[serde(default = "default_stems_format")]
    pub stems_format: String,
    /// Offline separation model id (`htdemucs_mixxx_v1` | `scnet_int8_v1`).
    #[serde(default = "default_stems_model")]
    pub stems_model: String,
    /// SCNet segment overlap (`"50"` default | `"75"` high quality). A null,
    /// non-string or unrecognized value defaults only this field instead of
    /// rejecting the whole settings file.
    #[serde(
        default = "default_stems_scnet_overlap",
        deserialize_with = "deserialize_stems_scnet_overlap"
    )]
    pub stems_scnet_overlap: String,
    /// Live separation fallback for tracks without cached stems. Offline
    /// stems always take priority; quality is lower and it uses a CPU core.
    ///
    /// Gated when it is turned on: enabling requires a session benchmark at
    /// realtime with margin. A saved opt-in is honoured on later launches
    /// without re-running the probe.
    #[serde(default)]
    pub realtime_stems: bool,
    /// Live separation model id (`stemgenrt_v1` default, or `htdemucs_mixxx_v1`
    /// on desktop WebGPU builds).
    #[serde(
        default = "default_realtime_stems_model",
        deserialize_with = "deserialize_realtime_stems_model"
    )]
    pub realtime_stems_model: String,
    #[serde(default)]
    pub ui_language: UiLanguageSetting,
    /// App colour theme. `system` follows the host's light/dark preference.
    #[serde(default)]
    pub theme: ThemeSetting,
    /// Brand accent palette; only chrome re-tints, deck colours stay put.
    #[serde(default)]
    pub accent_palette: AccentPaletteSetting,
    /// Open the library as an overlay drawer instead of the docked panel.
    #[serde(default)]
    pub library_drawer_enabled: bool,
    /// Edge the drawer opens from.
    #[serde(default)]
    pub library_drawer_side: LibraryDrawerSideSetting,
    /// Where the deck waveforms sit: above the decks, below them, or in the
    /// middle of the deck row in place of the mixer.
    #[serde(default)]
    pub waveform_position: WaveformPositionSetting,
    /// Draw the deck waveforms at all (Settings → Layout).
    #[serde(default = "default_show_waveform")]
    pub show_waveform: bool,
    /// Show the channel strip between the decks (Settings → Layout). The decks
    /// themselves stay visible either way.
    #[serde(default = "default_show_mixer")]
    pub show_mixer: bool,
    /// Show the FX bar at the foot of the mixer pane (Settings → Layout).
    #[serde(default = "default_show_fx_bar")]
    pub show_fx_bar: bool,
    /// Show the crossfader at the foot of the mixer strip (Settings → Layout).
    #[serde(default = "default_show_crossfader")]
    pub show_crossfader: bool,
    #[serde(default)]
    pub analytics_enabled: bool,
    /// First-run setup finished or skipped. Fresh installs start `false`.
    #[serde(default)]
    pub onboarding_completed: bool,
}

#[cfg(feature = "stems")]
#[derive(Clone)]
struct RealtimeStemsProbe {
    generation: u64,
    // No measurement yet (or the measurement errored) blocks this model
    // until another run succeeds. No map entry means unmeasured this launch.
    capability: Option<RealtimeStemsCapability>,
}

#[flutter_rust_bridge::frb(ignore)]
#[derive(Clone)]
struct SettingsHost {
    configured: bool,
    persist_path: Option<PathBuf>,
    engine_config: EngineConfig,
    library_row_density: LibraryRowDensitySetting,
    library_row_fields: Vec<LibraryRowFieldSetting>,
    tag_write_back: bool,
    volume_normalizer_enabled: bool,
    target_lufs: f32,
    sampler_play_mode: SamplerPlayModeSetting,
    sampler_strip_route: SamplerStripRouteSetting,
    deck_default_sampler_bank_id: Vec<Option<String>>,
    default_top_jog_mode: JogModeSetting,
    default_outer_jog_mode: JogModeSetting,
    auto_cue: bool,
    cue_threshold_db: f32,
    waveform_display_mode: WaveformDisplayModeSetting,
    waveform_gain_eq_shaping: bool,
    track_end_warning: bool,
    track_end_warning_secs: u32,
    key_display_mode: KeyDisplayModeSetting,
    key_color_mode: KeyColorModeSetting,
    trusted_controller_device_ids: Vec<String>,
    always_switch_audio_device_ids: Vec<String>,
    controller_audio_override: Option<ControllerAudioOverride>,
    history_enabled: bool,
    history_session_idle_minutes: u32,
    history_min_play_seconds: u32,
    history_min_deck_volume: f32,
    show_tooltips: bool,
    mixer_meters: MixerMetersSetting,
    select_style: SelectStyleSetting,
    dim_played_tracks: bool,
    stems_format: String,
    stems_model: String,
    stems_scnet_overlap: String,
    realtime_stems: bool,
    realtime_stems_model: String,
    #[cfg(feature = "stems")]
    realtime_probes: HashMap<&'static str, RealtimeStemsProbe>,
    #[cfg(feature = "stems")]
    realtime_probe_generation: u64,
    ui_language: UiLanguageSetting,
    theme: ThemeSetting,
    accent_palette: AccentPaletteSetting,
    library_drawer_enabled: bool,
    library_drawer_side: LibraryDrawerSideSetting,
    waveform_position: WaveformPositionSetting,
    show_waveform: bool,
    show_mixer: bool,
    show_fx_bar: bool,
    show_crossfader: bool,
    analytics_enabled: bool,
    onboarding_completed: bool,
}

impl Default for SettingsHost {
    fn default() -> Self {
        Self {
            configured: false,
            persist_path: None,
            engine_config: default_engine_config(),
            library_row_density: LibraryRowDensitySetting::default(),
            library_row_fields: default_library_row_fields(),
            tag_write_back: false,
            volume_normalizer_enabled: true,
            target_lufs: TARGET_LUFS_DEFAULT,
            sampler_play_mode: SamplerPlayModeSetting::Oneshot,
            sampler_strip_route: SamplerStripRouteSetting::Before,
            deck_default_sampler_bank_id: vec![None, None],
            default_top_jog_mode: JogModeSetting::Vinyl,
            default_outer_jog_mode: JogModeSetting::PitchBend,
            waveform_display_mode: WaveformDisplayModeSetting::Rgb,
            waveform_gain_eq_shaping: default_waveform_gain_eq_shaping(),
            track_end_warning: default_track_end_warning(),
            track_end_warning_secs: default_track_end_warning_secs(),
            auto_cue: default_auto_cue(),
            cue_threshold_db: default_cue_threshold_db(),
            key_display_mode: KeyDisplayModeSetting::Musical,
            key_color_mode: KeyColorModeSetting::Off,
            trusted_controller_device_ids: Vec::new(),
            always_switch_audio_device_ids: Vec::new(),
            controller_audio_override: None,
            history_enabled: default_history_enabled(),
            history_session_idle_minutes: default_history_session_idle_minutes(),
            history_min_play_seconds: default_history_min_play_seconds(),
            history_min_deck_volume: default_history_min_deck_volume(),
            show_tooltips: default_show_tooltips(),
            mixer_meters: MixerMetersSetting::default(),
            select_style: SelectStyleSetting::default(),
            dim_played_tracks: default_dim_played_tracks(),
            stems_format: default_stems_format(),
            stems_model: default_stems_model(),
            stems_scnet_overlap: default_stems_scnet_overlap(),
            realtime_stems: false,
            realtime_stems_model: default_realtime_stems_model(),
            #[cfg(feature = "stems")]
            realtime_probes: HashMap::new(),
            #[cfg(feature = "stems")]
            realtime_probe_generation: 0,
            ui_language: UiLanguageSetting::default(),
            theme: ThemeSetting::default(),
            accent_palette: AccentPaletteSetting::default(),
            library_drawer_enabled: false,
            library_drawer_side: LibraryDrawerSideSetting::Bottom,
            waveform_position: WaveformPositionSetting::Top,
            show_waveform: default_show_waveform(),
            show_mixer: default_show_mixer(),
            show_fx_bar: default_show_fx_bar(),
            show_crossfader: default_show_crossfader(),
            analytics_enabled: false,
            onboarding_completed: false,
        }
    }
}

fn default_history_enabled() -> bool {
    true
}

fn default_history_session_idle_minutes() -> u32 {
    5
}

fn default_history_min_play_seconds() -> u32 {
    5
}

fn default_history_min_deck_volume() -> f32 {
    0.05
}

fn default_show_tooltips() -> bool {
    true
}

fn default_dim_played_tracks() -> bool {
    true
}

fn default_stems_format() -> String {
    "opus".into()
}

fn default_stems_model() -> String {
    library::DEFAULT_STEMS_MODEL.into()
}

fn default_stems_scnet_overlap() -> String {
    library::DEFAULT_SCNET_OVERLAP.into()
}

fn normalize_stems_scnet_overlap(v: &str) -> String {
    library::normalize_scnet_overlap(v.trim()).into()
}

fn deserialize_stems_scnet_overlap<'de, D>(deserializer: D) -> Result<String, D::Error>
where
    D: serde::Deserializer<'de>,
{
    use serde::Deserialize;

    let value = serde_json::Value::deserialize(deserializer)?;
    Ok(match value {
        serde_json::Value::String(raw) => normalize_stems_scnet_overlap(&raw),
        _ => default_stems_scnet_overlap(),
    })
}

fn normalize_stems_model(model: &str) -> String {
    let model = model.trim();
    // The catalog lives in the library crate so it stays available in builds
    // without the `stems` feature (no ONNX Runtime, e.g. Android x86_64).
    if library::STEM_MODELS.contains(&model) {
        model.into()
    } else {
        default_stems_model()
    }
}

fn normalize_stems_format(format: &str) -> String {
    match format.trim() {
        "flac" => "flac".into(),
        "aac" => "opus".into(), // not implemented yet
        _ => "opus".into(),
    }
}

fn default_master_bus_route() -> BusRouteSettings {
    BusRouteSettings {
        device_id: "default".into(),
        left_channel: 1,
        right_channel: 2,
        mode: BusChannelMode::Stereo,
        sample_rate: None,
    }
}

fn default_preview_bus_route() -> BusRouteSettings {
    BusRouteSettings {
        device_id: "default".into(),
        left_channel: 3,
        right_channel: 4,
        mode: BusChannelMode::Stereo,
        sample_rate: None,
    }
}

fn default_engine_config() -> EngineConfig {
    EngineConfig {
        backend: "cpal".into(),
        audio: Some(AudioConfig {
            resampler_quality: Some("medium".into()),
            sampler_strip_route: Some(SamplerStripRouteSetting::Before),
            default_tempo_range: Some(DEFAULT_TEMPO_RANGE),
            tempo_range_steps: Some(DEFAULT_TEMPO_RANGE_STEPS.to_vec()),
            default_key_lock: Some(false),
            vinyl_brake_pause: Some(false),
            vinyl_brake_stop_secs: Some(0.5),
            default_crossfader_curve: Some(bus_api::DEFAULT_CROSSFADER_CURVE_ID.to_string()),
            default_channel_fader_curve: None,
            default_tempo_curve: Some(bus_api::DEFAULT_TEMPO_CURVE_ID.to_string()),
            default_fx_level_curve: Some(bus_api::DEFAULT_FX_LEVEL_CURVE_ID.to_string()),
            crossfader_behavior: Some(bus_api::CrossfaderBehaviorSetting::default()),
            curve_library: Some(bus_api::CurveLibrarySpec::default()),
            fader_start: None,
        }),
        buses: vec![bus_config(
            MASTER_BUS_ID,
            "Master",
            &default_master_bus_route(),
        )],
        ..Default::default()
    }
}

/// Zod-style parse: reject invalid values, coerce recoverable ones.
fn parse_settings(mut settings: AppSettings) -> Result<AppSettings, String> {
    let (realtime_stems_model, clear_realtime_opt_in) =
        normalize_realtime_stems_model(&settings.realtime_stems_model);
    settings.realtime_stems_model = realtime_stems_model;
    if clear_realtime_opt_in {
        settings.realtime_stems = false;
    }
    let mut errors = Vec::new();
    if !matches!(settings.num_decks, 2 | 4) {
        errors.push("num_decks must be 2 or 4".into());
        settings.num_decks = default_num_decks();
    }

    if let Err(e) = validate_buffer_size(settings.buffer_size) {
        errors.push(e.to_string());
    }
    settings.resampler_quality =
        normalize_resampler_quality(Some(settings.resampler_quality.as_str())).to_string();

    if let Err(e) = parse_bus("master_bus", &settings.master_bus) {
        errors.push(e);
    }
    if let Err(e) = parse_bus("preview_bus", &settings.preview_bus) {
        errors.push(e);
    }
    if let Some(override_settings) = &settings.controller_audio_override {
        if override_settings.mapping_id.trim().is_empty() {
            errors.push("controller_audio_override.mapping_id must be non-empty".into());
        }
        if override_settings.output_device_id.trim().is_empty() {
            errors.push("controller_audio_override.output_device_id must be non-empty".into());
        }
        if override_settings.controller_label.trim().is_empty() {
            errors.push("controller_audio_override.controller_label must be non-empty".into());
        }
        if override_settings.master_overridden
            && override_settings.master_bus.device_id != override_settings.output_device_id
        {
            errors.push(
                "controller_audio_override.master_bus must target its output_device_id".into(),
            );
        }
        if override_settings.preview_overridden
            && override_settings.preview_bus.device_id != override_settings.output_device_id
        {
            errors.push(
                "controller_audio_override.preview_bus must target its output_device_id".into(),
            );
        }
        if let Err(e) = parse_bus(
            "controller_audio_override.master_bus",
            &override_settings.master_bus,
        ) {
            errors.push(e);
        }
        if let Err(e) = parse_bus(
            "controller_audio_override.preview_bus",
            &override_settings.preview_bus,
        ) {
            errors.push(e);
        }
    }

    if !settings.target_lufs.is_finite() {
        errors.push("target_lufs must be finite".into());
    } else if !(TARGET_LUFS_MIN..=TARGET_LUFS_MAX).contains(&settings.target_lufs) {
        errors.push(format!(
            "target_lufs must be between {TARGET_LUFS_MIN} and {TARGET_LUFS_MAX}"
        ));
    }

    if !settings.default_tempo_range.is_finite() || settings.default_tempo_range <= 0.0 {
        errors.push("default_tempo_range must be finite and > 0".into());
    }
    settings
        .tempo_range_steps
        .retain(|step| step.is_finite() && *step > 0.0);
    if settings.tempo_range_steps.is_empty() {
        errors.push("tempo_range_steps must contain at least one finite > 0 step".into());
    }
    settings.vinyl_brake_stop_secs = if settings.vinyl_brake_stop_secs.is_finite() {
        settings.vinyl_brake_stop_secs.clamp(0.05, 3.0)
    } else {
        0.5
    };
    let threshold_pct = settings.fader_start_threshold_pct;
    settings.fader_start_threshold_pct = threshold_pct.clamp(1, 20);
    if settings.fader_start_threshold_pct != threshold_pct {
        tracing::warn!(
            requested = threshold_pct,
            clamped = settings.fader_start_threshold_pct,
            "fader_start_threshold_pct must be between 1 and 20; clamped setting"
        );
    }

    if !settings.cue_threshold_db.is_finite() {
        errors.push("cue_threshold_db must be finite".into());
    } else if !(CUE_THRESHOLD_DB_MIN..=CUE_THRESHOLD_DB_MAX).contains(&settings.cue_threshold_db) {
        errors.push(format!(
            "cue_threshold_db must be between {CUE_THRESHOLD_DB_MIN} and {CUE_THRESHOLD_DB_MAX}"
        ));
    }

    let mut banks = settings.deck_default_sampler_bank_id;
    let num_decks = usize::from(settings.num_decks);
    banks.resize(num_decks, None);
    banks.truncate(num_decks);
    settings.deck_default_sampler_bank_id = banks
        .into_iter()
        .map(|id| match id {
            Some(s) if s.trim().is_empty() => None,
            other => other,
        })
        .collect();

    if settings.history_session_idle_minutes == 0 {
        errors.push("history_session_idle_minutes must be > 0".into());
    }
    if settings.history_min_play_seconds == 0 {
        errors.push("history_min_play_seconds must be > 0".into());
    }
    if !settings.history_min_deck_volume.is_finite()
        || !(0.0..=1.0).contains(&settings.history_min_deck_volume)
    {
        errors.push("history_min_deck_volume must be between 0 and 1".into());
    }

    // Keep the window inside the slider's range rather than reject, so a
    // hand-edited settings file still loads.
    settings.track_end_warning_secs = settings
        .track_end_warning_secs
        .clamp(TRACK_END_WARNING_SECS_MIN, TRACK_END_WARNING_SECS_MAX);

    settings.stems_format = normalize_stems_format(&settings.stems_format);
    settings.stems_model = normalize_stems_model(&settings.stems_model);
    settings.stems_scnet_overlap = normalize_stems_scnet_overlap(&settings.stems_scnet_overlap);

    // Preset aliases ("Constant Power") are accepted on the way in but always
    // stored as canonical snake_case. An unknown id is coerced to the equal-power
    // default (like a retired stem model), so a stale settings file still loads.
    let requested = settings.default_crossfader_curve.trim().to_string();
    let canonical = engine_core::curve_presets::canonical_id(&requested).map(str::to_string);
    let known_custom = settings
        .curve_library
        .groups
        .iter()
        .any(|group| group.id == requested)
        || settings
            .curve_library
            .sets
            .iter()
            .any(|set| set.id == requested);
    settings.default_crossfader_curve = match canonical {
        Some(id) => id,
        None if known_custom => requested,
        None => default_crossfader_curve(),
    };
    let requested_tempo = settings.default_tempo_curve.trim().to_string();
    settings.default_tempo_curve = if requested_tempo.is_empty()
        || requested_tempo.eq_ignore_ascii_case(bus_api::DEFAULT_TEMPO_CURVE_ID)
    {
        default_tempo_curve()
    } else {
        requested_tempo
    };
    let requested_fx_level = settings.default_fx_level_curve.trim().to_string();
    settings.default_fx_level_curve = if requested_fx_level.is_empty()
        || requested_fx_level.eq_ignore_ascii_case(bus_api::DEFAULT_FX_LEVEL_CURVE_ID)
    {
        default_fx_level_curve()
    } else {
        requested_fx_level
    };
    if let Err(error) = engine_core::library_from_spec(&settings.curve_library) {
        errors.push(format!("curve_library: {error}"));
    }

    // The preference list drives auto-switch; duplicates add no meaning.
    let mut audio_ids = std::collections::HashSet::new();
    settings
        .always_switch_audio_device_ids
        .retain(|id| !id.trim().is_empty() && audio_ids.insert(id.clone()));

    // Order is the user's priority, so keep the first occurrence of each field.
    // An empty list is a real choice (no metadata pills), not a broken value.
    let mut seen = Vec::with_capacity(settings.library_row_fields.len());
    settings.library_row_fields.retain(|field| {
        if seen.contains(field) {
            false
        } else {
            seen.push(*field);
            true
        }
    });

    if errors.is_empty() {
        Ok(settings)
    } else {
        Err(errors.join("; "))
    }
}

fn parse_bus(field: &str, route: &BusRouteSettings) -> Result<(), String> {
    if route.device_id.trim().is_empty() {
        return Err(format!("{field}.device_id must not be empty"));
    }
    if route.sample_rate == Some(0) {
        return Err(format!("{field}.sample_rate must be > 0"));
    }
    match route.mode {
        BusChannelMode::Mono => {
            if route.left_channel == 0 {
                return Err(format!("{field}.left_channel must be 1-based"));
            }
        }
        BusChannelMode::Stereo => {
            if route.left_channel == 0 || route.right_channel == 0 {
                return Err(format!("{field} channels must be 1-based"));
            }
            if route.left_channel == route.right_channel {
                return Err(format!("{field} left and right channels must be distinct"));
            }
        }
    }
    Ok(())
}

fn bus_route_from_config(bus: &BusConfig) -> BusRouteSettings {
    BusRouteSettings {
        device_id: bus.device.as_str().to_string(),
        left_channel: bus.channels.left,
        right_channel: bus.channels.right,
        mode: match bus.channels.mode {
            ChannelMode::Mono => BusChannelMode::Mono,
            ChannelMode::Stereo => BusChannelMode::Stereo,
        },
        sample_rate: bus.sample_rate,
    }
}

fn channel_mapping_from_route(route: &BusRouteSettings) -> ChannelMapping {
    match route.mode {
        BusChannelMode::Mono => ChannelMapping::mono(route.left_channel),
        BusChannelMode::Stereo => ChannelMapping::stereo(route.left_channel, route.right_channel),
    }
}

fn bus_config(id: &str, name: &str, route: &BusRouteSettings) -> BusConfig {
    BusConfig::new(
        BusId::new(id),
        name.to_string(),
        DeviceId::new(route.device_id.clone()),
        channel_mapping_from_route(route),
    )
    .with_sample_rate(route.sample_rate)
}

fn buses_from_settings(settings: &AppSettings) -> Vec<BusConfig> {
    let mut buses = vec![bus_config(MASTER_BUS_ID, "Master", &settings.master_bus)];
    if settings.preview_enabled {
        buses.push(bus_config(PREVIEW_BUS_ID, "Preview", &settings.preview_bus));
    }
    buses
}

fn settings_from_host(host: &SettingsHost) -> AppSettings {
    let config = &host.engine_config;
    let audio = config.audio.as_ref();
    let master_bus = config
        .buses
        .iter()
        .find(|bus| bus.id.as_str() == MASTER_BUS_ID)
        .map(bus_route_from_config)
        .unwrap_or_else(default_master_bus_route);
    let preview_bus_config = config
        .buses
        .iter()
        .find(|bus| bus.id.as_str() == PREVIEW_BUS_ID);
    AppSettings {
        buffer_size: config.buffer_size,
        resampler_quality: normalize_resampler_quality(
            audio.and_then(|a| a.resampler_quality.as_deref()),
        )
        .to_string(),
        master_bus,
        // Report the live state so the Settings switch reflects the controller
        // override; the saved config keeps its own preview flag.
        preview_enabled: preview_bus_config.is_some()
            || host
                .controller_audio_override
                .as_ref()
                .is_some_and(|override_settings| override_settings.preview_overridden),
        preview_bus: preview_bus_config
            .map(bus_route_from_config)
            .unwrap_or_else(default_preview_bus_route),
        analysis_duration: config.analysis_duration.into(),
        library_row_density: host.library_row_density,
        library_row_fields: host.library_row_fields.clone(),
        tag_write_back: host.tag_write_back,
        volume_normalizer_enabled: host.volume_normalizer_enabled,
        target_lufs: host.target_lufs,
        sampler_play_mode: host.sampler_play_mode,
        sampler_strip_route: host.sampler_strip_route.into(),
        num_decks: config.num_decks as u8,
        deck_default_sampler_bank_id: host.deck_default_sampler_bank_id.clone(),
        default_top_jog_mode: host.default_top_jog_mode,
        default_outer_jog_mode: host.default_outer_jog_mode,
        auto_cue: host.auto_cue,
        cue_threshold_db: host.cue_threshold_db,
        default_tempo_range: config.default_tempo_range(),
        tempo_range_steps: config.tempo_range_steps(),
        default_tempo_curve: config.default_tempo_curve(),
        default_fx_level_curve: config.default_fx_level_curve(),
        default_crossfader_curve: config.default_crossfader_curve(),
        crossfader_behavior: config.crossfader_behavior(),
        curve_library: config.curve_library(),
        default_key_lock: config.default_key_lock(),
        vinyl_brake_pause: config.vinyl_brake_pause(),
        vinyl_brake_stop_secs: config.vinyl_brake_stop_secs(),
        fader_start_enabled: config.fader_start().enabled,
        fader_start_threshold_pct: config.fader_start().threshold_pct,
        fader_start_on_non_zero: config.fader_start().on_non_zero.into(),
        fader_start_on_zero: config.fader_start().on_zero.into(),
        waveform_display_mode: host.waveform_display_mode,
        waveform_gain_eq_shaping: host.waveform_gain_eq_shaping,
        track_end_warning: host.track_end_warning,
        track_end_warning_secs: host.track_end_warning_secs,
        key_display_mode: host.key_display_mode,
        key_color_mode: host.key_color_mode,
        trusted_controller_device_ids: host.trusted_controller_device_ids.clone(),
        always_switch_audio_device_ids: host.always_switch_audio_device_ids.clone(),
        controller_audio_override: host.controller_audio_override.clone(),
        history_enabled: host.history_enabled,
        history_session_idle_minutes: host.history_session_idle_minutes,
        history_min_play_seconds: host.history_min_play_seconds,
        history_min_deck_volume: host.history_min_deck_volume,
        show_tooltips: host.show_tooltips,
        mixer_meters: host.mixer_meters,
        select_style: host.select_style,
        dim_played_tracks: host.dim_played_tracks,
        stems_format: host.stems_format.clone(),
        stems_model: host.stems_model.clone(),
        stems_scnet_overlap: host.stems_scnet_overlap.clone(),
        realtime_stems: host.realtime_stems,
        realtime_stems_model: host.realtime_stems_model.clone(),
        ui_language: host.ui_language,
        theme: host.theme,
        accent_palette: host.accent_palette,
        library_drawer_enabled: host.library_drawer_enabled,
        library_drawer_side: host.library_drawer_side,
        waveform_position: host.waveform_position,
        show_waveform: host.show_waveform,
        show_mixer: host.show_mixer,
        show_fx_bar: host.show_fx_bar,
        show_crossfader: host.show_crossfader,
        analytics_enabled: host.analytics_enabled,
        onboarding_completed: host.onboarding_completed,
    }
}

fn apply_to_host(host: &mut SettingsHost, settings: AppSettings) -> Result<(), String> {
    let settings = parse_settings(settings)?;
    let mut config = host.engine_config.clone();
    config.num_decks = usize::from(settings.num_decks);
    config.buses = buses_from_settings(&settings);
    config.buffer_size = settings.buffer_size;
    config.analysis_duration = settings.analysis_duration.into();
    // The GUI does not edit the channel-fader curve yet; keep a headless or
    // hand-edited value instead of dropping it on every settings save.
    let default_channel_fader_curve = config
        .audio
        .as_ref()
        .and_then(|audio| audio.default_channel_fader_curve.clone());
    config.audio = Some(AudioConfig {
        resampler_quality: Some(settings.resampler_quality.clone()),
        sampler_strip_route: Some(settings.sampler_strip_route.into()),
        default_tempo_range: Some(settings.default_tempo_range),
        tempo_range_steps: Some(settings.tempo_range_steps.clone()),
        default_key_lock: Some(settings.default_key_lock),
        vinyl_brake_pause: Some(settings.vinyl_brake_pause),
        vinyl_brake_stop_secs: Some(settings.vinyl_brake_stop_secs),
        default_crossfader_curve: Some(settings.default_crossfader_curve.clone()),
        default_channel_fader_curve,
        default_tempo_curve: Some(settings.default_tempo_curve.clone()),
        default_fx_level_curve: Some(settings.default_fx_level_curve.clone()),
        crossfader_behavior: Some(settings.crossfader_behavior),
        curve_library: Some(settings.curve_library.clone()),
        // parse_settings already normalized this threshold and logged any coercion.
        fader_start: Some(FaderStartConfig {
            enabled: settings.fader_start_enabled,
            threshold_pct: settings.fader_start_threshold_pct,
            on_non_zero: settings.fader_start_on_non_zero.into(),
            on_zero: settings.fader_start_on_zero.into(),
        }),
    });
    config.validate().bridge()?;
    host.engine_config = config;
    host.library_row_density = settings.library_row_density;
    host.library_row_fields = settings.library_row_fields;
    host.tag_write_back = settings.tag_write_back;
    host.volume_normalizer_enabled = settings.volume_normalizer_enabled;
    host.target_lufs = settings.target_lufs;
    host.sampler_play_mode = settings.sampler_play_mode;
    host.sampler_strip_route = settings.sampler_strip_route.into();
    host.deck_default_sampler_bank_id = settings.deck_default_sampler_bank_id;
    host.default_top_jog_mode = settings.default_top_jog_mode;
    host.default_outer_jog_mode = settings.default_outer_jog_mode;
    host.auto_cue = settings.auto_cue;
    host.cue_threshold_db = settings.cue_threshold_db;
    host.waveform_display_mode = settings.waveform_display_mode;
    host.waveform_gain_eq_shaping = settings.waveform_gain_eq_shaping;
    host.track_end_warning = settings.track_end_warning;
    host.track_end_warning_secs = settings.track_end_warning_secs;
    host.key_display_mode = settings.key_display_mode;
    host.key_color_mode = settings.key_color_mode;
    host.trusted_controller_device_ids = settings.trusted_controller_device_ids;
    host.always_switch_audio_device_ids = settings.always_switch_audio_device_ids;
    // The Flutter draft carries the live override, including buses the user
    // edited back to their saved route; applying it keeps the engine and the
    // badge in step. The field itself is never serialized.
    host.controller_audio_override = settings.controller_audio_override;
    host.history_enabled = settings.history_enabled;
    host.history_session_idle_minutes = settings.history_session_idle_minutes;
    host.history_min_play_seconds = settings.history_min_play_seconds;
    host.history_min_deck_volume = settings.history_min_deck_volume;
    host.show_tooltips = settings.show_tooltips;
    host.mixer_meters = settings.mixer_meters;
    host.select_style = settings.select_style;
    host.dim_played_tracks = settings.dim_played_tracks;
    host.stems_format = settings.stems_format;
    host.stems_model = settings.stems_model;
    host.stems_scnet_overlap = settings.stems_scnet_overlap;
    // The opt-in is a preference. It is gated when it is turned on
    // (`save_settings`), not on every load, so a restart keeps the feature on
    // without prompting for another benchmark.
    host.realtime_stems = settings.realtime_stems;
    host.realtime_stems_model = settings.realtime_stems_model;
    host.ui_language = settings.ui_language;
    host.theme = settings.theme;
    host.accent_palette = settings.accent_palette;
    host.library_drawer_enabled = settings.library_drawer_enabled;
    host.analytics_enabled = settings.analytics_enabled;
    host.onboarding_completed = settings.onboarding_completed;
    host.library_drawer_side = settings.library_drawer_side;
    host.waveform_position = settings.waveform_position;
    host.show_waveform = settings.show_waveform;
    host.show_mixer = settings.show_mixer;
    host.show_fx_bar = settings.show_fx_bar;
    host.show_crossfader = settings.show_crossfader;
    if !settings.preview_enabled {
        if let Some(override_settings) = &mut host.controller_audio_override {
            override_settings.preview_overridden = false;
        }
    }
    host.configured = true;
    Ok(())
}

fn load_host(path: &Path) -> SettingsHost {
    let mut host = SettingsHost {
        persist_path: Some(path.to_path_buf()),
        ..SettingsHost::default()
    };
    if let Some(settings) = read_settings_file(path) {
        let _ = apply_to_host(&mut host, settings);
    }
    host
}

fn bind_persist_path(host: &mut SettingsHost, path: PathBuf) {
    if host.persist_path.is_some() {
        return;
    }
    host.persist_path = Some(path.clone());
    if !host.configured {
        if let Some(settings) = read_settings_file(&path) {
            let _ = apply_to_host(host, settings);
        }
    }
}

fn read_settings_file(path: &Path) -> Option<AppSettings> {
    let bytes = std::fs::read(path).ok()?;
    let value: serde_json::Value = serde_json::from_slice(&bytes).ok()?;

    // A file written before the move has no per-bus rate key; one written after it
    // always has it (serialised, possibly null). Judging that per file keeps a
    // retired global from overwriting a route the new format already stored, while
    // still migrating genuinely old files.
    let structured_buses = ["master_bus", "preview_bus"].iter().any(|bus| {
        value
            .get(bus)
            .is_some_and(|route| route.get("sample_rate").is_some())
    });

    let legacy_sample_rate = value
        .get("sample_rate")
        .and_then(serde_json::Value::as_u64)
        .and_then(|rate| u32::try_from(rate).ok());

    let has_meter_mode = value.get("mixer_meters").is_some();
    let legacy_show_meters = value
        .get("show_mixer_meters")
        .and_then(serde_json::Value::as_bool);
    let legacy_meters_mono = value
        .get("mixer_meters_mono")
        .and_then(serde_json::Value::as_bool);

    let mut settings: AppSettings = serde_json::from_value(value).ok()?;

    // `show_mixer_meters` + `mixer_meters_mono` collapsed into one mode. Only a
    // file written before the collapse carries the pair, so the new key wins.
    if !has_meter_mode {
        if let Some(show) = legacy_show_meters {
            settings.mixer_meters = match (show, legacy_meters_mono) {
                (false, _) => MixerMetersSetting::None,
                (true, Some(false)) => MixerMetersSetting::Stereo,
                (true, _) => MixerMetersSetting::Mono,
            };
        }
    }

    if structured_buses {
        return Some(settings);
    }

    // `sample_rate` used to be app-wide. 48000 was the built-in default and was
    // written even when never chosen, so migrating it would pin every existing
    // install to 48 kHz — the behaviour this change removes. Any other value was a
    // real choice, kept on the master bus only: the old global described the
    // engine's stream, and the preview bus may sit on a device that cannot run it.
    if let Some(rate) =
        legacy_sample_rate.filter(|rate| *rate > 0 && *rate != LEGACY_DEFAULT_SAMPLE_RATE)
    {
        settings.master_bus.sample_rate = Some(rate);
    }
    Some(settings)
}

fn write_settings_file(path: &Path, settings: &AppSettings) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).bridge()?;
    }
    let json = serde_json::to_vec_pretty(settings).bridge()?;
    let mut tmp = path.as_os_str().to_os_string();
    tmp.push(".tmp");
    let tmp = PathBuf::from(tmp);
    std::fs::write(&tmp, json).bridge()?;
    std::fs::rename(&tmp, path).bridge()?;
    Ok(())
}

fn normalizer_target(enabled: bool, target_lufs: f32) -> Option<f32> {
    enabled.then_some(target_lufs)
}

/// Engine config for [`EngineTransport::start`] / restart.
///
/// The saved `engine_config` remains the base; a live controller override
/// replaces only the buses it owns, so clearing it needs no disk write.
pub(crate) fn settings_engine_config() -> Result<EngineConfig, String> {
    let host = shared_host();
    let host = host.lock().bridge()?;
    Ok(effective_engine_config(&host))
}

fn effective_engine_config(host: &SettingsHost) -> EngineConfig {
    let Some(override_settings) = &host.controller_audio_override else {
        return host.engine_config.clone();
    };
    let mut config = host.engine_config.clone();
    if override_settings.master_overridden {
        replace_bus(
            &mut config.buses,
            MASTER_BUS_ID,
            "Master",
            &override_settings.master_bus,
        );
    }
    if override_settings.preview_overridden {
        // A mapping's headphone route intentionally owns the preview bus even
        // when the saved config had preview disabled.
        replace_bus(
            &mut config.buses,
            PREVIEW_BUS_ID,
            "Preview",
            &override_settings.preview_bus,
        );
    }
    config
}

fn replace_bus(buses: &mut Vec<BusConfig>, id: &str, name: &str, route: &BusRouteSettings) {
    let replacement = bus_config(id, name, route);
    if let Some(position) = buses.iter().position(|bus| bus.id.as_str() == id) {
        buses[position] = replacement;
    } else {
        // A controller's headphone route can intentionally turn on a preview
        // bus that the saved config had disabled, so an absent bus is valid.
        buses.push(replacement);
    }
}

/// Whether the opt-in live StemgenRT filter is on for this session.
///
/// Defaults to `false`; a poisoned host lock is treated as disabled so the
/// audio/load path never starts live separation unexpectedly. The opt-in is
/// gated when it is turned on (`save_settings`); once saved it is honoured on
/// later launches without re-running the benchmark.
/// Auto Cue preference for deck loads; a poisoned lock falls back to on.
pub(crate) fn settings_auto_cue() -> bool {
    let host = shared_host();
    host.lock().map(|host| host.auto_cue).unwrap_or(true)
}

/// Cue-detection threshold (dBFS), clamped to the settings range.
pub(crate) fn settings_cue_threshold_db() -> f32 {
    let host = shared_host();
    let value = host
        .lock()
        .map(|host| host.cue_threshold_db)
        .unwrap_or_else(|_| default_cue_threshold_db());
    if value.is_finite() {
        value.clamp(CUE_THRESHOLD_DB_MIN, CUE_THRESHOLD_DB_MAX)
    } else {
        default_cue_threshold_db()
    }
}

/// The effective live model, from one snapshot of the saved opt-in, selected
/// model and latest verdict for that model. An unmeasured opt-in still applies.
#[cfg(feature = "stems")]
pub(crate) fn settings_live_realtime_stems_model() -> Option<&'static str> {
    shared_host().lock().ok()?.live_realtime_stems_model()
}

#[cfg(feature = "stems")]
pub(crate) fn invalidate_realtime_stems_capabilities() -> Result<(), String> {
    shared_host().lock().bridge()?.realtime_probes.clear();
    Ok(())
}

#[cfg(feature = "stems")]
impl SettingsHost {
    fn live_realtime_stems_model(&self) -> Option<&'static str> {
        if !self.realtime_stems {
            return None;
        }
        let model = supported_realtime_stems_model(&self.realtime_stems_model)?;
        if self.realtime_probes.get(model).is_some_and(|probe| {
            !probe
                .capability
                .as_ref()
                .is_some_and(|result| result.allows_for(model))
        }) {
            return None;
        }
        Some(model)
    }

    fn realtime_capability_for(&self, model: &str) -> Option<&RealtimeStemsCapability> {
        self.realtime_probes.get(model)?.capability.as_ref()
    }

    fn begin_realtime_probe(&mut self, model: &'static str) -> u64 {
        self.realtime_probe_generation += 1;
        let generation = self.realtime_probe_generation;
        self.realtime_probes.insert(
            model,
            RealtimeStemsProbe {
                generation,
                capability: None,
            },
        );
        generation
    }

    fn finish_realtime_probe(
        &mut self,
        model: &str,
        generation: u64,
        capability: &RealtimeStemsCapability,
    ) -> Result<(), String> {
        let probe = self
            .realtime_probes
            .get_mut(model)
            .filter(|probe| probe.generation == generation)
            .ok_or_else(|| "Realtime Stems benchmark was superseded".to_string())?;
        probe.capability = Some(capability.clone());
        Ok(())
    }
}

pub(crate) fn settings_host_runtime() -> Result<(Option<f32>, JogMode, JogMode), String> {
    let host = shared_host();
    let host = host.lock().bridge()?;
    Ok((
        normalizer_target(host.volume_normalizer_enabled, host.target_lufs),
        host.default_top_jog_mode.into(),
        host.default_outer_jog_mode.into(),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn controller_route(left: u16, right: u16) -> BusRouteSettings {
        BusRouteSettings {
            device_id: "cpal:ddj".into(),
            left_channel: left,
            right_channel: right,
            mode: BusChannelMode::Stereo,
            sample_rate: None,
        }
    }

    fn controller_override(
        mapping_id: &str,
        master_overridden: bool,
        preview_overridden: bool,
    ) -> ControllerAudioOverride {
        ControllerAudioOverride {
            mapping_id: mapping_id.into(),
            controller_label: "DDJ-400".into(),
            output_device_id: "cpal:ddj".into(),
            master_overridden,
            master_bus: if master_overridden {
                controller_route(1, 2)
            } else {
                default_master_bus_route()
            },
            preview_overridden,
            preview_bus: if preview_overridden {
                controller_route(3, 4)
            } else {
                default_preview_bus_route()
            },
        }
    }

    fn sample_settings() -> AppSettings {
        settings_from_host(&SettingsHost::default())
    }

    fn test_capability(model: &str, allowed: bool) -> RealtimeStemsCapability {
        RealtimeStemsCapability {
            model: model.to_string(),
            ep: "cpu".to_string(),
            avg_unit_ms: 1.0,
            realtime: if allowed { 1.5 } else { 0.5 },
            units: 100,
            model_sha: "model-sha".into(),
            allowed,
        }
    }

    #[test]
    fn progress_filter_forwards_block_granular_callbacks_when_crossing_tenths() {
        // 8-hop blocks: report whenever the completed fraction crosses a tenth
        // of the total, and completion always reports.
        let callbacks = [8u32, 16, 24, 32, 40, 48, 56, 64, 72, 80, 88, 96, 104, 112];
        let mut last = 0u32;
        let mut reported = Vec::new();
        for completed in callbacks {
            if should_report_progress(completed, 112, last) {
                reported.push(completed);
                last = completed;
            }
        }
        assert_eq!(reported, vec![16, 24, 40, 48, 56, 72, 80, 96, 104, 112]);
        assert!(should_report_progress(8, 8, 0));
        assert!(!should_report_progress(8, 112, 0));
        assert!(should_report_progress(12, 112, 0));
    }

    #[test]
    fn progress_filter_scales_to_small_and_hundred_unit_totals() {
        let collect = |total: u32, callbacks: &[u32]| {
            let mut last = 0u32;
            let mut reported = Vec::new();
            for &completed in callbacks {
                if should_report_progress(completed, total, last) {
                    reported.push(completed);
                    last = completed;
                }
            }
            reported
        };
        // Four stride windows each cross their own tenth, so every one is
        // forwarded instead of only completion.
        assert_eq!(collect(4, &[1, 2, 3, 4]), vec![1, 2, 3, 4]);
        // 100-unit totals report each tenth and always land on completion.
        assert_eq!(
            collect(100, &[10, 20, 30, 40, 50, 60, 70, 80, 90, 100]),
            vec![10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
        );
        // Intermediate values inside one tenth are coalesced; a crossing and
        // completion still forward.
        assert!(!should_report_progress(19, 100, 10));
        assert!(should_report_progress(20, 100, 10));
        assert!(should_report_progress(4, 4, 3));
    }

    /// `sample_settings()` as JSON with one key removed, for default-value
    /// tests on files written by older builds.
    fn settings_without_key(key: &str) -> serde_json::Value {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value.as_object_mut().expect("object").remove(key);
        value
    }

    /// A file from the two-flag era: no `mixer_meters`, but both legacy keys.
    fn write_legacy_meter_file(path: &Path, show: bool, mono: bool) {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.remove("mixer_meters");
        object.insert("show_mixer_meters".into(), show.into());
        object.insert("mixer_meters_mono".into(), mono.into());
        std::fs::write(path, serde_json::to_vec(&value).expect("write")).expect("disk");
    }

    #[test]
    fn default_settings_round_trip() {
        let parsed = parse_settings(sample_settings()).expect("defaults parse");
        // Fresh installs follow the device's mix rate rather than pinning one.
        assert_eq!(parsed.master_bus.sample_rate, None);
        assert_eq!(parsed.preview_bus.sample_rate, None);
        assert!(parsed.volume_normalizer_enabled);
        assert_eq!(
            parsed.waveform_display_mode,
            WaveformDisplayModeSetting::Rgb
        );
        assert_eq!(parsed.key_display_mode, KeyDisplayModeSetting::Musical);
        assert_eq!(parsed.key_color_mode, KeyColorModeSetting::Off);
        assert!(parsed.trusted_controller_device_ids.is_empty());
        assert!(parsed.show_tooltips);
        assert_eq!(parsed.mixer_meters, MixerMetersSetting::Mono);
        assert_eq!(parsed.stems_format, "opus");
        assert_eq!(parsed.stems_model, library::DEFAULT_STEMS_MODEL);
        assert_eq!(parsed.stems_scnet_overlap, library::DEFAULT_SCNET_OVERLAP);
        assert!(!parsed.realtime_stems);
        assert_eq!(parsed.realtime_stems_model, REALTIME_STEMS_MODEL_STEMGENRT);
        assert!(parsed.waveform_gain_eq_shaping);
    }

    #[test]
    fn controller_audio_override_is_not_written_to_disk() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let base = sample_settings();
        let mut settings = base.clone();
        settings.controller_audio_override = Some(controller_override("ddj-400", true, true));

        write_settings_file(&path, &settings).expect("write");
        let json: serde_json::Value =
            serde_json::from_slice(&std::fs::read(&path).expect("read")).expect("json");
        assert!(
            json.get("controller_audio_override").is_none(),
            "runtime override must never reach disk"
        );

        // The saved routes are untouched, and a restart has no override.
        let restored = settings_from_host(&load_host(&path));
        assert_eq!(restored.controller_audio_override, None);
        assert_eq!(restored.master_bus, base.master_bus);
    }

    #[test]
    fn controller_audio_override_affects_the_effective_engine_config() {
        let host = SettingsHost {
            controller_audio_override: Some(controller_override("ddj-400", true, false)),
            ..Default::default()
        };
        let effective = effective_engine_config(&host);
        let master = effective
            .buses
            .iter()
            .find(|bus| bus.id.as_str() == MASTER_BUS_ID)
            .expect("master bus");
        assert_eq!(master.device.as_str(), "cpal:ddj");
        // The saved base config stays on its device.
        let saved_master = host
            .engine_config
            .buses
            .iter()
            .find(|bus| bus.id.as_str() == MASTER_BUS_ID)
            .expect("saved master bus");
        assert_eq!(saved_master.device.as_str(), "default");
    }

    #[test]
    fn settings_save_can_clear_the_runtime_override() {
        let mut host = SettingsHost {
            controller_audio_override: Some(controller_override("ddj-400", true, true)),
            ..Default::default()
        };
        let mut settings = settings_from_host(&host);
        assert!(settings.controller_audio_override.is_some());
        settings.controller_audio_override = None;
        apply_to_host(&mut host, settings).expect("clear override");
        assert!(host.controller_audio_override.is_none());
    }

    #[test]
    fn preview_override_adds_a_disabled_preview_bus() {
        let host = SettingsHost {
            controller_audio_override: Some(controller_override("ddj-400", false, true)),
            ..Default::default()
        };
        let effective = effective_engine_config(&host);
        let preview = effective
            .buses
            .iter()
            .find(|bus| bus.id.as_str() == PREVIEW_BUS_ID)
            .expect("preview bus is created");
        assert_eq!(preview.device.as_str(), "cpal:ddj");
    }

    #[test]
    fn unrelated_save_keeps_the_preview_override() {
        let mut host = SettingsHost {
            controller_audio_override: Some(controller_override("ddj-400", false, true)),
            ..Default::default()
        };
        let mut settings = settings_from_host(&host);
        assert!(settings.preview_enabled, "preview reports the live state");
        settings.buffer_size = 1024;
        apply_to_host(&mut host, settings).expect("unrelated save");
        assert!(
            host.controller_audio_override
                .expect("override kept")
                .preview_overridden
        );
    }

    #[test]
    fn always_switch_audio_device_ids_are_deduped() {
        let mut settings = sample_settings();
        settings.always_switch_audio_device_ids = vec![
            "pioneer.ddj-400".into(),
            " ".into(),
            "pioneer.ddj-400".into(),
        ];
        let parsed = parse_settings(settings).expect("parse");
        assert_eq!(
            parsed.always_switch_audio_device_ids,
            vec!["pioneer.ddj-400".to_string()]
        );
    }

    #[test]
    fn clear_controller_audio_override_only_clears_its_owner() {
        let dir = tempfile::tempdir().expect("tempdir");
        let transport = SettingsTransport::open_at(&dir.path().join("settings.json"));
        let override_settings = controller_override("ddj-400", true, false);
        transport
            .set_controller_audio_override(Some(override_settings))
            .expect("set override");

        let kept = transport
            .clear_controller_audio_override("other".into())
            .expect("clear other");
        assert!(kept.controller_audio_override.is_some());

        let cleared = transport
            .clear_controller_audio_override("ddj-400".into())
            .expect("clear owner");
        assert!(cleared.controller_audio_override.is_none());
    }

    #[test]
    fn controller_audio_override_rejects_empty_mapping_id() {
        let mut settings = sample_settings();
        settings.controller_audio_override = Some(controller_override(" ", true, false));
        assert!(parse_settings(settings).is_err());
    }

    #[test]
    fn deck_profile_and_sampler_defaults_round_trip() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.num_decks = 4;
        settings.deck_default_sampler_bank_id =
            vec![Some("a".into()), None, Some("c".into()), Some("d".into())];
        write_settings_file(&path, &settings).expect("write");

        let restored = settings_from_host(&load_host(&path));
        assert_eq!(restored.num_decks, 4);
        assert_eq!(
            restored.deck_default_sampler_bank_id,
            [Some("a".into()), None, Some("c".into()), Some("d".into())]
        );
    }

    #[test]
    fn missing_deck_profile_defaults_to_two_decks() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value.as_object_mut().expect("object").remove("num_decks");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(settings.num_decks, 2);
    }

    #[test]
    fn settings_reject_unsupported_deck_counts() {
        let mut settings = sample_settings();
        settings.num_decks = 3;
        assert!(parse_settings(settings).unwrap_err().contains("num_decks"));
    }

    #[test]
    fn legacy_backend_key_loads_and_is_dropped_on_save() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .insert("backend".into(), serde_json::json!("cpal"));
        std::fs::write(&path, serde_json::to_vec_pretty(&value).expect("encode"))
            .expect("write legacy settings");

        let host = load_host(&path);
        assert!(host.configured);
        assert_eq!(settings_from_host(&host).master_bus.sample_rate, None);

        write_settings_file(&path, &settings_from_host(&host)).expect("save");
        let text = std::fs::read_to_string(&path).expect("read");
        assert!(
            !text.contains("\"backend\""),
            "saved settings must drop the retired backend key: {text}"
        );
        let reloaded: AppSettings = serde_json::from_str(&text).expect("reload");
        assert_eq!(reloaded.master_bus.sample_rate, None);
    }

    #[test]
    fn settings_file_cannot_select_the_null_backend() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .insert("backend".into(), serde_json::json!("null"));
        std::fs::write(&path, serde_json::to_vec_pretty(&value).expect("encode"))
            .expect("write legacy settings");

        let host = load_host(&path);
        assert_eq!(
            host.engine_config.backend, "cpal",
            "settings must not be able to select the headless null backend"
        );
    }

    #[test]
    fn missing_or_unknown_stems_model_defaults_htdemucs() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value.as_object_mut().expect("object").remove("stems_model");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(settings.stems_model, library::DEFAULT_STEMS_MODEL);

        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .insert("stems_model".into(), serde_json::json!("nope"));
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        let normalized = parse_settings(settings).expect("normalize");
        assert_eq!(normalized.stems_model, library::DEFAULT_STEMS_MODEL);
    }

    #[test]
    fn invalid_stems_scnet_overlap_does_not_discard_other_settings() {
        for raw in [serde_json::Value::Null, serde_json::json!(12345)] {
            let dir = tempfile::tempdir().expect("tempdir");
            let path = dir.path().join("settings.json");
            let mut value = serde_json::to_value(sample_settings()).expect("json");
            let object = value.as_object_mut().expect("object");
            object.insert("analytics_enabled".into(), serde_json::json!(true));
            object.insert("stems_scnet_overlap".into(), raw.clone());
            std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");

            let host = load_host(&path);
            let restored = settings_from_host(&host);
            assert!(
                restored.analytics_enabled,
                "raw {raw:?} kept other settings"
            );
            assert_eq!(
                restored.stems_scnet_overlap,
                library::DEFAULT_SCNET_OVERLAP,
                "raw {raw:?}"
            );
        }
    }

    #[test]
    fn high_scnet_overlap_round_trips_through_save_settings() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let transport = SettingsTransport {
            host: Arc::new(Mutex::new(SettingsHost {
                persist_path: Some(path.clone()),
                ..SettingsHost::default()
            })),
        };
        let mut settings = sample_settings();
        settings.stems_scnet_overlap = "75".into();
        let saved = transport.save_settings(settings).expect("save");
        assert_eq!(saved.stems_scnet_overlap, "75");

        let reopened = settings_from_host(&load_host(&path));
        assert_eq!(reopened.stems_scnet_overlap, "75");
    }

    #[test]
    fn missing_or_unknown_stems_scnet_overlap_defaults_50() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("stems_scnet_overlap");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(settings.stems_scnet_overlap, library::DEFAULT_SCNET_OVERLAP);
        assert_eq!(settings.stems_scnet_overlap, "50");

        for (raw, expected) in [
            ("50", "50"),
            (" 50 ", "50"),
            ("75", "75"),
            ("25", "50"),
            ("abc", "50"),
        ] {
            let mut value = serde_json::to_value(sample_settings()).expect("json");
            value
                .as_object_mut()
                .expect("object")
                .insert("stems_scnet_overlap".into(), serde_json::json!(raw));
            let settings: AppSettings = serde_json::from_value(value).expect("parse");
            let normalized = parse_settings(settings).expect("normalize");
            assert_eq!(normalized.stems_scnet_overlap, expected, "raw {raw:?}");
        }
    }

    #[test]
    fn missing_realtime_stems_defaults_disabled() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("realtime_stems");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert!(!settings.realtime_stems);
    }

    #[test]
    fn missing_realtime_stems_model_leaves_legacy_opt_in_enabled() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.remove("realtime_stems_model");
        object.insert("realtime_stems".into(), serde_json::json!(true));
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");

        let host = load_host(&path);
        assert_eq!(
            host.realtime_stems_model, REALTIME_STEMS_MODEL_STEMGENRT,
            "missing field defaults to StemgenRT"
        );
        assert!(host.realtime_stems, "legacy StemgenRT opt-in stays enabled");
    }

    #[test]
    fn unknown_realtime_stems_model_normalizes_without_clearing_opt_in() {
        for raw in [
            serde_json::json!("nope"),
            serde_json::json!(""),
            serde_json::json!("stemgenrt_v2"),
            serde_json::json!("  htdemucs_mixxx_v1_extra  "),
            serde_json::json!(123),
            serde_json::Value::Null,
        ] {
            let mut value = serde_json::to_value(sample_settings()).expect("json");
            let object = value.as_object_mut().expect("object");
            object.insert("realtime_stems".into(), serde_json::json!(true));
            object.insert("realtime_stems_model".into(), raw.clone());
            let settings: AppSettings = serde_json::from_value(value).expect("parse");
            let parsed = parse_settings(settings).expect("normalize");
            assert_eq!(
                parsed.realtime_stems_model, REALTIME_STEMS_MODEL_STEMGENRT,
                "raw {raw:?}"
            );
            assert!(parsed.realtime_stems, "raw {raw:?} keeps the opt-in");
        }
    }

    #[test]
    fn explicit_htdemucs_normalizes_and_clears_opt_in_when_unsupported() {
        let supported = htdemucs_live_supported();
        let expected_models = if supported {
            vec![
                REALTIME_STEMS_MODEL_STEMGENRT.to_string(),
                REALTIME_STEMS_MODEL_HTDEMUCS.to_string(),
            ]
        } else {
            vec![REALTIME_STEMS_MODEL_STEMGENRT.to_string()]
        };
        assert_eq!(realtime_stem_models(), expected_models);

        let (model, clear_realtime_opt_in) =
            normalize_realtime_stems_model(REALTIME_STEMS_MODEL_HTDEMUCS);
        if supported {
            assert_eq!(model, REALTIME_STEMS_MODEL_HTDEMUCS);
            assert!(!clear_realtime_opt_in);
        } else {
            assert_eq!(model, REALTIME_STEMS_MODEL_STEMGENRT);
            assert!(clear_realtime_opt_in);
        }

        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.insert("realtime_stems".into(), serde_json::json!(true));
        object.insert(
            "realtime_stems_model".into(),
            serde_json::json!(REALTIME_STEMS_MODEL_HTDEMUCS),
        );
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        let parsed = parse_settings(settings).expect("normalize");
        if supported {
            assert_eq!(parsed.realtime_stems_model, REALTIME_STEMS_MODEL_HTDEMUCS);
            assert!(parsed.realtime_stems);
        } else {
            assert_eq!(parsed.realtime_stems_model, REALTIME_STEMS_MODEL_STEMGENRT);
            assert!(!parsed.realtime_stems);
        }
    }

    #[test]
    fn realtime_stems_model_round_trips_through_save_settings() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let transport = SettingsTransport {
            host: Arc::new(Mutex::new(SettingsHost {
                persist_path: Some(path.clone()),
                ..SettingsHost::default()
            })),
        };
        for selected in realtime_stem_models() {
            let mut settings = transport.get_settings().expect("get");
            settings.realtime_stems = false;
            settings.realtime_stems_model = selected.clone();
            let saved = transport.save_settings(settings).expect("save");
            assert_eq!(saved.realtime_stems_model, selected);
            assert!(!saved.realtime_stems);

            let bytes = std::fs::read(&path).expect("read");
            let json: serde_json::Value = serde_json::from_slice(&bytes).expect("json");
            assert_eq!(
                json.get("realtime_stems_model").and_then(|v| v.as_str()),
                Some(selected.as_str())
            );
            let loaded = load_host(&path);
            assert_eq!(loaded.realtime_stems_model, selected);
            assert_eq!(settings_from_host(&loaded).realtime_stems_model, selected);
        }
    }

    #[test]
    fn saving_unsupported_htdemucs_clears_opt_in_before_the_gate() {
        if htdemucs_live_supported() {
            return;
        }
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let transport = SettingsTransport {
            host: Arc::new(Mutex::new(SettingsHost {
                persist_path: Some(path),
                ..SettingsHost::default()
            })),
        };
        let mut settings = transport.get_settings().expect("get");
        settings.realtime_stems = true;
        settings.realtime_stems_model = REALTIME_STEMS_MODEL_HTDEMUCS.to_string();
        let saved = transport.save_settings(settings).expect("save");
        assert_eq!(saved.realtime_stems_model, REALTIME_STEMS_MODEL_STEMGENRT);
        assert!(!saved.realtime_stems);
    }

    #[test]
    fn missing_stems_format_defaults_opus() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("stems_format");
        std::fs::write(&path, serde_json::to_string_pretty(&value).unwrap()).unwrap();
        let host = SettingsHost {
            persist_path: Some(path),
            ..Default::default()
        };
        // Load via serde of AppSettings missing field
        let raw = std::fs::read_to_string(host.persist_path.as_ref().unwrap()).unwrap();
        let settings: AppSettings = serde_json::from_str(&raw).unwrap();
        assert_eq!(settings.stems_format, "opus");
    }

    #[test]
    fn legacy_stems_enabled_key_is_ignored() {
        // Settings files written before stems became a standalone action still
        // carry `stems_enabled`. Loading must not fail and must not resurrect a
        // gate that no longer exists.
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .insert("stems_enabled".into(), serde_json::Value::Bool(true));
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");

        let host = load_host(&path);
        assert!(host.configured);
        assert_eq!(settings_from_host(&host).stems_format, "opus");
    }

    #[test]
    fn missing_library_row_density_defaults_comfortable() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("library_row_density");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(
            settings.library_row_density,
            LibraryRowDensitySetting::Comfortable
        );
    }

    #[test]
    fn library_row_density_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.library_row_density = LibraryRowDensitySetting::Compact;
        let mut host = SettingsHost {
            persist_path: Some(path.clone()),
            ..Default::default()
        };
        apply_to_host(&mut host, settings).expect("apply");
        let saved = parse_settings(settings_from_host(&host)).expect("parse");
        write_settings_file(&path, &saved).expect("write");
        assert_eq!(
            load_host(&path).library_row_density,
            LibraryRowDensitySetting::Compact
        );
    }

    #[test]
    fn missing_library_row_fields_default_to_todays_pills() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("library_row_fields");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(
            settings.library_row_fields,
            default_library_row_fields(),
            "a settings file written before the field existed keeps today's row"
        );
    }

    #[test]
    fn library_row_fields_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.library_row_fields = vec![
            LibraryRowFieldSetting::Isrc,
            LibraryRowFieldSetting::Duration,
            LibraryRowFieldSetting::Album,
        ];
        let mut host = SettingsHost {
            persist_path: Some(path.clone()),
            ..Default::default()
        };
        apply_to_host(&mut host, settings).expect("apply");
        let saved = parse_settings(settings_from_host(&host)).expect("parse");
        write_settings_file(&path, &saved).expect("write");
        assert_eq!(
            load_host(&path).library_row_fields,
            vec![
                LibraryRowFieldSetting::Isrc,
                LibraryRowFieldSetting::Duration,
                LibraryRowFieldSetting::Album,
            ],
            "render order is the saved order"
        );
    }

    #[test]
    fn unknown_library_row_field_names_are_dropped() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value.as_object_mut().expect("object").insert(
            "library_row_fields".into(),
            serde_json::json!(["isrc", "mood", 3, "album"]),
        );
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(
            settings.library_row_fields,
            vec![LibraryRowFieldSetting::Isrc, LibraryRowFieldSetting::Album],
            "unknown names must not reset the whole field list"
        );
    }

    #[test]
    fn duplicate_library_row_fields_collapse_to_the_first_occurrence() {
        let mut settings = sample_settings();
        settings.library_row_fields = vec![
            LibraryRowFieldSetting::Bpm,
            LibraryRowFieldSetting::Album,
            LibraryRowFieldSetting::Bpm,
        ];
        let parsed = parse_settings(settings).expect("parse");
        assert_eq!(
            parsed.library_row_fields,
            vec![LibraryRowFieldSetting::Bpm, LibraryRowFieldSetting::Album]
        );
    }

    #[test]
    fn empty_library_row_fields_is_kept() {
        let mut settings = sample_settings();
        settings.library_row_fields.clear();
        let parsed = parse_settings(settings).expect("parse");
        assert!(
            parsed.library_row_fields.is_empty(),
            "hiding every field is a valid choice, not a missing value"
        );
    }

    #[test]
    fn tag_write_back_defaults_off_and_round_trips_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");

        // Off unless the user opts in, including for settings files written before
        // the field existed.
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("tag_write_back");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert!(!settings.tag_write_back);

        let mut settings = sample_settings();
        settings.tag_write_back = true;
        let mut host = SettingsHost {
            persist_path: Some(path.clone()),
            ..Default::default()
        };
        apply_to_host(&mut host, settings).expect("apply");
        let saved = parse_settings(settings_from_host(&host)).expect("parse");
        assert!(saved.tag_write_back);
        write_settings_file(&path, &saved).expect("write");
        assert!(load_host(&path).tag_write_back);
    }

    #[test]
    fn legacy_library_table_columns_key_is_ignored() {
        // Settings files written while the track list was still a column table
        // carry `library_table_columns`. The key is gone from the DTO, so loading
        // must drop it silently rather than fail on an unknown field.
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value.as_object_mut().expect("object").insert(
            "library_table_columns".into(),
            serde_json::json!(["title", "artist", "bpm"]),
        );
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");

        let host = load_host(&path);
        assert!(host.configured);
        let saved = parse_settings(settings_from_host(&host)).expect("parse");
        let reloaded = serde_json::to_value(&saved).expect("json");
        assert!(!reloaded
            .as_object()
            .expect("object")
            .contains_key("library_table_columns"));
    }

    #[test]
    fn missing_default_key_lock_defaults_false() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("default_key_lock");
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");
        let host = load_host(&path);
        assert!(!settings_from_host(&host).default_key_lock);
    }

    #[test]
    fn default_key_lock_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.default_key_lock = true;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(restored.default_key_lock);
    }

    #[test]
    fn fader_start_settings_round_trip_through_the_engine_config() {
        let mut host = SettingsHost::default();
        let mut settings = settings_from_host(&host);
        settings.fader_start_enabled = true;
        settings.fader_start_threshold_pct = 9;
        settings.fader_start_on_non_zero = FaderStartOnNonZeroSetting::TogglePlay;
        settings.fader_start_on_zero = FaderStartOnZeroSetting::Pause;
        apply_to_host(&mut host, settings).expect("apply");

        let restored = settings_from_host(&host);
        assert!(restored.fader_start_enabled);
        assert_eq!(restored.fader_start_threshold_pct, 9);
        assert_eq!(
            restored.fader_start_on_non_zero,
            FaderStartOnNonZeroSetting::TogglePlay
        );
        assert_eq!(restored.fader_start_on_zero, FaderStartOnZeroSetting::Pause);
    }

    #[test]
    fn fader_start_threshold_is_normalized_when_applying_settings() {
        for (requested, expected) in [(0, 1), (5, 5), (99, 20)] {
            let mut host = SettingsHost::default();
            let mut settings = settings_from_host(&host);
            settings.fader_start_threshold_pct = requested;

            apply_to_host(&mut host, settings).expect("apply");

            assert_eq!(host.engine_config.fader_start().threshold_pct, expected);
            assert_eq!(
                settings_from_host(&host).fader_start_threshold_pct,
                expected
            );
        }
    }

    #[test]
    fn fader_start_threshold_is_clamped_on_save() {
        let mut settings = sample_settings();
        settings.fader_start_threshold_pct = 0;
        let parsed = parse_settings(settings).expect("parse");
        assert_eq!(parsed.fader_start_threshold_pct, 1);
        assert!(!parsed.fader_start_enabled);
        assert_eq!(
            parsed.fader_start_on_non_zero,
            FaderStartOnNonZeroSetting::Play
        );
        assert_eq!(
            parsed.fader_start_on_zero,
            FaderStartOnZeroSetting::PauseAndCue
        );

        let mut settings = sample_settings();
        settings.fader_start_threshold_pct = 99;
        let parsed = parse_settings(settings).expect("parse");
        assert_eq!(parsed.fader_start_threshold_pct, 20);
    }

    #[test]
    fn old_settings_files_default_to_features_off() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.remove("fader_start_enabled");
        object.remove("fader_start_threshold_pct");
        object.remove("fader_start_on_non_zero");
        object.remove("fader_start_on_zero");
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.fader_start_enabled);
        assert_eq!(restored.fader_start_threshold_pct, 5);
        assert_eq!(
            restored.fader_start_on_non_zero,
            FaderStartOnNonZeroSetting::Play
        );
        assert_eq!(
            restored.fader_start_on_zero,
            FaderStartOnZeroSetting::PauseAndCue
        );
    }

    #[test]
    fn missing_vinyl_brake_fields_default_off_and_half_second() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.remove("vinyl_brake_pause");
        object.remove("vinyl_brake_stop_secs");
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");
        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.vinyl_brake_pause);
        assert!((restored.vinyl_brake_stop_secs - 0.5).abs() < 1e-6);
    }

    #[test]
    fn vinyl_brake_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.vinyl_brake_pause = true;
        settings.vinyl_brake_stop_secs = 1.25;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(restored.vinyl_brake_pause);
        assert!((restored.vinyl_brake_stop_secs - 1.25).abs() < 1e-6);
    }

    #[test]
    fn missing_show_tooltips_defaults_true() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("show_tooltips");
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");
        let host = load_host(&path);
        assert!(settings_from_host(&host).show_tooltips);
    }

    #[test]
    fn missing_mixer_meters_defaults_mono() {
        let settings: AppSettings =
            serde_json::from_value(settings_without_key("mixer_meters")).expect("parse");
        assert_eq!(settings.mixer_meters, MixerMetersSetting::Mono);
    }

    #[test]
    fn mixer_meters_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        for mode in [
            MixerMetersSetting::None,
            MixerMetersSetting::Mono,
            MixerMetersSetting::Stereo,
        ] {
            let mut settings = sample_settings();
            settings.mixer_meters = mode;
            write_settings_file(&path, &settings).expect("write");

            let host = load_host(&path);
            assert_eq!(settings_from_host(&host).mixer_meters, mode);
        }
    }

    #[test]
    fn legacy_meter_flags_migrate_to_the_mode() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");

        write_legacy_meter_file(&path, false, true);
        assert_eq!(
            settings_from_host(&load_host(&path)).mixer_meters,
            MixerMetersSetting::None
        );

        write_legacy_meter_file(&path, true, false);
        assert_eq!(
            settings_from_host(&load_host(&path)).mixer_meters,
            MixerMetersSetting::Stereo
        );

        write_legacy_meter_file(&path, true, true);
        assert_eq!(
            settings_from_host(&load_host(&path)).mixer_meters,
            MixerMetersSetting::Mono
        );
    }

    #[test]
    fn show_tooltips_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.show_tooltips = false;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.show_tooltips);
    }

    #[test]
    fn missing_select_style_defaults_auto() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("select_style");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(settings.select_style, SelectStyleSetting::Auto);
    }

    #[test]
    fn select_style_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.select_style = SelectStyleSetting::Mobile;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert_eq!(restored.select_style, SelectStyleSetting::Mobile);
    }

    #[test]
    fn missing_library_drawer_defaults() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.remove("library_drawer_enabled");
        object.remove("library_drawer_side");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert!(!settings.library_drawer_enabled);
        assert_eq!(
            settings.library_drawer_side,
            LibraryDrawerSideSetting::Bottom
        );
    }

    #[test]
    fn library_drawer_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.library_drawer_enabled = true;
        settings.library_drawer_side = LibraryDrawerSideSetting::Left;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(restored.library_drawer_enabled);
        assert_eq!(restored.library_drawer_side, LibraryDrawerSideSetting::Left);
    }

    #[test]
    fn missing_waveform_position_defaults_top() {
        let settings: AppSettings =
            serde_json::from_value(settings_without_key("waveform_position")).expect("parse");
        assert_eq!(settings.waveform_position, WaveformPositionSetting::Top);
    }

    #[test]
    fn waveform_position_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.waveform_position = WaveformPositionSetting::MiddleVertical;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert_eq!(
            restored.waveform_position,
            WaveformPositionSetting::MiddleVertical
        );
    }

    #[test]
    fn missing_show_waveform_defaults_on() {
        let settings: AppSettings =
            serde_json::from_value(settings_without_key("show_waveform")).expect("parse");
        assert!(settings.show_waveform);
    }

    #[test]
    fn missing_waveform_gain_eq_shaping_defaults_on() {
        let settings: AppSettings =
            serde_json::from_value(settings_without_key("waveform_gain_eq_shaping"))
                .expect("parse");
        assert!(
            settings.waveform_gain_eq_shaping,
            "older files keep shaping on, as #668 shipped it"
        );
    }

    #[test]
    fn waveform_gain_eq_shaping_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.waveform_gain_eq_shaping = false;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.waveform_gain_eq_shaping);
    }

    #[test]
    fn missing_track_end_warning_defaults_to_on_and_30_seconds() {
        let settings: AppSettings = serde_json::from_value({
            let mut value = serde_json::to_value(sample_settings()).expect("json");
            let object = value.as_object_mut().expect("object");
            object.remove("track_end_warning");
            object.remove("track_end_warning_secs");
            value
        })
        .expect("parse");
        assert!(settings.track_end_warning);
        assert_eq!(settings.track_end_warning_secs, 30);
    }

    #[test]
    fn track_end_warning_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.track_end_warning = false;
        settings.track_end_warning_secs = 45;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.track_end_warning);
        assert_eq!(restored.track_end_warning_secs, 45);
    }

    #[test]
    fn track_end_warning_window_is_clamped_to_the_slider_range() {
        let mut settings = sample_settings();
        settings.track_end_warning_secs = 900;
        let parsed = parse_settings(settings.clone()).expect("parse");
        assert_eq!(parsed.track_end_warning_secs, TRACK_END_WARNING_SECS_MAX);

        settings.track_end_warning_secs = 0;
        let parsed = parse_settings(settings).expect("parse");
        assert_eq!(parsed.track_end_warning_secs, TRACK_END_WARNING_SECS_MIN);
    }

    #[test]
    fn show_waveform_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.show_waveform = false;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.show_waveform);
    }

    #[test]
    fn missing_layout_panel_visibility_defaults_on() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        for key in ["show_mixer", "show_fx_bar", "show_crossfader"] {
            object.remove(key);
        }
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert!(settings.show_mixer);
        assert!(settings.show_fx_bar);
        assert!(settings.show_crossfader);
    }

    #[test]
    fn layout_panel_visibility_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.show_mixer = false;
        settings.show_fx_bar = false;
        settings.show_crossfader = false;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.show_mixer);
        assert!(!restored.show_fx_bar);
        assert!(!restored.show_crossfader);
    }

    #[test]
    fn missing_ui_language_defaults_system() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value.as_object_mut().expect("object").remove("ui_language");
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");
        let host = load_host(&path);
        assert_eq!(
            settings_from_host(&host).ui_language,
            UiLanguageSetting::System
        );
    }

    #[test]
    fn ui_language_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.ui_language = UiLanguageSetting::PtBr;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert_eq!(restored.ui_language, UiLanguageSetting::PtBr);

        settings.ui_language = UiLanguageSetting::En;
        write_settings_file(&path, &settings).expect("write");
        let host = load_host(&path);
        assert_eq!(settings_from_host(&host).ui_language, UiLanguageSetting::En);
    }

    #[test]
    fn missing_theme_defaults_system() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value.as_object_mut().expect("object").remove("theme");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(settings.theme, ThemeSetting::System);
    }

    #[test]
    fn theme_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.theme = ThemeSetting::Light;
        write_settings_file(&path, &settings).expect("write");
        assert_eq!(
            settings_from_host(&load_host(&path)).theme,
            ThemeSetting::Light
        );

        settings.theme = ThemeSetting::Dark;
        write_settings_file(&path, &settings).expect("write");
        assert_eq!(
            settings_from_host(&load_host(&path)).theme,
            ThemeSetting::Dark
        );
    }

    #[test]
    fn missing_accent_palette_defaults_teal() {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("accent_palette");
        let settings: AppSettings = serde_json::from_value(value).expect("parse");
        assert_eq!(settings.accent_palette, AccentPaletteSetting::Teal);
    }

    #[test]
    fn accent_palette_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.accent_palette = AccentPaletteSetting::Violet;
        write_settings_file(&path, &settings).expect("write");
        assert_eq!(
            settings_from_host(&load_host(&path)).accent_palette,
            AccentPaletteSetting::Violet
        );
    }

    #[test]
    fn history_settings_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.history_enabled = false;
        settings.history_session_idle_minutes = 12;
        settings.history_min_play_seconds = 8;
        settings.history_min_deck_volume = 0.2;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(!restored.history_enabled);
        assert_eq!(restored.history_session_idle_minutes, 12);
        assert_eq!(restored.history_min_play_seconds, 8);
        assert!((restored.history_min_deck_volume - 0.2).abs() < f32::EPSILON);
    }

    #[test]
    fn trusted_controller_device_ids_round_trip() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.trusted_controller_device_ids = vec!["pioneer.ddj-400".into()];
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert_eq!(
            restored.trusted_controller_device_ids,
            vec!["pioneer.ddj-400".to_string()]
        );
    }

    #[test]
    fn always_switch_audio_device_ids_round_trip() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.always_switch_audio_device_ids = vec!["pioneer.ddj-400".into()];
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert_eq!(
            restored.always_switch_audio_device_ids,
            vec!["pioneer.ddj-400".to_string()]
        );
    }

    #[test]
    fn missing_trusted_controller_device_ids_defaults_empty() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove("trusted_controller_device_ids");
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");
        let host = load_host(&path);
        assert!(settings_from_host(&host)
            .trusted_controller_device_ids
            .is_empty());
    }

    #[test]
    fn parse_rejects_non_finite_target_lufs() {
        let mut settings = sample_settings();
        settings.target_lufs = f32::NAN;
        let err = parse_settings(settings).unwrap_err();
        assert!(err.contains("target_lufs"), "{err}");
    }

    #[test]
    fn parse_rejects_zero_bus_channel() {
        let mut settings = sample_settings();
        settings.master_bus.left_channel = 0;
        let err = parse_settings(settings).unwrap_err();
        assert!(err.contains("1-based"), "{err}");
    }

    #[test]
    fn apply_to_host_rejects_nan_and_leaves_host_unchanged() {
        let mut host = SettingsHost::default();
        let mut settings = sample_settings();
        settings.target_lufs = f32::NAN;
        assert!(apply_to_host(&mut host, settings).is_err());
        assert!(!host.configured);
        assert_eq!(host.target_lufs, TARGET_LUFS_DEFAULT);
    }

    #[test]
    fn load_parses_host_snapshot() {
        let host = SettingsHost::default();
        let settings = parse_settings(settings_from_host(&host)).expect("load");
        assert_eq!(settings.buffer_size, 512);
        assert_eq!(settings.target_lufs, TARGET_LUFS_DEFAULT);
    }

    #[test]
    fn apply_to_host_persists_waveform_display_mode() {
        let mut host = SettingsHost::default();
        let mut settings = sample_settings();
        settings.waveform_display_mode = WaveformDisplayModeSetting::Filtered;
        apply_to_host(&mut host, settings).expect("settings apply");
        assert_eq!(
            settings_from_host(&host).waveform_display_mode,
            WaveformDisplayModeSetting::Filtered,
        );
    }

    #[test]
    fn apply_to_host_persists_analytics_enabled() {
        let mut host = SettingsHost::default();
        let mut settings = sample_settings();
        settings.analytics_enabled = true;
        apply_to_host(&mut host, settings).expect("settings apply");
        assert!(settings_from_host(&host).analytics_enabled);
    }

    #[test]
    fn apply_to_host_persists_auto_cue() {
        let mut host = SettingsHost::default();
        let mut settings = sample_settings();
        settings.auto_cue = false;
        apply_to_host(&mut host, settings).expect("settings apply");
        assert!(!settings_from_host(&host).auto_cue);
    }

    #[test]
    fn apply_to_host_persists_cue_threshold_db() {
        let mut host = SettingsHost::default();
        let mut settings = sample_settings();
        settings.cue_threshold_db = -72.0;
        apply_to_host(&mut host, settings).expect("settings apply");
        assert!((settings_from_host(&host).cue_threshold_db + 72.0).abs() < 1e-6);
    }

    #[test]
    fn missing_cue_fields_default_on_at_minus_60() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.remove("auto_cue");
        object.remove("cue_threshold_db");
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");
        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert!(restored.auto_cue);
        assert!((restored.cue_threshold_db + 60.0).abs() < 1e-6);
    }

    #[test]
    fn cue_threshold_out_of_range_is_an_error() {
        let mut settings = sample_settings();
        settings.cue_threshold_db = -10.0;
        let err = parse_settings(settings).expect_err("out of range");
        assert!(err.contains("cue_threshold_db"), "{err}");
    }

    #[test]
    fn apply_to_host_persists_onboarding_completed() {
        let mut host = SettingsHost::default();
        let mut settings = sample_settings();
        settings.onboarding_completed = true;
        apply_to_host(&mut host, settings).expect("settings apply");
        assert!(settings_from_host(&host).onboarding_completed);
    }

    #[test]
    fn onboarding_completed_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.onboarding_completed = true;
        write_settings_file(&path, &settings).expect("write");

        let host = load_host(&path);
        assert!(settings_from_host(&host).onboarding_completed);
    }

    #[test]
    fn settings_file_round_trip_survives_reload() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut settings = sample_settings();
        settings.waveform_display_mode = WaveformDisplayModeSetting::Filtered;
        settings.master_bus.sample_rate = Some(44_100);
        write_settings_file(&path, &settings).expect("write");

        settings.master_bus.sample_rate = Some(48_000);
        settings.waveform_display_mode = WaveformDisplayModeSetting::Rgb;
        write_settings_file(&path, &settings).expect("write again");

        let host = load_host(&path);
        let restored = settings_from_host(&host);
        assert_eq!(
            restored.waveform_display_mode,
            WaveformDisplayModeSetting::Rgb
        );
        assert_eq!(restored.master_bus.sample_rate, Some(48_000));
    }

    #[test]
    fn save_settings_keeps_host_when_persist_fails() {
        let dir = tempfile::tempdir().expect("tempdir");
        let transport = SettingsTransport {
            host: Arc::new(Mutex::new(SettingsHost {
                persist_path: Some(dir.path().to_path_buf()),
                ..SettingsHost::default()
            })),
        };
        let baseline = transport.get_settings().expect("baseline");
        let mut settings = sample_settings();
        settings.master_bus.sample_rate = Some(44_100);
        assert!(transport.save_settings(settings).is_err());
        assert_eq!(
            transport
                .get_settings()
                .expect("unchanged")
                .master_bus
                .sample_rate,
            baseline.master_bus.sample_rate
        );
    }

    /// A settings file written before rates moved onto the buses: the route
    /// objects have no rate key.
    fn pre_move_settings_value() -> serde_json::Value {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        for bus in ["master_bus", "preview_bus"] {
            if let Some(route) = object.get_mut(bus).and_then(|bus| bus.as_object_mut()) {
                route.remove("sample_rate");
            }
        }
        value
    }

    #[test]
    fn low_latency_keys_are_ignored_and_not_written_back() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.insert("low_latency".into(), serde_json::Value::Bool(true));
        object["master_bus"]["low_latency"] = serde_json::Value::Bool(true);
        object["preview_bus"]["low_latency"] = serde_json::Value::Bool(false);
        std::fs::write(&path, serde_json::to_vec(&value).expect("encode")).expect("write");

        let loaded = read_settings_file(&path).expect("old settings");
        assert_eq!(loaded.master_bus.right_channel, 2);

        write_settings_file(&path, &loaded).expect("save");
        let saved: serde_json::Value =
            serde_json::from_slice(&std::fs::read(&path).expect("read")).expect("reload");
        assert!(saved.get("low_latency").is_none(), "{saved}");
        assert!(saved["master_bus"].get("low_latency").is_none(), "{saved}");
        assert!(saved["preview_bus"].get("low_latency").is_none(), "{saved}");
    }

    #[test]
    fn legacy_global_sample_rate_moves_to_the_master_bus() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = pre_move_settings_value();
        value
            .as_object_mut()
            .expect("object")
            .insert("sample_rate".into(), serde_json::json!(44_100));
        std::fs::write(&path, serde_json::to_vec(&value).expect("encode")).expect("write");

        let loaded = read_settings_file(&path).expect("legacy settings");
        assert_eq!(loaded.master_bus.sample_rate, Some(44_100));
        // The old global described the engine stream; the preview bus may sit on a
        // device that cannot run it, so it is not pinned.
        assert_eq!(loaded.preview_bus.sample_rate, None);
    }

    #[test]
    fn legacy_default_sample_rate_does_not_pin_the_buses() {
        // 48 kHz was the built-in default and was written even when never chosen, so
        // migrating it would re-pin every install to the rate this change removes.
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = pre_move_settings_value();
        value
            .as_object_mut()
            .expect("object")
            .insert("sample_rate".into(), serde_json::json!(48_000));
        std::fs::write(&path, serde_json::to_vec(&value).expect("encode")).expect("write");

        let loaded = read_settings_file(&path).expect("legacy settings");
        assert_eq!(loaded.master_bus.sample_rate, None);
        assert_eq!(loaded.preview_bus.sample_rate, None);
    }

    #[test]
    fn legacy_zero_sample_rate_is_not_migrated() {
        // A zero rate cannot open a stream, so it must not be carried onto the bus
        // where `parse_bus` would reject the whole settings file.
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = pre_move_settings_value();
        value
            .as_object_mut()
            .expect("object")
            .insert("sample_rate".into(), serde_json::json!(0));
        std::fs::write(&path, serde_json::to_vec(&value).expect("encode")).expect("write");

        let loaded = read_settings_file(&path).expect("legacy settings");
        assert_eq!(loaded.master_bus.sample_rate, None);
    }

    #[test]
    fn per_bus_sample_rate_suppresses_the_legacy_global() {
        // New-format files always carry the per-bus rate key, so the retired global in
        // a hand-edited file must not overwrite it.
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        let object = value.as_object_mut().expect("object");
        object.insert("sample_rate".into(), serde_json::json!(44_100));
        object["master_bus"]["sample_rate"] = serde_json::json!(96_000);
        std::fs::write(&path, serde_json::to_vec(&value).expect("encode")).expect("write");

        let loaded = read_settings_file(&path).expect("mixed settings");
        assert_eq!(loaded.master_bus.sample_rate, Some(96_000));
        assert_eq!(loaded.preview_bus.sample_rate, None);
    }

    #[test]
    fn legacy_scan_folder_tree_field_is_ignored() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .insert("scan_folder_tree".into(), serde_json::Value::Bool(false));
        std::fs::write(&path, serde_json::to_vec(&value).expect("write")).expect("disk");
        let loaded = read_settings_file(&path).expect("read");
        let mut host = SettingsHost::default();
        apply_to_host(&mut host, loaded).expect("apply");
        let restored = settings_from_host(&host);
        assert_eq!(
            restored.master_bus.sample_rate,
            sample_settings().master_bus.sample_rate
        );
    }

    #[test]
    fn corrupt_settings_file_is_ignored() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        std::fs::write(&path, b"not json").expect("write");
        assert!(read_settings_file(&path).is_none());
        let host = load_host(&path);
        assert!(!host.configured);
        assert_eq!(settings_from_host(&host).master_bus.sample_rate, None);
    }
    /// [AppSettings] parsed from a settings file written before [key] existed.
    fn legacy_settings_without(key: &str) -> AppSettings {
        let mut value = serde_json::to_value(sample_settings()).expect("json");
        value
            .as_object_mut()
            .expect("object")
            .remove(key)
            .unwrap_or_else(|| panic!("{key} is not part of the settings"));
        serde_json::from_value(value).expect("legacy settings")
    }

    #[test]
    fn legacy_settings_default_analytics_opt_out() {
        assert!(!legacy_settings_without("analytics_enabled").analytics_enabled);
    }

    #[test]
    fn legacy_settings_default_onboarding_incomplete() {
        assert!(!legacy_settings_without("onboarding_completed").onboarding_completed);
    }

    #[test]
    fn default_settings_carry_the_equal_power_curve_and_no_flags() {
        let parsed = parse_settings(sample_settings()).expect("defaults parse");
        assert_eq!(
            parsed.default_crossfader_curve,
            bus_api::DEFAULT_CROSSFADER_CURVE_ID
        );
        assert_eq!(parsed.default_tempo_curve, bus_api::DEFAULT_TEMPO_CURVE_ID);
        assert_eq!(
            parsed.default_fx_level_curve,
            bus_api::DEFAULT_FX_LEVEL_CURVE_ID
        );
        assert_eq!(
            parsed.crossfader_behavior,
            bus_api::CrossfaderBehaviorSetting::default()
        );
        assert!(parsed.curve_library.groups.is_empty());
        assert!(parsed.curve_library.sets.is_empty());
        assert_eq!(
            legacy_settings_without("default_tempo_curve").default_tempo_curve,
            bus_api::DEFAULT_TEMPO_CURVE_ID
        );
        assert_eq!(
            legacy_settings_without("default_fx_level_curve").default_fx_level_curve,
            bus_api::DEFAULT_FX_LEVEL_CURVE_ID
        );
        assert!(legacy_settings_without("default_crossfader_curve")
            .curve_library
            .groups
            .is_empty());
    }

    #[test]
    fn crossfader_curve_settings_persist_and_normalize() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut host = SettingsHost {
            persist_path: Some(path.clone()),
            ..Default::default()
        };

        // A display alias is accepted and stored as the canonical snake_case id.
        let mut draft = settings_from_host(&host);
        draft.default_crossfader_curve = "Linear".into();
        draft.default_tempo_curve = "Linear".into();
        draft.default_fx_level_curve = "Linear".into();
        draft.crossfader_behavior = bus_api::CrossfaderBehaviorSetting {
            disabled: false,
            hamster: true,
        };
        apply_to_host(&mut host, draft).expect("apply");
        let saved = parse_settings(settings_from_host(&host)).expect("parse");
        assert_eq!(saved.default_crossfader_curve, "linear");
        assert_eq!(saved.default_tempo_curve, "linear");
        assert_eq!(saved.default_fx_level_curve, "linear");
        assert!(saved.crossfader_behavior.hamster);
        write_settings_file(&path, &saved).expect("write");

        let reloaded = settings_from_host(&load_host(&path));
        assert_eq!(reloaded.default_crossfader_curve, "linear");
        assert_eq!(reloaded.default_tempo_curve, "linear");
        assert_eq!(reloaded.default_fx_level_curve, "linear");
        assert!(reloaded.crossfader_behavior.hamster);
        assert!(!reloaded.crossfader_behavior.disabled);
    }

    #[test]
    fn curve_library_persists_and_duplicate_ids_are_rejected() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut host = SettingsHost {
            persist_path: Some(path.clone()),
            ..Default::default()
        };

        let mut draft = settings_from_host(&host);
        draft.curve_library = bus_api::CurveLibrarySpec {
            groups: vec![curve_group("tight")],
            sets: vec![bus_api::CurveSetSpec {
                id: "sweep".into(),
                display_name: "Sweep".into(),
                members: vec![
                    bus_api::CurveRefSpec {
                        id: "tight".into(),
                        parameter: None,
                    },
                    bus_api::CurveRefSpec {
                        id: "linear".into(),
                        parameter: None,
                    },
                ],
            }],
        };
        draft.default_crossfader_curve = "sweep".into();
        apply_to_host(&mut host, draft).expect("apply");
        let saved = parse_settings(settings_from_host(&host)).expect("parse");
        assert_eq!(saved.default_crossfader_curve, "sweep");
        assert_eq!(saved.curve_library.sets.len(), 1);
        write_settings_file(&path, &saved).expect("write");
        assert_eq!(
            settings_from_host(&load_host(&path))
                .curve_library
                .sets
                .len(),
            1
        );

        // Duplicate ids are rejected before anything is written, and the host
        // keeps the library it already had.
        let mut duplicate = saved;
        duplicate.curve_library.groups.push(curve_group("tight"));
        let error = apply_to_host(&mut host, duplicate).unwrap_err();
        assert!(error.to_lowercase().contains("duplicate"), "{error}");
        assert_eq!(settings_from_host(&host).curve_library.groups.len(), 1);
    }

    #[test]
    fn preset_options_expose_canonical_ids_and_reserved_names() {
        let options = crossfader_preset_options();
        let available: Vec<&str> = options
            .iter()
            .filter(|option| option.available)
            .map(|option| option.id.as_str())
            .collect();
        assert_eq!(available, bus_api::CROSSFADER_CURVE_CYCLE.to_vec());
        let reserved = options
            .iter()
            .find(|option| option.id == "full")
            .expect("reserved names stay in the catalog");
        assert!(!reserved.available);
        assert_eq!(reserved.display_name, "Full");
        assert!(
            options.iter().all(|option| option
                .id
                .chars()
                .all(|ch| ch.is_ascii_lowercase() || ch.is_ascii_digit() || ch == '_')),
            "dropdown values are canonical snake_case ids"
        );
    }

    /// A straight two-channel custom group with canonical endpoints.
    fn curve_group(id: &str) -> bus_api::CurveGroupSpec {
        let segment = bus_api::CurveSegmentSpec {
            kind: bus_api::CurveSegmentKind::Linear,
            rate: 0.0,
            c1x: 0.0,
            c1y: 0.0,
            c2x: 0.0,
            c2y: 0.0,
        };
        let curve = |y0: f32, y1: f32| bus_api::CurveSpecSpec {
            points: vec![
                bus_api::CurvePointSpec { x: 0.0, y: y0 },
                bus_api::CurvePointSpec { x: 1.0, y: y1 },
            ],
            segments: vec![segment],
        };
        bus_api::CurveGroupSpec {
            id: id.into(),
            display_name: id.into(),
            curves: vec![curve(1.0, 0.0), curve(0.0, 1.0)],
        }
    }

    #[test]
    fn realtime_stems_needs_a_margin_over_exact_realtime() {
        assert!(
            !RealtimeStemsCapability::realtime_allows(1.0),
            "1.0x is exact realtime and has no headroom"
        );
        assert!(!RealtimeStemsCapability::realtime_allows(1.099));
        assert!(RealtimeStemsCapability::realtime_allows(
            REALTIME_STEMS_MIN_MULTIPLE
        ));
        assert!(RealtimeStemsCapability::realtime_allows(1.5));
        assert!(!RealtimeStemsCapability::realtime_allows(f64::NAN));
    }

    /// A measured result for this session; `allowed` derives from `realtime`.
    #[cfg(feature = "stems")]
    fn capability_with(realtime: f64) -> RealtimeStemsCapability {
        RealtimeStemsCapability {
            model: REALTIME_STEMS_MODEL_STEMGENRT.to_string(),
            ep: analyzer_stems::CPU_EP_LABEL.to_string(),
            avg_unit_ms: analyzer_stems::HOP_BUDGET_MS / realtime,
            realtime,
            units: analyzer_stems::DEFAULT_BENCH_HOPS,
            model_sha: model_sha(REALTIME_STEMS_MODEL_STEMGENRT)
                .expect("builtin StemgenRT manifest"),
            allowed: RealtimeStemsCapability::realtime_allows(realtime),
        }
    }

    #[test]
    #[cfg(feature = "stems")]
    fn enabling_realtime_stems_requires_a_passing_benchmark() {
        let too_slow = capability_with(0.97);
        let fast_enough = capability_with(1.4);
        let model = REALTIME_STEMS_MODEL_STEMGENRT;

        assert!(
            !enable_allowed(false, model, true, model, None),
            "enabling cannot skip the benchmark"
        );
        assert!(
            !enable_allowed(false, model, true, model, Some(&too_slow)),
            "0.97x is below the 1.1x margin"
        );
        assert!(enable_allowed(
            false,
            model,
            true,
            model,
            Some(&fast_enough)
        ));
        assert!(
            enable_allowed(true, model, true, model, None),
            "an opt-in loaded from settings must not need a fresh probe"
        );
        assert!(
            enable_allowed(true, model, false, model, Some(&fast_enough)),
            "disabling is always allowed"
        );
    }

    #[test]
    fn enable_allowed_matrix_checks_model_and_capability() {
        let stemgen = REALTIME_STEMS_MODEL_STEMGENRT;
        let htdemucs = REALTIME_STEMS_MODEL_HTDEMUCS;
        let passed_stemgen = test_capability(stemgen, true);
        let failed_stemgen = test_capability(stemgen, false);
        let passed_htdemucs = test_capability(htdemucs, true);

        // Disabling is always allowed, including while switching models.
        assert!(enable_allowed(true, stemgen, false, stemgen, None));
        assert!(enable_allowed(true, stemgen, false, htdemucs, None));
        assert!(enable_allowed(false, stemgen, false, stemgen, None));

        // Re-saving an enabled opt-in for the same model needs no fresh proof.
        assert!(enable_allowed(true, stemgen, true, stemgen, None));
        assert!(enable_allowed(
            true,
            stemgen,
            true,
            stemgen,
            Some(&failed_stemgen)
        ));

        // Enabling or switching models requires a capability for that model.
        assert!(!enable_allowed(false, stemgen, true, stemgen, None));
        assert!(!enable_allowed(
            false,
            stemgen,
            true,
            stemgen,
            Some(&failed_stemgen)
        ));
        assert!(!enable_allowed(
            false,
            stemgen,
            true,
            htdemucs,
            Some(&passed_stemgen)
        ));
        assert!(enable_allowed(
            false,
            stemgen,
            true,
            htdemucs,
            Some(&passed_htdemucs)
        ));
        assert!(!enable_allowed(
            true,
            stemgen,
            true,
            htdemucs,
            Some(&passed_stemgen)
        ));
        assert!(enable_allowed(
            true,
            stemgen,
            true,
            htdemucs,
            Some(&passed_htdemucs)
        ));
    }

    #[test]
    fn allows_for_requires_matching_model_and_passed_capability() {
        let passed = test_capability(REALTIME_STEMS_MODEL_STEMGENRT, true);
        let failed = test_capability(REALTIME_STEMS_MODEL_STEMGENRT, false);

        assert!(passed.allows_for(REALTIME_STEMS_MODEL_STEMGENRT));
        assert!(!passed.allows_for(REALTIME_STEMS_MODEL_HTDEMUCS));
        assert!(!failed.allows_for(REALTIME_STEMS_MODEL_STEMGENRT));
        assert!(!failed.allows_for(REALTIME_STEMS_MODEL_HTDEMUCS));
    }

    #[test]
    #[cfg(all(
        feature = "stems",
        feature = "stems-webgpu",
        not(target_os = "android")
    ))]
    fn failed_htdemucs_probe_supersedes_pass_without_erasing_saved_opt_in() {
        let model = REALTIME_STEMS_MODEL_HTDEMUCS;
        let mut host = SettingsHost {
            realtime_stems: true,
            realtime_stems_model: model.into(),
            ..SettingsHost::default()
        };
        // An unmeasured saved opt-in works across launches.
        assert_eq!(host.live_realtime_stems_model(), Some(model));
        let generation = host.begin_realtime_probe(model);
        assert_eq!(host.live_realtime_stems_model(), None);
        host.finish_realtime_probe(model, generation, &test_capability(model, true))
            .unwrap();
        assert_eq!(host.live_realtime_stems_model(), Some(model));

        let transport = SettingsTransport {
            host: Arc::new(Mutex::new(host)),
        };
        // A file cannot serve as the model directory. Exercise a real
        // resolver failure without any network or model inference.
        let not_a_directory = tempfile::NamedTempFile::new().unwrap();
        let events = std::cell::RefCell::new(Vec::new());
        transport.benchmark_realtime_stems_in(not_a_directory.path(), model, |event| {
            events.borrow_mut().push(event);
        });
        let [failure]: [RealtimeStemsBenchmarkProgress; 1] =
            events.into_inner().try_into().expect("one terminal event");
        assert_eq!(failure.model, model);
        assert!(failure.error.unwrap().contains("create models root"));
        assert!(failure.capability.is_none());

        let mut host = transport.host.lock().unwrap();
        assert!(settings_from_host(&host).realtime_stems);
        assert_eq!(host.live_realtime_stems_model(), None);
        // Benchmarking a different model must not forget this failure.
        let other = REALTIME_STEMS_MODEL_STEMGENRT;
        let other_generation = host.begin_realtime_probe(other);
        host.finish_realtime_probe(other, other_generation, &test_capability(other, true))
            .unwrap();
        assert_eq!(host.live_realtime_stems_model(), None);
        let slower = host.begin_realtime_probe(model);
        host.finish_realtime_probe(model, slower, &test_capability(model, false))
            .unwrap();
        assert_eq!(host.live_realtime_stems_model(), None);
        host.realtime_stems_model = other.into();
        assert_eq!(host.live_realtime_stems_model(), Some(other));
        host.realtime_stems = false;
        assert_eq!(host.live_realtime_stems_model(), None);
    }

    #[test]
    #[cfg(feature = "stems")]
    fn cleared_models_do_not_accept_an_inflight_benchmark_result() {
        let model = REALTIME_STEMS_MODEL_STEMGENRT;
        let mut host = SettingsHost::default();
        let generation = host.begin_realtime_probe(model);
        host.realtime_probes.clear();
        assert!(host
            .finish_realtime_probe(model, generation, &test_capability(model, true))
            .is_err());
        assert!(host.realtime_capability_for(model).is_none());
    }

    #[test]
    #[cfg(feature = "stems")]
    fn saved_opt_in_survives_reload_without_a_stored_measurement() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("settings.json");
        let mut host = SettingsHost::default();
        let mut requested = sample_settings();
        requested.realtime_stems = true;
        apply_to_host(&mut host, requested).expect("apply");
        write_settings_file(&path, &settings_from_host(&host)).expect("write");

        let bytes = std::fs::read(&path).expect("read");
        let value: serde_json::Value = serde_json::from_slice(&bytes).expect("json");
        assert!(
            value.get("realtime_stems_capability").is_none(),
            "the benchmark stays in memory, not in settings"
        );

        let loaded = load_host(&path);
        assert!(loaded.realtime_probes.is_empty());
        assert!(
            loaded.realtime_stems,
            "the opt-in survives the launch; no re-benchmark prompt"
        );
    }
}
