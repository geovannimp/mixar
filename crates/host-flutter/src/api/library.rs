//! FRB `LibraryTransport`: browse collections + tracks (shared Tauri `library.db`).

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use audio_core::{peaks_to_rgb_bytes, WaveformChannelMode};
use bus_api::AnalyzeTrack;
use bus_api::Command;
use bus_api::DeleteTrackLoop;
use bus_api::Event;
use bus_api::GenerateStems;
use bus_api::RefreshTrack;
use bus_api::SaveBeatGrid;
use bus_api::SaveTrackLoop;
use library::{
    dir_size, read_artwork, spawn_library_worker, sqlite_db_bytes, ExportSession,
    HistoryExportFormat, HistorySettings, LibraryBuses, LibraryConfig, LibraryManager,
    LibraryWorker, NewCollection, SamplerBankRecord, TagWriteBack, TrackId, TrackMetadataEdit,
    WritableLibrary,
};
use library_core::{
    AnalysisDurationMode, AudioSource, Collection, CollectionConfig, CollectionEntryId,
    CollectionId, CollectionType, ExportOptions, Exportable as _, Library, Migratable,
    MigrateOptions, UpdateCollection,
};

use crate::api::bus::BusTransport;
use crate::bridge::BridgeResult;

/// Closed colour label crossing the FRB boundary.
///
/// Mirrors `library_core::ColorLabel` so the UI can switch exhaustively instead
/// of handling free-form strings.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LibraryColorLabel {
    Pink,
    Red,
    Orange,
    Yellow,
    Green,
    Aqua,
    Blue,
    Purple,
}

impl From<library_core::ColorLabel> for LibraryColorLabel {
    fn from(value: library_core::ColorLabel) -> Self {
        match value {
            library_core::ColorLabel::Pink => Self::Pink,
            library_core::ColorLabel::Red => Self::Red,
            library_core::ColorLabel::Orange => Self::Orange,
            library_core::ColorLabel::Yellow => Self::Yellow,
            library_core::ColorLabel::Green => Self::Green,
            library_core::ColorLabel::Aqua => Self::Aqua,
            library_core::ColorLabel::Blue => Self::Blue,
            library_core::ColorLabel::Purple => Self::Purple,
        }
    }
}

impl From<LibraryColorLabel> for library_core::ColorLabel {
    fn from(value: LibraryColorLabel) -> Self {
        match value {
            LibraryColorLabel::Pink => Self::Pink,
            LibraryColorLabel::Red => Self::Red,
            LibraryColorLabel::Orange => Self::Orange,
            LibraryColorLabel::Yellow => Self::Yellow,
            LibraryColorLabel::Green => Self::Green,
            LibraryColorLabel::Aqua => Self::Aqua,
            LibraryColorLabel::Blue => Self::Blue,
            LibraryColorLabel::Purple => Self::Purple,
        }
    }
}

/// Offline analysis depth for library worker configuration.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LibraryAnalysisDurationSetting {
    Fast,
    Precise,
    Complete,
}

impl From<LibraryAnalysisDurationSetting> for AnalysisDurationMode {
    fn from(value: LibraryAnalysisDurationSetting) -> Self {
        match value {
            LibraryAnalysisDurationSetting::Fast => Self::Fast,
            LibraryAnalysisDurationSetting::Precise => Self::Precise,
            LibraryAnalysisDurationSetting::Complete => Self::Complete,
        }
    }
}

/// Sampler bank row for deck default-bank pickers.
#[derive(Clone, Debug)]
pub struct SamplerBankInfo {
    pub id: String,
    pub name: String,
    pub play_mode: Option<SamplerPlayMode>,
    pub sort_index: i32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SamplerPlayMode {
    Oneshot,
    Hold,
    Loop,
}

impl From<SamplerBankRecord> for SamplerBankInfo {
    fn from(bank: SamplerBankRecord) -> Self {
        Self {
            id: bank.id,
            name: bank.name,
            play_mode: bank.play_mode.map(|m| match m {
                library::SamplerPlayMode::Oneshot => SamplerPlayMode::Oneshot,
                library::SamplerPlayMode::Hold => SamplerPlayMode::Hold,
                library::SamplerPlayMode::Loop => SamplerPlayMode::Loop,
            }),
            sort_index: bank.sort_index,
        }
    }
}

/// Disk usage for Mixar-managed caches under app support / library.db.
#[derive(Clone, Debug)]
pub struct StorageUsage {
    pub stems_bytes: u64,
    pub models_bytes: u64,
    pub waveform_bytes: u64,
    /// Library catalog / tags / analysis in `library.db` (excludes waveform blob bytes).
    pub metadata_bytes: u64,
}

/// Collection row for the Flutter collections pane (mirrors Tauri `CollectionSummary`).
#[derive(Clone, Debug)]
pub struct LibraryCollectionSummary {
    pub id: String,
    pub name: String,
    pub kind: String,
    pub path: Option<String>,
    pub track_count: u32,
    /// Playlist keeps a manual order (`false` for folders and unordered crates).
    pub sortable: Option<bool>,
}

/// Track row for the Flutter track table (mirrors Tauri / `bus_api::TrackSummary`).
#[derive(Clone, Debug, Default)]
pub struct LibraryTrackSummary {
    /// Playlist entry row id; unset for folder path-prefix tracks.
    pub entry_id: Option<String>,
    pub id: String,
    pub display_name: String,
    pub artist: Option<String>,
    pub title: Option<String>,
    pub album: Option<String>,
    pub genre: Option<String>,
    pub bpm: Option<f64>,
    pub key: Option<String>,
    pub duration_ms: Option<i32>,
    pub path: String,
    pub isrc: Option<String>,
    /// Star rating 1–5; `None` means unrated.
    pub rating: Option<u8>,
    /// Track energy level, 1–10, as stored in the library.
    pub energy: Option<u8>,
    pub comment: Option<String>,
    pub year: Option<u16>,
    pub track_number: Option<u16>,
    pub disc_number: Option<u16>,
    /// Closed colour label; `None` means no label.
    pub color_label: Option<LibraryColorLabel>,
    /// Cover thumbnail (JPEG, at most `library::ARTWORK_UI_EDGE_PX` on its
    /// longest edge) when loaded via [`LibraryTransport::get_track`].
    /// Lists leave this `None` until artwork is persisted in the library DB.
    pub artwork: Option<Vec<u8>>,
}

/// Result of adding a folder collection and syncing it.
#[derive(Clone, Debug)]
pub struct AddFolderCollectionResult {
    pub collection: LibraryCollectionSummary,
    pub added: u32,
    pub updated: u32,
    pub skipped: u32,
    pub failed: u32,
}

/// Result of queueing collection-wide analysis onto the library cmd bus.
#[derive(Clone, Debug)]
pub struct AnalyzeCollectionResult {
    /// Analysis target ids, in bus publish order (already marked analyzing by the caller).
    pub queued_track_ids: Vec<String>,
    /// Stem job ids, in bus publish order (caller marks them generating).
    pub stem_track_ids: Vec<String>,
}

/// Path lookup hit: original request path + resolved track summary.
#[derive(Clone, Debug)]
pub struct ResolvedLibraryTrack {
    pub request_path: String,
    pub track: LibraryTrackSummary,
}

/// Packed mono RGB peaks (`count × 3` uint8 bytes).
#[derive(Clone, Debug)]
pub struct WaveformPeaks {
    pub count: u32,
    pub rgb: Vec<u8>,
    pub start_ms: i32,
    pub end_ms: i32,
}

/// Beat-grid overlay segment.
#[derive(Clone, Debug)]
pub struct BeatGridSegmentData {
    pub start_time_ms: i64,
    pub bpm: f64,
    pub beats_per_bar: u8,
    pub beat_unit: u8,
    pub start_beat_index: i64,
    pub beats_to_next: Option<i64>,
    pub downbeat_offset_beats: u8,
}

#[derive(Clone, Debug)]
pub struct BeatGridData {
    pub bpm: Option<f64>,
    pub first_beat_ms: i64,
    pub beats_per_bar: u8,
    pub beat_unit: u8,
    pub first_downbeat_ms: i64,
    /// Number of tempo segments in the canonical grid.
    pub segment_count: i32,
    pub segments: Vec<BeatGridSegmentData>,
}

/// Performance history session row for the Flutter History pane.
#[derive(Clone, Debug)]
pub struct HistorySessionSummary {
    pub id: String,
    pub title: String,
    pub started_at: String,
    pub last_activity_at: String,
    pub closed: bool,
    pub entry_count: u32,
}

/// One distinct track previewed on a history session row.
#[derive(Clone, Debug)]
pub struct HistorySessionPreviewTrack {
    pub track_id: Option<String>,
    pub location: String,
}

/// Cover tracks and BPM span for a history session row.
#[derive(Clone, Debug, Default)]
pub struct HistorySessionPreview {
    pub tracks: Vec<HistorySessionPreviewTrack>,
    pub min_bpm: Option<f64>,
    pub max_bpm: Option<f64>,
}

/// One committed play in a history session.
#[derive(Clone, Debug)]
pub struct HistoryEntryInfo {
    pub id: String,
    pub deck: u16,
    pub track_id: Option<String>,
    pub location: String,
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub duration_sec: Option<i32>,
    pub bpm: Option<f64>,
    pub key: Option<String>,
    pub isrc: Option<String>,
    pub started_at: String,
    pub ended_at: Option<String>,
    pub played_duration_ms: Option<i64>,
}

/// Prompt shown on app launch when the last session is still inside the idle window.
#[derive(Clone, Debug)]
pub struct HistoryRestorePromptInfo {
    pub session_id: String,
    pub title: String,
    pub last_activity_at: String,
}

/// Derived export format for history sessions.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HistoryExportFormatSetting {
    Csv,
    M3u8,
    Txt,
}

impl From<HistoryExportFormatSetting> for HistoryExportFormat {
    fn from(value: HistoryExportFormatSetting) -> Self {
        match value {
            HistoryExportFormatSetting::Csv => Self::Csv,
            HistoryExportFormatSetting::M3u8 => Self::M3u8,
            HistoryExportFormatSetting::Txt => Self::Txt,
        }
    }
}

/// Summary of a Mixxx database, used to confirm an import.
#[derive(Clone, Debug)]
pub struct MixxxImportPreview {
    pub db_path: String,
    pub track_count: u32,
    pub missing_file_count: u32,
    pub playlist_count: u32,
    pub crate_count: u32,
    pub folder_count: u32,
}

/// Outcome of importing a Mixxx library.
#[derive(Clone, Debug)]
pub struct MixxxImportReport {
    pub tracks_added: u32,
    pub tracks_updated: u32,
    pub tracks_missing_files: u32,
    pub folders_imported: u32,
    pub playlists_imported: u32,
    pub crates_imported: u32,
    pub collections_skipped: u32,
    pub failed: u32,
    pub errors: Vec<String>,
}

/// Summary of a Rekordbox `master.db`, used to confirm an import.
#[derive(Clone, Debug)]
pub struct RekordboxImportPreview {
    pub db_path: String,
    pub track_count: u32,
    pub missing_file_count: u32,
    pub playlist_count: u32,
    pub smart_playlist_count: u32,
    pub folder_count: u32,
    pub hot_cue_count: u32,
    pub loop_count: u32,
}

/// Outcome of importing a Rekordbox library.
#[derive(Clone, Debug)]
pub struct RekordboxImportReport {
    pub tracks_added: u32,
    pub tracks_updated: u32,
    pub tracks_missing_files: u32,
    pub playlists_imported: u32,
    pub collections_skipped: u32,
    pub hot_cues_imported: u32,
    pub loops_imported: u32,
    pub failed: u32,
    pub errors: Vec<String>,
}

/// One non-fatal CDJ export note, with what it is about.
///
/// `subject` is `None` for the drive itself and names the item otherwise.
#[derive(Clone, Debug)]
pub struct CdjExportWarning {
    pub subject: Option<String>,
    pub message: String,
}

/// Outcome of exporting the library into the Pioneer CDJ/XDJ USB layout.
#[derive(Clone, Debug)]
pub struct CdjExportReport {
    pub tracks: u32,
    pub tracks_reused: u32,
    pub playlists: u32,
    pub folders: u32,
    pub bytes_copied: u64,
    pub errors: Vec<String>,
    pub warnings: Vec<CdjExportWarning>,
}

/// Saturating `usize` → `u32`. Counts are far below `u32::MAX` in practice; a
/// saturated value is clearer than the wraparound a plain `as` cast would give.
fn count_u32(value: usize) -> u32 {
    u32::try_from(value).unwrap_or(u32::MAX)
}

/// Default Mixxx database path for the current OS, when it exists.
pub fn mixxx_default_database_path() -> Option<String> {
    library_adapters::default_database_path().map(|path| path.to_string_lossy().into_owned())
}

/// Read-only summary of a Mixxx database, used to confirm an import.
pub fn mixxx_import_preview(db_path: String) -> Result<MixxxImportPreview, String> {
    let library = library_adapters::MixxxLibrary::open(&db_path).bridge()?;
    let preview = library.preview();
    Ok(MixxxImportPreview {
        db_path,
        track_count: count_u32(preview.track_count),
        missing_file_count: count_u32(preview.missing_file_count),
        playlist_count: count_u32(preview.playlist_count),
        crate_count: count_u32(preview.crate_count),
        folder_count: count_u32(preview.folder_count),
    })
}

/// Default Rekordbox database path for this machine, when it exists.
pub fn rekordbox_default_database_path() -> Option<String> {
    library_adapters::rekordbox_default_database_path()
        .map(|path| path.to_string_lossy().into_owned())
}

/// Read-only summary of a Rekordbox `master.db`, used to confirm an import.
pub fn rekordbox_import_preview(db_path: String) -> Result<RekordboxImportPreview, String> {
    let library = library_adapters::RekordboxLibrary::open(&db_path).bridge()?;
    let preview = library.preview();
    Ok(RekordboxImportPreview {
        db_path,
        track_count: count_u32(preview.track_count),
        missing_file_count: count_u32(preview.missing_file_count),
        playlist_count: count_u32(preview.playlist_count),
        smart_playlist_count: count_u32(preview.smart_playlist_count),
        folder_count: count_u32(preview.folder_count),
        hot_cue_count: count_u32(preview.hot_cue_count),
        loop_count: count_u32(preview.loop_count),
    })
}

/// Host-owned library handle exposed to Dart via FRB methods.
#[flutter_rust_bridge::frb(opaque)]
pub struct LibraryTransport {
    // shortcut: Mutex serializes browse calls per transport. Upgrade to a
    // read-capable manager / connection pool if concurrent queries matter.
    library: Arc<Mutex<LibraryManager>>,
    buses: LibraryBuses,
    /// Drop joins the worker; must not live inside the manager mutex.
    #[allow(dead_code)]
    worker: LibraryWorker,
}

impl LibraryTransport {
    /// Open (or create) the app-support library (`{app-support}/library.db`).
    ///
    /// Stem and model caches live next to the DB, so they follow the same directory.
    pub fn open(bus: &BusTransport) -> Result<Self, String> {
        Self::open_at(bus, &crate::app_paths::library_db())
    }

    /// Open a library at an explicit path (tests: temp directories).
    pub(crate) fn open_at(bus: &BusTransport, db_path: &Path) -> Result<Self, String> {
        let manager = LibraryManager::open(db_path, LibraryConfig::default()).bridge()?;
        let transport = Self::from_manager(manager, LibraryBuses::with_bus(bus.bus()))?;
        if let Some(parent) = db_path.parent() {
            transport.buses.set_stems_root(parent.join("stems"));
            transport.buses.set_models_root(parent.join("models"));
        }
        Ok(transport)
    }

    /// Open a library at an explicit path on its own bus (tests / offline tools).
    #[cfg(any(test, feature = "test-utils"))]
    pub(crate) fn open_at_on_own_bus(db_path: &Path) -> Result<Self, String> {
        let manager = LibraryManager::open(db_path, LibraryConfig::default()).bridge()?;
        let transport = Self::from_manager(manager, LibraryBuses::new())?;
        if let Some(parent) = db_path.parent() {
            transport.buses.set_stems_root(parent.join("stems"));
            transport.buses.set_models_root(parent.join("models"));
        }
        Ok(transport)
    }

    /// In-memory library on the given bus.
    ///
    /// The bus is explicit on purpose: in the app the library shares the process
    /// bus, so a test that hands the engine one bus and the library another never
    /// exercises commands crossing owners.
    pub fn open_in_memory(bus: &BusTransport) -> Result<Self, String> {
        let manager = LibraryManager::open_in_memory(LibraryConfig::default()).bridge()?;
        Self::from_manager(manager, LibraryBuses::with_bus(bus.bus()))
    }

    /// In-memory library on a private bus, for tests that only exercise the
    /// library itself.
    #[cfg(any(test, feature = "test-utils"))]
    pub(crate) fn open_in_memory_on_own_bus() -> Result<Self, String> {
        let manager = LibraryManager::open_in_memory(LibraryConfig::default()).bridge()?;
        Self::from_manager(manager, LibraryBuses::new())
    }

    fn from_manager(mut manager: LibraryManager, buses: LibraryBuses) -> Result<Self, String> {
        manager.set_buses(buses.clone());
        let library = Arc::new(Mutex::new(manager));
        let worker = spawn_library_worker(Arc::clone(&library)).bridge()?;
        Ok(Self {
            library,
            buses,
            worker,
        })
    }

    /// List all collections with track counts.
    pub fn list_collections(&self) -> Result<Vec<LibraryCollectionSummary>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        let collections = lib.list_collections().bridge()?;
        collections
            .into_iter()
            .map(|c| collection_summary(&lib, c))
            .collect()
    }

    /// List tracks in a collection (artwork left unset — not stored in DB yet).
    pub fn list_collection_entries(
        &self,
        collection_id: String,
    ) -> Result<Vec<LibraryTrackSummary>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        let collection_id = CollectionId::new(collection_id);
        let collection = lib
            .get_collection(&collection_id)
            .bridge()?
            .ok_or_else(|| "collection not found".to_string())?;

        match collection.collection_type() {
            CollectionType::Playlist => {
                let rows = lib
                    .collection_entries_with_sources(&collection_id)
                    .bridge()?;
                Ok(rows
                    .into_iter()
                    .filter_map(|(row, source)| {
                        if let Some(source) = source {
                            track_summary(&source, false).map(|summary| LibraryTrackSummary {
                                entry_id: Some(row.id.as_str().to_string()),
                                ..summary
                            })
                        } else {
                            Some(missing_track_summary(&row))
                        }
                    })
                    .collect())
            }
            CollectionType::Folder => {
                let sources = lib.list_collection_tracks(&collection_id).bridge()?;
                Ok(sources
                    .iter()
                    .filter_map(|s| track_summary(s, false))
                    .collect())
            }
        }
    }

    /// Load one track including embedded artwork when present.
    pub fn get_track(&self, track_id: String) -> Result<Option<LibraryTrackSummary>, String> {
        let source = {
            let lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.get_track(&TrackId::new(track_id)).bridge()?
        };
        Ok(source.as_ref().and_then(|s| track_summary(s, true)))
    }

    /// Imported Serato baseline plus the plays committed to retained history.
    ///
    /// The lock is held only to read the snapshot; parsing the session files is
    /// file I/O and runs after it is dropped, so a slow disk cannot stall other
    /// library calls.
    pub fn track_play_count(&self, track_id: String) -> Result<i64, String> {
        let snapshot = {
            let lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.play_count_snapshot(&TrackId::new(track_id)).bridge()?
        };
        library::resolve_play_count(&snapshot).bridge()
    }
    /// Add a folder as a collection and sync its tracks.
    pub fn add_folder_collection(
        &self,
        folder_path: String,
        scan_folder_tree: bool,
        name: Option<String>,
    ) -> Result<AddFolderCollectionResult, String> {
        let new_collection = match name.as_deref().map(str::trim).filter(|n| !n.is_empty()) {
            Some(display_name) => NewCollection {
                name: Some(display_name.to_string()),
                config: CollectionConfig::Folder {
                    fs_path: PathBuf::from(&folder_path),
                    scan_folder_tree,
                },
            },
            None => NewCollection::folder_scan(folder_path, scan_folder_tree),
        };
        let collection_id = {
            let mut lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.add_collection(&new_collection).bridge()?.id
        };

        let (scan, summary) = {
            let scan =
                LibraryManager::sync_collection_off_mutex(&self.library, Some(&collection_id))
                    .bridge()?;
            let lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            let collection = lib
                .list_collections()
                .bridge()?
                .into_iter()
                .find(|c| c.id == collection_id)
                .ok_or_else(|| "collection missing after sync".to_string())?;
            let summary = collection_summary(&lib, collection)?;
            (scan, summary)
        };

        Ok(AddFolderCollectionResult {
            collection: summary,
            added: scan.added as u32,
            updated: scan.updated as u32,
            skipped: scan.skipped as u32,
            failed: scan.failed as u32,
        })
    }

    /// Create an empty playlist collection.
    pub fn add_playlist_collection(
        &self,
        name: String,
        sortable: bool,
    ) -> Result<LibraryCollectionSummary, String> {
        let collection = {
            let mut lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.add_collection(&NewCollection::playlist(name.trim(), sortable))
                .bridge()?
        };
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        collection_summary(&lib, collection)
    }

    /// Add a track to a playlist collection. A sortable playlist appends a new
    /// entry (the same track may appear twice); a plain playlist keeps one row
    /// per track. Non-playlist targets error in the core.
    ///
    /// `position` inserts at that index on a sortable playlist (appended when
    /// `None`) and is ignored otherwise.
    pub fn add_collection_entry(
        &self,
        collection_id: String,
        track_id: String,
        position: Option<i32>,
    ) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.add_collection_entry(
            &CollectionId::new(collection_id),
            &TrackId::new(track_id),
            position,
        )
        .bridge()?;
        Ok(())
    }

    /// Replace the order of a sortable playlist's entries.
    ///
    /// `entry_ids` must list the playlist's whole membership exactly once, in
    /// the wanted order. A non-sortable playlist or a stale/incomplete id set
    /// errors in the core, so the stored order can never drift from the rows
    /// the user sees.
    pub fn update_collection_entries(
        &self,
        collection_id: String,
        entry_ids: Vec<String>,
    ) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        let ids: Vec<CollectionEntryId> =
            entry_ids.into_iter().map(CollectionEntryId::new).collect();
        lib.update_collection_entries(&CollectionId::new(collection_id), &ids)
            .bridge()
    }

    /// Delete a collection (folder or playlist). Member tracks that no other
    /// collection references are removed from the pool.
    pub fn rename_collection(&self, collection_id: String, name: String) -> Result<(), String> {
        let name = name.trim();
        if name.is_empty() {
            return Err("collection name must not be empty".into());
        }
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.update_collection(
            &CollectionId::new(collection_id),
            &UpdateCollection::name(name),
        )
        .bridge()
    }

    pub fn delete_collection(&self, collection_id: String) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.delete_collection(&CollectionId::new(collection_id))
            .bridge()
    }

    /// Import a Mixxx library at `db_path` into this transport's manager.
    ///
    /// Reads the Mixxx database outside the manager lock, then migrates into the
    /// user's one library. Missing files are imported as unavailable tracks.
    pub fn import_mixxx_library(&self, db_path: String) -> Result<MixxxImportReport, String> {
        let mixxx = library_adapters::MixxxLibrary::open(&db_path).bridge()?;
        let report = {
            let mut lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            mixxx
                .migrate(&mut *lib, &MigrateOptions::default())
                .bridge()?
        };
        Ok(MixxxImportReport {
            tracks_added: count_u32(report.tracks_added),
            tracks_updated: count_u32(report.tracks_updated),
            tracks_missing_files: count_u32(report.tracks_missing_files),
            folders_imported: count_u32(report.folders_imported),
            playlists_imported: count_u32(report.playlists_imported),
            crates_imported: count_u32(report.crates_imported),
            collections_skipped: count_u32(report.collections_skipped),
            failed: count_u32(report.failed),
            errors: report.errors,
        })
    }

    /// Import a Rekordbox 6/7 library at `db_path` into this transport's manager.
    ///
    /// The SQLCipher database is opened (read-only, from a private copy) outside
    /// the manager lock, then migrated together with its hot cues and loops.
    pub fn import_rekordbox_library(
        &self,
        db_path: String,
    ) -> Result<RekordboxImportReport, String> {
        let rekordbox = library_adapters::RekordboxLibrary::open(&db_path).bridge()?;
        let report = {
            let mut lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            rekordbox
                .migrate(&mut *lib, &MigrateOptions::default())
                .bridge()?
        };
        Ok(RekordboxImportReport {
            tracks_added: count_u32(report.tracks_added),
            tracks_updated: count_u32(report.tracks_updated),
            tracks_missing_files: count_u32(report.tracks_missing_files),
            playlists_imported: count_u32(report.playlists_imported),
            collections_skipped: count_u32(report.collections_skipped),
            hot_cues_imported: count_u32(report.hot_cues_imported),
            loops_imported: count_u32(report.loops_imported),
            failed: count_u32(report.failed),
            errors: report.errors,
        })
    }

    /// Export the selected playlists (and folder collections) into `destination`
    /// in the Pioneer CDJ/XDJ USB layout. `destination` is a mounted USB drive or
    /// a folder; it is created when missing.
    pub fn export_cdj_usb(
        &self,
        destination: String,
        playlists: Vec<String>,
        folders: Vec<String>,
        refresh_files: bool,
    ) -> Result<CdjExportReport, String> {
        let options = ExportOptions {
            playlists: playlists.into_iter().map(CollectionId::from).collect(),
            folders: folders.into_iter().map(CollectionId::from).collect(),
            refresh_files,
        };
        // The exporter reads the manager through the host lock: the session
        // takes that lock only for database reads and decode-cache access, so
        // the export never freezes the rest of the library UI.
        let source = ExportSession::new(&self.library);
        let report = library_adapters::CdjExporter
            .export(&source, Path::new(&destination), &options)
            .bridge()?;
        Ok(CdjExportReport {
            tracks: count_u32(report.tracks),
            tracks_reused: count_u32(report.tracks_reused),
            playlists: count_u32(report.playlists),
            folders: count_u32(report.folders),
            bytes_copied: report.bytes_copied,
            errors: report.errors,
            warnings: report
                .warnings
                .into_iter()
                .map(|warning| CdjExportWarning {
                    subject: warning.subject,
                    message: warning.message,
                })
                .collect(),
        })
    }

    /// Resolve library tracks for the given filesystem paths.
    pub fn resolve_tracks_for_paths(
        &self,
        paths: Vec<String>,
    ) -> Result<Vec<ResolvedLibraryTrack>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        let path_bufs: Vec<PathBuf> = paths.into_iter().map(PathBuf::from).collect();
        let resolved = lib.lookup_file_tracks_at_paths(&path_bufs).bridge()?;
        Ok(resolved
            .into_iter()
            .filter_map(|(request_path, source)| {
                track_summary(&source, false).map(|track| ResolvedLibraryTrack {
                    request_path,
                    track,
                })
            })
            .collect())
    }

    /// Queue analyze for a track via the library cmd bus only (worker emits evt).
    pub fn analyze_track(&self, track_id: String, force: bool) -> Result<(), String> {
        self.buses
            .publish_cmd(Command::AnalyzeTrack(AnalyzeTrack { track_id, force }))
            .bridge()
    }

    /// Queue stem generation for a track via the library cmd bus only.
    ///
    /// Separate from [`Self::analyze_track`]: analysis never generates stems
    /// implicitly. No-op server-side when a valid stem cache already exists.
    pub fn generate_stems(&self, track_id: String) -> Result<(), String> {
        self.buses
            .publish_cmd(Command::GenerateStems(GenerateStems { track_id }))
            .bridge()
    }

    /// Bulk analysis for a collection, fanned out onto the library cmd bus.
    ///
    /// Resolves the target set server-side with the non-force skip rule (tracks
    /// that already carry BPM/key or have an analysis row are skipped), then
    /// publishes one [`Command::AnalyzeTrack`] per target — the same bus path as
    /// single-track analyze, so per-track `TrackProgress` / `TrackAnalyzed`
    /// events flow unchanged. With `generate_stems`, an
    /// [`Command::GenerateStems`] is queued for every file track (stem cache
    /// state is independent of BPM/tags; the serial stem queue no-ops on valid
    /// caches, including native `.stem.mp4` files). Returns the queued analysis
    /// ids so the UI can mark them analyzing up front.
    pub fn analyze_collection(
        &self,
        collection_id: String,
        force: bool,
        generate_stems: bool,
    ) -> Result<AnalyzeCollectionResult, String> {
        let collection_id = CollectionId::new(collection_id);
        let (analyze_ids, stem_ids): (Vec<String>, Vec<String>) = {
            let lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            let analyze = lib
                .collection_analyze_targets(&collection_id, force)
                .bridge()?;
            let stems = if generate_stems {
                lib.collection_file_track_ids(&collection_id).bridge()?
            } else {
                Vec::new()
            };
            (
                analyze
                    .into_iter()
                    .map(|id| id.as_str().to_string())
                    .collect(),
                stems
                    .into_iter()
                    .map(|id| id.as_str().to_string())
                    .collect(),
            )
        };

        // Stems first: the serial stem thread then works in parallel with the
        // cmd worker draining the analysis queue, and `stems_queued` phases
        // land early instead of waiting behind every analysis.
        for track_id in &stem_ids {
            self.buses
                .publish_cmd(Command::GenerateStems(GenerateStems {
                    track_id: track_id.clone(),
                }))
                .bridge()?;
        }
        for track_id in &analyze_ids {
            self.buses
                .publish_cmd(Command::AnalyzeTrack(AnalyzeTrack {
                    track_id: track_id.clone(),
                    force,
                }))
                .bridge()?;
        }
        Ok(AnalyzeCollectionResult {
            queued_track_ids: analyze_ids,
            stem_track_ids: stem_ids,
        })
    }

    /// L0 overview peaks from the library DB (generates overview when missing).
    pub fn get_waveform_overview(&self, track_id: String) -> Result<Option<WaveformPeaks>, String> {
        let id = TrackId::new(track_id);
        LibraryManager::ensure_track_waveform(self.library.as_ref(), &id).bridge()?;
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        let Some(row) = lib.get_track_waveform_overview(&id).bridge()? else {
            return Ok(None);
        };
        let duration_ms = lib
            .get_track(&id)
            .bridge()?
            .and_then(|t| t.metadata().duration_ms)
            .unwrap_or(0);
        Ok(Some(pack_peaks(&row.peaks, 0, duration_ms)))
    }

    /// L1 JIT window peaks from the decode cache (decodes the file if needed).
    pub fn get_waveform_window(
        &self,
        track_id: String,
        start_ms: i32,
        end_ms: i32,
        buckets: u32,
    ) -> Result<WaveformPeaks, String> {
        let id = TrackId::new(track_id);
        let (peaks, start_ms, end_ms) = LibraryManager::compute_waveform_window(
            &self.library,
            &id,
            start_ms,
            end_ms,
            buckets as usize,
        )
        .bridge()?;
        Ok(pack_peaks(&peaks, start_ms, end_ms))
    }

    /// Analyzed beat grid, if present.
    pub fn get_beat_grid(&self, track_id: String) -> Result<Option<BeatGridData>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        let Some(grid) = lib.get_track_beat_grid(&TrackId::new(track_id)).bridge()? else {
            return Ok(None);
        };
        let Some(segment) = grid.segments.first() else {
            return Ok(None);
        };
        let segments = grid
            .segments
            .iter()
            .map(|seg| BeatGridSegmentData {
                start_time_ms: seg.start_time_ms,
                bpm: seg.bpm,
                beats_per_bar: seg.beats_per_bar,
                beat_unit: seg.beat_unit,
                start_beat_index: seg.start_beat_index,
                beats_to_next: seg.beats_to_next,
                downbeat_offset_beats: seg.downbeat_offset_beats,
            })
            .collect();
        Ok(Some(BeatGridData {
            bpm: Some(segment.bpm),
            first_beat_ms: segment.start_time_ms,
            beats_per_bar: segment.beats_per_bar,
            beat_unit: segment.beat_unit,
            first_downbeat_ms: grid.first_downbeat_ms().unwrap_or(segment.start_time_ms),
            segment_count: grid.segments.len() as i32,
            segments,
        }))
    }

    /// Queue metadata refresh for a track via the library cmd bus only.
    pub fn refresh_track(&self, track_id: String) -> Result<(), String> {
        self.buses
            .publish_cmd(Command::RefreshTrack(RefreshTrack { track_id }))
            .bridge()
    }

    /// Persist an active loop region for a track (worker emits `LoopsChanged`).
    pub fn save_loop(
        &self,
        track_id: String,
        slot: u8,
        in_ms: i32,
        out_ms: i32,
    ) -> Result<(), String> {
        if slot > 15 {
            return Err("loop slot must be 0..=15".into());
        }
        if out_ms <= in_ms {
            return Err("loop out must be after loop in".into());
        }
        self.buses
            .publish_cmd(Command::SaveTrackLoop(SaveTrackLoop {
                track_id,
                slot,
                in_ms,
                out_ms,
                label: None,
                color: None,
            }))
            .bridge()
    }

    /// Delete a saved loop slot (worker emits `LoopsChanged`).
    pub fn delete_loop(&self, track_id: String, slot: u8) -> Result<(), String> {
        if slot > 15 {
            return Err("loop slot must be 0..=15".into());
        }
        self.buses
            .publish_cmd(Command::DeleteTrackLoop(DeleteTrackLoop { track_id, slot }))
            .bridge()
    }

    /// Persist a manually edited beat grid (worker emits `BeatGridChanged`).
    pub fn save_beat_grid(
        &self,
        track_id: String,
        bpm: f64,
        first_beat_secs: f32,
        replace: bool,
    ) -> Result<(), String> {
        // The worker accepts an endpoint only when the stored tempo already
        // matches and the edit keeps the grid.
        let boundary_edit = !replace && matches!(bpm, 20.0 | 400.0);
        if !(boundary_edit || bpm > 20.0 && bpm < 400.0) {
            return Err("beat grid bpm must be between 20 and 400".into());
        }
        if !first_beat_secs.is_finite() {
            return Err("beat grid first_beat_secs must be finite".into());
        }
        self.buses
            .publish_cmd(Command::SaveBeatGrid(SaveBeatGrid {
                track_id,
                bpm,
                first_beat_secs,
                replace,
            }))
            .bridge()
    }

    /// Shared library manager handle (engine loads prepared tracks through it).
    #[flutter_rust_bridge::frb(ignore)]
    pub(crate) fn library_arc(&self) -> Arc<Mutex<LibraryManager>> {
        Arc::clone(&self.library)
    }

    /// The library's cmd/evt bus (the process bus in the app).
    #[flutter_rust_bridge::frb(ignore)]
    pub fn bus(&self) -> event_bus::EventBus<Command, Event> {
        self.buses.bus()
    }

    /// Library cmd/evt buses (engine stem ensure reads stems_root / stems_format).
    #[flutter_rust_bridge::frb(ignore)]
    pub fn library_buses(&self) -> LibraryBuses {
        self.buses.clone()
    }

    /// Apply library analysis duration, stem format/model/overlap, and tag write-back.
    pub fn apply_library_settings(
        &self,
        analysis_duration: LibraryAnalysisDurationSetting,
        stems_format: String,
        stems_model: String,
        stems_scnet_overlap: String,
        tag_write_back: bool,
    ) -> Result<(), String> {
        self.buses.set_analysis_duration(analysis_duration.into());
        self.buses
            .set_stems_settings(stems_format, stems_model, stems_scnet_overlap);
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.set_tag_write_back(if tag_write_back {
            TagWriteBack::On
        } else {
            TagWriteBack::Off
        });
        Ok(())
    }

    /// Push the cue-detection threshold to the running library worker.
    ///
    /// Analysis-time only; safe to call repeatedly (no engine restart).
    pub fn apply_cue_threshold(&self) -> Result<(), String> {
        // `buses` is always present once the transport exists (`from_manager`),
        // so there is no "not attached" state to report here.
        self.buses
            .set_cue_threshold_db(crate::api::settings::settings_cue_threshold_db());
        Ok(())
    }

    /// Mixar-managed cache sizes (stems/models dirs + waveform/metadata in library.db).
    pub fn storage_usage(&self) -> Result<StorageUsage, String> {
        let stems_root = self.buses.stems_root();
        let waveform_bytes = {
            let lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.waveform_cache_bytes().bridge()?
        };
        let db_path = stems_root
            .parent()
            .map(|p| p.join("library.db"))
            .unwrap_or_else(|| PathBuf::from("library.db"));
        let db_bytes = sqlite_db_bytes(&db_path);
        Ok(StorageUsage {
            stems_bytes: dir_size(&stems_root),
            models_bytes: dir_size(&self.buses.models_root()),
            waveform_bytes,
            metadata_bytes: db_bytes.saturating_sub(waveform_bytes),
        })
    }

    /// Delete all track stem rows and wipe the stems cache directory.
    pub fn clear_stem_cache(&self) -> Result<(), String> {
        let stems_root = self.buses.stems_root();
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.clear_stem_cache(&stems_root).bridge()
    }

    /// Remove orphan stem cache files (and rows whose files are gone).
    ///
    /// Returns how many on-disk files were deleted under the stems root.
    pub fn sync_stem_cache(&self) -> Result<u32, String> {
        let stems_root = self.buses.stems_root();
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.sync_stem_cache(&stems_root).bridge()
    }

    /// Wipe the Mixar-owned ONNX model cache directory.
    pub fn clear_model_cache(&self) -> Result<(), String> {
        library::clear_model_cache(&self.buses.models_root()).bridge()
    }

    /// Delete cached waveform overview rows (regenerated on next fetch).
    pub fn clear_waveform_cache(&self) -> Result<(), String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.clear_waveform_cache().bridge()
    }

    /// Apply performance history settings from app settings.
    pub fn apply_history_settings(
        &self,
        enabled: bool,
        session_idle_minutes: u32,
        min_play_seconds: u32,
        min_deck_volume: f32,
    ) -> Result<(), String> {
        if session_idle_minutes == 0 {
            return Err("history_session_idle_minutes must be > 0".into());
        }
        if min_play_seconds == 0 {
            return Err("history_min_play_seconds must be > 0".into());
        }
        if !min_deck_volume.is_finite() || !(0.0..=1.0).contains(&min_deck_volume) {
            return Err("history_min_deck_volume must be between 0 and 1".into());
        }
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.set_history_settings(HistorySettings {
            enabled,
            session_idle_minutes,
            min_play_seconds,
            min_deck_volume,
        });
        Ok(())
    }

    /// Restore prompt when the last session is still inside the idle window.
    pub fn history_restore_prompt(&self) -> Result<Option<HistoryRestorePromptInfo>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        Ok(lib
            .history_restore_prompt()
            .map(|p| HistoryRestorePromptInfo {
                session_id: p.session_id,
                title: p.title,
                last_activity_at: p.last_activity_at,
            }))
    }

    pub fn history_restore_session(&self, session_id: String) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.history_restore_session(&session_id).bridge()
    }

    pub fn history_decline_restore(&self) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.history_decline_restore().bridge()
    }

    pub fn history_new_session(&self) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.history_new_session().bridge()
    }

    pub fn history_resume_session(&self) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.history_resume_session().bridge()
    }

    pub fn history_can_resume(&self) -> Result<bool, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        Ok(lib.history_can_resume())
    }

    pub fn list_history_sessions(&self) -> Result<Vec<HistorySessionSummary>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.list_history_sessions()
            .map(|rows| {
                rows.into_iter()
                    .map(|row| HistorySessionSummary {
                        id: row.id,
                        title: row.title,
                        started_at: row.started_at,
                        last_activity_at: row.last_activity_at,
                        closed: row.closed,
                        entry_count: row.entry_count,
                    })
                    .collect()
            })
            .bridge()
    }

    pub fn history_session_preview(
        &self,
        session_id: String,
    ) -> Result<HistorySessionPreview, String> {
        let path = {
            let lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.history_session_path(&session_id).bridge()?
        };
        let Some(path) = path else {
            return Ok(HistorySessionPreview::default());
        };
        let preview = library::load_session_preview(&path).bridge()?;
        Ok(preview
            .map(|preview| HistorySessionPreview {
                tracks: preview
                    .tracks
                    .into_iter()
                    .map(|track| HistorySessionPreviewTrack {
                        track_id: track.track_id,
                        location: track.location,
                    })
                    .collect(),
                min_bpm: preview.min_bpm,
                max_bpm: preview.max_bpm,
            })
            .unwrap_or_default())
    }

    pub fn history_session_entries(
        &self,
        session_id: String,
    ) -> Result<Vec<HistoryEntryInfo>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.history_session_entries(&session_id)
            .map(|entries| entries.into_iter().map(history_entry_info).collect())
            .bridge()
    }

    pub fn rename_history_session(&self, session_id: String, title: String) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.rename_history_session(&session_id, title.trim())
            .bridge()
    }

    pub fn delete_history_session(&self, session_id: String) -> Result<(), String> {
        let mut lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.delete_history_session(&session_id).bridge()
    }

    /// Renders a session as CSV, M3U8 or plain text without writing it, for
    /// platforms whose save dialog returns a `content://` URI (Android).
    pub fn render_history_session(
        &self,
        session_id: String,
        format: HistoryExportFormatSetting,
    ) -> Result<String, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.render_history_session(&session_id, format.into())
            .bridge()
    }

    /// Renders a session and writes it to `dest_path` on the Rust side.
    pub fn export_history_session(
        &self,
        session_id: String,
        format: HistoryExportFormatSetting,
        dest_path: String,
    ) -> Result<(), String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.export_history_session(&session_id, format.into(), Path::new(&dest_path))
            .bridge()
    }

    pub fn save_history_as_playlist(
        &self,
        session_id: String,
        name: String,
        sortable: bool,
    ) -> Result<LibraryCollectionSummary, String> {
        let collection = {
            let mut lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.save_history_as_playlist(&session_id, name.trim(), sortable)
                .bridge()?
        };
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        collection_summary(&lib, collection)
    }

    pub fn history_dir(&self) -> Result<String, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        Ok(lib.history_dir().to_string_lossy().into_owned())
    }

    pub fn reveal_history_folder(&self) -> Result<(), String> {
        let dir = {
            let lib = self
                .library
                .lock()
                .map_err(|_| "library lock poisoned".to_string())?;
            lib.history_dir().to_path_buf()
        };
        reveal_path_in_file_manager(&dir)
    }

    /// Save the user-editable metadata of a track (library DB only).
    ///
    /// The generated Dart side takes these as named arguments; this layer
    /// groups them into [TrackMetadataEdit] so the Rust chain below is not
    /// positional.
    #[allow(clippy::too_many_arguments)]
    pub fn update_track_metadata(
        &self,
        track_id: String,
        title: Option<String>,
        artist: Option<String>,
        album: Option<String>,
        genre: Option<String>,
        bpm: Option<f64>,
        key: Option<String>,
        isrc: Option<String>,
        rating: Option<u8>,
        comment: Option<String>,
        year: Option<u16>,
        track_number: Option<u16>,
        disc_number: Option<u16>,
        color_label: Option<LibraryColorLabel>,
    ) -> Result<(), String> {
        let edit = TrackMetadataEdit {
            title,
            artist,
            album,
            genre,
            bpm,
            key,
            isrc,
            rating,
            comment,
            year,
            track_number,
            disc_number,
            color_label: color_label.map(Into::into),
        };
        LibraryManager::update_track_metadata_off_mutex(
            &self.library,
            &TrackId::new(track_id),
            edit,
        )
        .bridge()
    }

    /// Sampler banks stored in the library DB.
    pub fn list_sampler_banks(&self) -> Result<Vec<SamplerBankInfo>, String> {
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.list_sampler_banks()
            .map(|rows| rows.into_iter().map(SamplerBankInfo::from).collect())
            .bridge()
    }

    /// Create a sampler bank and return the stored row.
    pub fn create_sampler_bank(
        &self,
        name: String,
        play_mode: Option<SamplerPlayMode>,
    ) -> Result<SamplerBankInfo, String> {
        let name = name.trim().to_string();
        if name.is_empty() {
            return Err("Bank name cannot be empty.".to_string());
        }
        let play_mode = play_mode.map(|m| match m {
            SamplerPlayMode::Oneshot => library::SamplerPlayMode::Oneshot,
            SamplerPlayMode::Hold => library::SamplerPlayMode::Hold,
            SamplerPlayMode::Loop => library::SamplerPlayMode::Loop,
        });
        let lib = self
            .library
            .lock()
            .map_err(|_| "library lock poisoned".to_string())?;
        lib.create_sampler_bank(&name, play_mode)
            .map(SamplerBankInfo::from)
            .bridge()
    }
}

fn history_entry_info(entry: library::HistoryEntry) -> HistoryEntryInfo {
    HistoryEntryInfo {
        id: entry.id,
        deck: entry.deck,
        track_id: entry.track_id,
        location: entry.location,
        title: entry.title,
        artist: entry.artist,
        album: entry.album,
        duration_sec: entry.duration_sec,
        bpm: entry.bpm,
        key: entry.key,
        isrc: entry.isrc,
        started_at: entry.started_at,
        ended_at: entry.ended_at,
        played_duration_ms: entry.played_duration_ms,
    }
}

fn reveal_path_in_file_manager(path: &Path) -> Result<(), String> {
    #[cfg(target_os = "linux")]
    let opener = "xdg-open";
    #[cfg(target_os = "macos")]
    let opener = "open";
    #[cfg(target_os = "windows")]
    let opener = "explorer";
    // Each cfg arm is the function's tail expression, so mobile hosts (which
    // have no file-manager opener) still type-check as returning `Result`.
    #[cfg(not(any(target_os = "linux", target_os = "macos", target_os = "windows")))]
    {
        let _ = path;
        Err("reveal in folder is unsupported on this platform".into())
    }

    #[cfg(any(target_os = "linux", target_os = "macos", target_os = "windows"))]
    {
        std::process::Command::new(opener)
            .arg(path)
            .spawn()
            .bridge()?;
        Ok(())
    }
}

fn collection_summary(
    library: &LibraryManager,
    collection: Collection,
) -> Result<LibraryCollectionSummary, String> {
    let track_count = library
        .list_collection_tracks(&collection.id)
        .bridge()?
        .len() as u32;
    Ok(LibraryCollectionSummary {
        id: collection.id.as_str().to_string(),
        name: collection.name.clone(),
        kind: collection.collection_type().as_str().to_string(),
        path: collection
            .fs_path()
            .map(|path| path.to_string_lossy().into_owned()),
        track_count,
        sortable: Some(collection.sortable()),
    })
}

fn missing_track_summary(entry: &library_core::CollectionEntry) -> LibraryTrackSummary {
    LibraryTrackSummary {
        entry_id: Some(entry.id.as_str().to_string()),
        id: entry.track_id.as_str().to_string(),
        display_name: "(missing track)".to_string(),
        ..Default::default()
    }
}

fn track_summary(source: &AudioSource, include_artwork: bool) -> Option<LibraryTrackSummary> {
    let file = source.file()?;
    let metadata = source.metadata();
    let path = file.path().to_path_buf();
    let artwork = if include_artwork {
        read_artwork(Path::new(&path)).ok().flatten()
    } else {
        None
    };
    Some(LibraryTrackSummary {
        entry_id: None,
        id: source.id().as_str().to_string(),
        display_name: track_display_name(source),
        artist: metadata.artist.clone(),
        title: metadata.title.clone(),
        album: metadata.album.clone(),
        genre: metadata.genre.clone(),
        bpm: metadata.bpm,
        key: metadata.key.clone(),
        duration_ms: metadata.duration_ms,
        path: path.to_string_lossy().into_owned(),
        isrc: metadata.isrc.clone(),
        rating: metadata.rating,
        energy: metadata.energy,
        comment: metadata.comment.clone(),
        year: metadata.year,
        track_number: metadata.track_number,
        disc_number: metadata.disc_number,
        color_label: metadata.color_label.map(Into::into),
        artwork,
    })
}

fn pack_peaks(peaks: &[audio_core::SpectralPeak], start_ms: i32, end_ms: i32) -> WaveformPeaks {
    WaveformPeaks {
        count: peaks.len() as u32,
        rgb: peaks_to_rgb_bytes(peaks, WaveformChannelMode::Mono),
        start_ms,
        end_ms,
    }
}

fn track_display_name(source: &AudioSource) -> String {
    let metadata = source.metadata();
    if let Some(title) = metadata.title.as_ref().filter(|t| !t.is_empty()) {
        return title.clone();
    }
    source
        .file()
        .and_then(|f| {
            f.path()
                .file_stem()
                .map(|s| s.to_string_lossy().into_owned())
        })
        .unwrap_or_else(|| source.id().as_str().to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn color_label_conversions_round_trip_every_variant() {
        for label in [
            LibraryColorLabel::Pink,
            LibraryColorLabel::Red,
            LibraryColorLabel::Orange,
            LibraryColorLabel::Yellow,
            LibraryColorLabel::Green,
            LibraryColorLabel::Aqua,
            LibraryColorLabel::Blue,
            LibraryColorLabel::Purple,
        ] {
            let core: library_core::ColorLabel = label.into();
            assert_eq!(LibraryColorLabel::from(core), label);
        }
    }

    #[test]
    fn track_summary_maps_new_metadata_fields() {
        let source = AudioSource::File(library_core::FileAudioSource::new(
            TrackId::new("t1"),
            PathBuf::from("/music/track.flac"),
            library_core::TrackMetadata {
                title: Some("Track".into()),
                rating: Some(5),
                energy: Some(7),
                comment: Some("Peak time".into()),
                year: Some(1999),
                track_number: Some(1),
                disc_number: Some(2),
                color_label: Some(library_core::ColorLabel::Blue),
                ..library_core::TrackMetadata::default()
            },
        ));
        let summary = track_summary(&source, false).expect("file track");
        assert_eq!(summary.rating, Some(5));
        assert_eq!(summary.energy, Some(7));
        assert_eq!(summary.comment.as_deref(), Some("Peak time"));
        assert_eq!(summary.year, Some(1999));
        assert_eq!(summary.track_number, Some(1));
        assert_eq!(summary.disc_number, Some(2));
        assert_eq!(summary.color_label, Some(LibraryColorLabel::Blue));
    }

    #[test]
    fn save_beat_grid_lets_the_worker_check_boundary_tempo_edits() {
        let transport = LibraryTransport::open_in_memory_on_own_bus().unwrap();
        for bpm in [20.0, 400.0] {
            transport
                .save_beat_grid("track".into(), bpm, 0.01, false)
                .unwrap();
            assert!(transport
                .save_beat_grid("track".into(), bpm, 0.01, true)
                .is_err());
        }
    }

    #[test]
    fn apply_library_settings_updates_stems_model() {
        let transport = LibraryTransport::open_in_memory_on_own_bus().unwrap();
        transport
            .apply_library_settings(
                LibraryAnalysisDurationSetting::Fast,
                "opus".into(),
                "scnet_int8_v1".into(),
                "50".into(),
                false,
            )
            .unwrap();
        assert_eq!(transport.buses.stems_model(), "scnet_int8_v1");
        assert_eq!(transport.buses.stems_scnet_overlap(), "50");
        transport
            .apply_library_settings(
                LibraryAnalysisDurationSetting::Fast,
                "opus".into(),
                "bogus".into(),
                "75".into(),
                false,
            )
            .unwrap();
        assert_eq!(transport.buses.stems_model(), "htdemucs_mixxx_v1");
        assert_eq!(transport.buses.stems_scnet_overlap(), "75");
    }

    #[test]
    fn add_collection_entry_round_trips_through_transport() {
        let transport = LibraryTransport::open_in_memory_on_own_bus().unwrap();
        let playlist = transport
            .add_playlist_collection("Dropped".into(), true)
            .unwrap();
        let track_id = {
            let mut lib = transport.library.lock().unwrap();
            lib.import_track(
                Path::new("/music/dropped.flac"),
                &library_core::TrackMetadata::default(),
            )
            .unwrap()
            .source
            .id()
            .as_str()
            .to_string()
        };

        transport
            .add_collection_entry(playlist.id.clone(), track_id.clone(), None)
            .unwrap();
        let entries = transport
            .list_collection_entries(playlist.id.clone())
            .unwrap();
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].id, track_id);

        // A sortable playlist lists the same track again as a new row.
        transport
            .add_collection_entry(playlist.id.clone(), track_id.clone(), None)
            .unwrap();
        assert_eq!(
            transport
                .list_collection_entries(playlist.id.clone())
                .unwrap()
                .len(),
            2
        );

        // A plain playlist upserts, so the second add keeps one row.
        let plain = transport
            .add_playlist_collection("Plain".into(), false)
            .unwrap();
        for _ in 0..2 {
            transport
                .add_collection_entry(plain.id.clone(), track_id.clone(), None)
                .unwrap();
        }
        assert_eq!(
            transport.list_collection_entries(plain.id).unwrap().len(),
            1
        );

        // Folders take membership from their path, so the core rejects the add.
        let dir = tempfile::tempdir().unwrap();
        let folder_id = {
            let mut lib = transport.library.lock().unwrap();
            lib.add_collection(&NewCollection::folder_scan(dir.path(), false))
                .unwrap()
                .id
                .as_str()
                .to_string()
        };
        assert!(transport
            .add_collection_entry(folder_id, track_id, None)
            .is_err());
    }

    /// Entry ids in row order; playlist rows always carry one.
    fn entry_ids(entries: &[LibraryTrackSummary]) -> Vec<String> {
        entries
            .iter()
            .map(|entry| entry.entry_id.clone().expect("playlist entry id"))
            .collect()
    }

    #[test]
    fn update_collection_entries_reorders_a_sortable_playlist() {
        let transport = LibraryTransport::open_in_memory_on_own_bus().unwrap();
        let playlist = transport
            .add_playlist_collection("Ordered".into(), true)
            .unwrap();
        assert_eq!(playlist.sortable, Some(true));

        let track_ids: Vec<String> = (0..3)
            .map(|i| {
                let mut lib = transport.library.lock().unwrap();
                lib.import_track(
                    Path::new(&format!("/music/{i}.flac")),
                    &library_core::TrackMetadata::default(),
                )
                .unwrap()
                .source
                .id()
                .as_str()
                .to_string()
            })
            .collect();
        for track_id in &track_ids {
            transport
                .add_collection_entry(playlist.id.clone(), track_id.clone(), None)
                .unwrap();
        }

        let before = transport
            .list_collection_entries(playlist.id.clone())
            .unwrap();
        let before_ids = entry_ids(&before);
        let subtitles: Vec<&str> = before.iter().map(|entry| entry.path.as_str()).collect();
        let reordered = vec![
            before_ids[2].clone(),
            before_ids[0].clone(),
            before_ids[1].clone(),
        ];
        transport
            .update_collection_entries(playlist.id.clone(), reordered.clone())
            .unwrap();

        let after = transport
            .list_collection_entries(playlist.id.clone())
            .unwrap();
        assert_eq!(entry_ids(&after), reordered);
        assert_eq!(
            after
                .iter()
                .map(|entry| entry.path.as_str())
                .collect::<Vec<_>>(),
            vec![subtitles[2], subtitles[0], subtitles[1]]
        );

        // A member list that is not the whole playlist is rejected rather than
        // silently dropping the rows it leaves out.
        assert!(transport
            .update_collection_entries(playlist.id.clone(), vec![before_ids[0].clone()])
            .is_err());

        // Folders and unordered crates have no manual order.
        let crate_ = transport
            .add_playlist_collection("Crate".into(), false)
            .unwrap();
        assert_eq!(crate_.sortable, Some(false));
        transport
            .add_collection_entry(crate_.id.clone(), track_ids[0].clone(), None)
            .unwrap();
        let crate_entries = transport
            .list_collection_entries(crate_.id.clone())
            .unwrap();
        assert!(transport
            .update_collection_entries(crate_.id, entry_ids(&crate_entries))
            .is_err());
    }

    #[test]
    fn open_sets_stems_and_models_roots_and_clear_empties() {
        let dir = tempfile::tempdir().unwrap();
        let db = dir.path().join("library.db");
        let transport = LibraryTransport::open_at_on_own_bus(&db).unwrap();
        assert_eq!(transport.buses.stems_root(), dir.path().join("stems"));
        assert_eq!(transport.buses.models_root(), dir.path().join("models"));

        let stems = dir.path().join("stems");
        let models = dir.path().join("models");
        std::fs::create_dir_all(stems.join("abcd")).unwrap();
        std::fs::write(stems.join("abcd/v.wav"), b"wav").unwrap();
        std::fs::create_dir_all(&models).unwrap();
        std::fs::write(models.join("m.onnx"), b"onnx").unwrap();

        let usage = transport.storage_usage().unwrap();
        assert!(usage.stems_bytes >= 3);
        assert!(usage.models_bytes >= 4);
        assert_eq!(usage.waveform_bytes, 0);
        assert!(usage.metadata_bytes > 0);

        transport.clear_stem_cache().unwrap();
        transport.clear_model_cache().unwrap();
        transport.clear_waveform_cache().unwrap();
        let usage = transport.storage_usage().unwrap();
        assert_eq!(usage.stems_bytes, 0);
        assert_eq!(usage.models_bytes, 0);
        assert_eq!(usage.waveform_bytes, 0);
        assert!(stems.is_dir());
        assert!(models.is_dir());
    }
}
