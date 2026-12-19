//! The library's cmd/evt pair on the shared typed [`event_bus::EventBus`].

use crate::LibraryError;
use crate::Result;
use bus_api::Command;
use bus_api::CommandTarget;
use bus_api::Event;
use bus_api::EventTopic;
use event_bus::EventBus;
use event_bus::Subscriber;
use library_core::AnalysisDurationMode;
use std::sync::Arc;
use std::sync::Mutex;

/// Shared bus type: one command/event pair carries the engine's, the library's
/// and the controller's messages, so a host subscribes once.
pub type LibraryBus = EventBus<Command, Event>;

/// Host-owned cloneable bus handle + the config the worker reads.
///
/// Hosts create this once, inject clones into [`crate::LibraryManager`] via
/// `set_buses`, and keep a handle so the engine/controller can publish without
/// locking the DB mutex.
///
/// `analysis_duration` is the worker default for `AnalyzeTrack` when the cmd
/// does not override duration (shared with engine/settings at session start).
/// `stems_format` / `stems_model` / `stems_root` / `models_root` configure the
/// standalone `GenerateStems` action and the stem cache read on deck load.
/// Default offline separation model (HTDemucs ONNX).
pub const DEFAULT_STEMS_MODEL: &str = "htdemucs_mixxx_v1";
/// Optional SCNet int8 ONNX (spectrogram I/O, faster segments).
pub const SCNET_STEMS_MODEL: &str = "scnet_int8_v1";
/// Built-in separation models selectable from Settings → Library.
pub const STEM_MODELS: [&str; 2] = [DEFAULT_STEMS_MODEL, SCNET_STEMS_MODEL];
/// Default SCNet segment overlap percentage (Fast).
pub const DEFAULT_SCNET_OVERLAP: &str = "50";
/// Legacy High quality SCNet overlap, kept only for cache backend identity.
pub const LEGACY_SCNET_OVERLAP: &str = "75";
/// Accepted SCNet overlap percentages: High quality (75%) and Fast (50%).
pub const SCNET_OVERLAPS: [&str; 2] = ["75", "50"];

/// Normalize a requested SCNet overlap to an accepted value; unknown → 50.
pub fn normalize_scnet_overlap(overlap: &str) -> &'static str {
    let overlap = overlap.trim();
    if overlap == LEGACY_SCNET_OVERLAP {
        LEGACY_SCNET_OVERLAP
    } else {
        DEFAULT_SCNET_OVERLAP
    }
}

fn normalize_stems_format(format: &str) -> String {
    match format {
        "flac" => "flac".to_string(),
        _ => "opus".to_string(),
    }
}

fn normalize_stems_model(model: &str) -> String {
    match model {
        SCNET_STEMS_MODEL => SCNET_STEMS_MODEL.to_string(),
        _ => DEFAULT_STEMS_MODEL.to_string(),
    }
}

/// One atomic snapshot of the offline stem generation settings.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StemSettings {
    pub format: String,
    pub model: String,
    pub scnet_overlap: String,
}

impl Default for StemSettings {
    fn default() -> Self {
        Self {
            format: "opus".to_string(),
            model: DEFAULT_STEMS_MODEL.to_string(),
            scnet_overlap: normalize_scnet_overlap(DEFAULT_SCNET_OVERLAP).to_string(),
        }
    }
}

#[derive(Clone)]
pub struct LibraryBuses {
    buses: EventBus<Command, Event>,
    analysis_duration: Arc<Mutex<AnalysisDurationMode>>,
    /// Silence threshold (dBFS) cue detection uses for load-time analysis.
    cue_threshold_db: Arc<Mutex<f32>>,
    stems_settings: Arc<Mutex<StemSettings>>,
    stems_root: Arc<Mutex<std::path::PathBuf>>,
    models_root: Arc<Mutex<std::path::PathBuf>>,
    /// Serial stem-job queue. `GenerateStems` cmds enqueue a track id here and a
    /// single dedicated thread drains them one at a time — Demucs/ONNX passes
    /// are memory-heavy, so the old spawn-a-thread-per-cmd could OOM on bulk
    /// queues. Installed by [`crate::spawn_library_worker`]; `None` before that
    /// (cmd handlers fall back to a one-off thread).
    stem_queue: Arc<Mutex<Option<std::sync::mpsc::Sender<String>>>>,
}

impl LibraryBuses {
    /// Create a private cmd/evt pair (tests, offline hosts).
    pub fn new() -> Self {
        Self::with_bus(EventBus::new())
    }

    /// Attach to the process-wide bus the engine and controller already use.
    pub fn with_bus(bus: EventBus<Command, Event>) -> Self {
        Self {
            buses: bus,
            analysis_duration: Arc::new(Mutex::new(AnalysisDurationMode::default())),
            cue_threshold_db: Arc::new(Mutex::new(library_core::DEFAULT_CUE_THRESHOLD_DB)),
            stems_settings: Arc::new(Mutex::new(StemSettings::default())),
            stems_root: Arc::new(Mutex::new(std::path::PathBuf::from("stems"))),
            models_root: Arc::new(Mutex::new(std::path::PathBuf::from("models"))),
            stem_queue: Arc::new(Mutex::new(None)),
        }
    }

    /// Move one command to its owning worker.
    ///
    /// The bus hands the command back when no worker owns it (or the lane is
    /// closed or poisoned), so a caller that can still act on it keeps it. The
    /// `crate::Result<()>` wrappers above this one map the reason into
    /// [`LibraryError`] and drop the payload; reach for [`Self::bus`] when the
    /// command itself matters.
    pub fn publish_cmd(
        &self,
        command: Command,
    ) -> std::result::Result<(), event_bus::CommandPublishError<Command>> {
        self.buses.publish_cmd(command)
    }

    /// Publish an egress event.
    pub fn publish_evt(&self, event: Event) -> Result<()> {
        self.buses
            .publish_evt(event)
            .map(|_report| ())
            .map_err(bus_err)
    }

    /// Claim the library worker's inbox.
    ///
    /// Always [`CommandTarget::Library`] labelled `"library"`: the worker that
    /// drains library commands is the only owner this target can have, so a
    /// second one fails instead of competing for messages.
    pub fn subscribe_cmd(&self) -> Result<Subscriber<Command>> {
        self.buses
            .subscribe_cmd(CommandTarget::Library, "library")
            .map_err(bus_err)
    }

    /// Subscribe to every egress event (UI / bridge / engine ack sync).
    ///
    /// `label` identifies the observer in [`event_bus::BusDiagnostics`].
    pub fn subscribe_evt(&self, label: &'static str) -> Result<Subscriber<Arc<Event>>> {
        self.buses.subscribe_evt(label).map_err(bus_err)
    }

    /// Subscribe to the events whose topic is in `topics`.
    pub fn subscribe_evt_topics(
        &self,
        label: &'static str,
        topics: &[EventTopic],
    ) -> Result<Subscriber<Arc<Event>>> {
        self.buses
            .subscribe_evt_topics(label, topics)
            .map_err(bus_err)
    }

    /// Clone handle to the shared bus (hosts that publish outside these setters).
    pub fn bus(&self) -> EventBus<Command, Event> {
        self.buses.clone()
    }

    /// Update default analysis duration used by AnalyzeTrack cmds.
    pub fn set_analysis_duration(&self, duration: AnalysisDurationMode) {
        *self
            .analysis_duration
            .lock()
            .unwrap_or_else(|e| e.into_inner()) = duration;
    }

    /// Update the cue-detection silence threshold (dBFS), clamped to the
    /// [`library_core::MIN_CUE_THRESHOLD_DB`]…[`library_core::MAX_CUE_THRESHOLD_DB`] range.
    pub fn set_cue_threshold_db(&self, threshold_db: f32) {
        let threshold_db = if threshold_db.is_finite() {
            threshold_db.clamp(
                library_core::MIN_CUE_THRESHOLD_DB,
                library_core::MAX_CUE_THRESHOLD_DB,
            )
        } else {
            library_core::DEFAULT_CUE_THRESHOLD_DB
        };
        *self
            .cue_threshold_db
            .lock()
            .unwrap_or_else(|e| e.into_inner()) = threshold_db;
    }

    /// Current cue-detection threshold (dBFS).
    pub fn cue_threshold_db(&self) -> f32 {
        *self
            .cue_threshold_db
            .lock()
            .unwrap_or_else(|e| e.into_inner())
    }

    /// Replace all three stem settings as one atomic snapshot.
    pub fn set_stems_settings(
        &self,
        format: impl Into<String>,
        model: impl Into<String>,
        scnet_overlap: impl Into<String>,
    ) {
        let format = format.into();
        let model = model.into();
        let overlap = scnet_overlap.into();
        let next = StemSettings {
            format: normalize_stems_format(&format),
            model: normalize_stems_model(&model),
            scnet_overlap: normalize_scnet_overlap(&overlap).to_string(),
        };
        *self
            .stems_settings
            .lock()
            .unwrap_or_else(|e| e.into_inner()) = next;
    }

    /// Stem cache codec (`opus` | `flac`). AAC is normalized to opus until encode ships.
    pub fn set_stems_format(&self, format: impl Into<String>) {
        let format = format.into();
        let normalized = normalize_stems_format(&format);
        self.stems_settings
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .format = normalized;
    }

    /// Separation model id (`htdemucs_mixxx_v1` | `scnet_int8_v1`).
    pub fn set_stems_model(&self, model: impl Into<String>) {
        let model = model.into();
        let normalized = normalize_stems_model(&model);
        self.stems_settings
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .model = normalized;
    }

    /// SCNet segment overlap (`"50"` default | `"75"` high quality).
    pub fn set_stems_scnet_overlap(&self, overlap: impl Into<String>) {
        let overlap = overlap.into();
        let normalized = normalize_scnet_overlap(&overlap).to_string();
        self.stems_settings
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .scnet_overlap = normalized;
    }

    /// Root directory for stem caches (`{root}/{fnv64(track_id)}/`).
    pub fn set_stems_root(&self, root: std::path::PathBuf) {
        *self.stems_root.lock().unwrap_or_else(|e| e.into_inner()) = root;
    }

    /// Root directory for HTDemucs ONNX weights.
    pub fn set_models_root(&self, root: std::path::PathBuf) {
        *self.models_root.lock().unwrap_or_else(|e| e.into_inner()) = root;
    }

    /// Consistent snapshot of format, model and SCNet overlap.
    pub fn stems_settings(&self) -> StemSettings {
        self.stems_settings
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
    }

    /// Current stem cache codec (`opus` | `flac`).
    pub fn stems_format(&self) -> String {
        self.stems_settings().format
    }

    /// Current separation model id.
    pub fn stems_model(&self) -> String {
        self.stems_settings().model
    }

    /// Current SCNet segment overlap (`"75"` | `"50"`).
    pub fn stems_scnet_overlap(&self) -> String {
        self.stems_settings().scnet_overlap
    }

    /// Clone of the configured stems root.
    pub fn stems_root(&self) -> std::path::PathBuf {
        self.stems_root
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
    }

    /// Clone of the configured models root.
    pub fn models_root(&self) -> std::path::PathBuf {
        self.models_root
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone()
    }

    /// Install the serial stem-job queue sender (called by the worker spawn).
    pub(crate) fn set_stem_queue(&self, tx: std::sync::mpsc::Sender<String>) {
        *self.stem_queue.lock().unwrap_or_else(|e| e.into_inner()) = Some(tx);
    }

    /// Enqueue a stem job. Returns false when no serial queue is installed.
    pub(crate) fn queue_stem(&self, track_id: String) -> bool {
        self.stem_queue
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
            .map(|tx| tx.send(track_id).is_ok())
            .unwrap_or(false)
    }

    pub(crate) fn analysis_duration_arc(&self) -> Arc<Mutex<AnalysisDurationMode>> {
        Arc::clone(&self.analysis_duration)
    }
}

impl Default for LibraryBuses {
    fn default() -> Self {
        Self::new()
    }
}

fn bus_err(e: event_bus::BusError) -> LibraryError {
    LibraryError::Io(std::io::Error::other(e.to_string()))
}

/// Report a refused command where the return type cannot carry the payload.
///
/// `LibraryError` lives in `library-core`, which cannot name a bus-api command,
/// so this keeps the typed reason and drops the payload. Callers that must keep
/// the command use [`LibraryBuses::publish_cmd`], which returns it.
pub(crate) fn cmd_err(err: event_bus::CommandPublishError<Command>) -> LibraryError {
    LibraryError::Backend {
        backend: "bus",
        message: err.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cue_threshold_defaults_and_clamps() {
        let buses = LibraryBuses::new();
        assert_eq!(
            buses.cue_threshold_db(),
            library_core::DEFAULT_CUE_THRESHOLD_DB
        );
        buses.set_cue_threshold_db(-72.0);
        assert_eq!(buses.cue_threshold_db(), -72.0);
        buses.set_cue_threshold_db(-10.0);
        assert_eq!(buses.cue_threshold_db(), -30.0);
        buses.set_cue_threshold_db(f32::NAN);
        assert_eq!(
            buses.cue_threshold_db(),
            library_core::DEFAULT_CUE_THRESHOLD_DB
        );
    }

    #[test]
    fn stems_scnet_overlap_defaults_and_normalizes() {
        let buses = LibraryBuses::new();
        assert_eq!(buses.stems_scnet_overlap(), "50");
        buses.set_stems_scnet_overlap("75");
        assert_eq!(buses.stems_scnet_overlap(), "75");
        buses.set_stems_scnet_overlap("50");
        assert_eq!(buses.stems_scnet_overlap(), "50");
        buses.set_stems_scnet_overlap("25");
        assert_eq!(buses.stems_scnet_overlap(), "50");
        buses.set_stems_scnet_overlap("abc");
        assert_eq!(buses.stems_scnet_overlap(), "50");
    }

    #[test]
    fn stems_model_defaults_and_normalizes() {
        let buses = LibraryBuses::new();
        assert_eq!(buses.stems_model(), DEFAULT_STEMS_MODEL);
        buses.set_stems_model(SCNET_STEMS_MODEL);
        assert_eq!(buses.stems_model(), SCNET_STEMS_MODEL);
        buses.set_stems_model("unknown");
        assert_eq!(buses.stems_model(), DEFAULT_STEMS_MODEL);
    }

    #[test]
    fn stems_settings_snapshot_never_mixes_old_and_new_values() {
        let buses = LibraryBuses::new();
        assert_eq!(
            buses.stems_settings(),
            StemSettings {
                format: "opus".into(),
                model: DEFAULT_STEMS_MODEL.into(),
                scnet_overlap: "50".into(),
            }
        );
        let saw_partial = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let stop = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let reader = {
            let buses = buses.clone();
            let saw_partial = Arc::clone(&saw_partial);
            let stop = Arc::clone(&stop);
            std::thread::spawn(move || {
                while !stop.load(std::sync::atomic::Ordering::Relaxed) {
                    let snapshot = buses.stems_settings();
                    let matches_old = snapshot.format == "opus"
                        && snapshot.model == DEFAULT_STEMS_MODEL
                        && snapshot.scnet_overlap == "50";
                    let matches_new = snapshot.format == "flac"
                        && snapshot.model == SCNET_STEMS_MODEL
                        && snapshot.scnet_overlap == "75";
                    if !matches_old && !matches_new {
                        saw_partial.store(true, std::sync::atomic::Ordering::Relaxed);
                    }
                }
            })
        };
        for _ in 0..500 {
            buses.set_stems_settings("flac", SCNET_STEMS_MODEL, "75");
            let snapshot = buses.stems_settings();
            assert!(snapshot.format == "flac");
            assert!(snapshot.model == SCNET_STEMS_MODEL);
            assert!(snapshot.scnet_overlap == "75");
            buses.set_stems_settings("opus", DEFAULT_STEMS_MODEL, "50");
        }
        stop.store(true, std::sync::atomic::Ordering::Relaxed);
        reader.join().expect("reader thread");
        assert!(
            !saw_partial.load(std::sync::atomic::Ordering::Relaxed),
            "a reader observed a mixed snapshot"
        );
    }

    #[test]
    fn subscription_open_before_publish_receives_commands() {
        let buses = LibraryBuses::new();
        let mut cmd = buses.subscribe_cmd().expect("cmd subscription");
        buses
            .publish_cmd(Command::RefreshTrack(bus_api::RefreshTrack {
                track_id: "t1".into(),
            }))
            .expect("publish");
        assert_eq!(
            cmd.recv_timeout(std::time::Duration::from_millis(200))
                .expect("recv"),
            Some(Command::RefreshTrack(bus_api::RefreshTrack {
                track_id: "t1".into()
            }))
        );
    }
}
