//! Persist and ensure offline stem separations for library tracks.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use audio_core::LoadedAudio;
use library_core::{Library, LibraryError, LoadableAudio, Result, TrackId};
use sea_orm::sea_query::OnConflict;
use sea_orm::{ColumnTrait, EntityTrait, QueryFilter, Set};

#[cfg(feature = "analysis")]
use crate::analysis::{analyze_stem_mixdown_pcm, preferred_loudness_lufs, ComputedFileAnalysis};
use crate::db::{self, Db};
use crate::entity::{track_stem, TrackStemEntity};
use crate::LibraryManager;
#[cfg(feature = "analysis")]
use crate::PreparedTrackPlayback;
#[cfg(feature = "analysis")]
use analyzer::AnalysisConfig;
#[cfg(feature = "analysis")]
use codec::{decode_stem_file, StemPcmBundle};
#[cfg(feature = "analysis")]
use library_core::{AnalysisDurationMode, AnalyzeTrackOptions, AudioSource};

/// Optional progress reporter: `(phase, fraction)` where fraction is `0.0..=1.0` when known.
pub type StemProgressFn = Arc<dyn Fn(&str, Option<f32>) + Send + Sync>;

/// Map stem filesystem write failures to a concise user-facing message.
pub fn stem_io_message(err: &std::io::Error) -> String {
    use std::io::ErrorKind;
    let raw = err.to_string();
    let lower = raw.to_ascii_lowercase();
    if matches!(err.kind(), ErrorKind::StorageFull)
        || lower.contains("no space")
        || lower.contains("disk quota")
        || lower.contains("quota exceeded")
    {
        return "Stem cache write failed: disk full".into();
    }
    format!("Stem cache write failed: {raw}")
}

#[derive(Debug, Clone)]
pub struct TrackStemsInfo {
    pub backend: String,
    pub source_fingerprint: String,
    pub format: String,
    pub sample_rate: i32,
    pub path: PathBuf,
    pub generated_at: String,
}

impl TrackStemsInfo {
    fn from_row(row: &track_stem::Model) -> Self {
        Self {
            backend: row.backend.clone(),
            source_fingerprint: row.source_fingerprint.clone(),
            format: if row.format.is_empty() {
                "opus".into()
            } else {
                row.format.clone()
            },
            sample_rate: row.sample_rate,
            path: PathBuf::from(&row.path),
            generated_at: row.generated_at.clone(),
        }
    }

    fn all_files_exist(&self) -> bool {
        self.path.is_file()
    }

    fn matches(&self, fingerprint: &str, backend: &str, format: &str) -> bool {
        self.all_files_exist()
            && self.source_fingerprint == fingerprint
            && model_id(&self.backend) == model_id(backend)
            && self.format == format
    }
}

/// Model id from a `{model}/{ep}` tag: stems are interchangeable across EPs.
fn model_id(backend: &str) -> &str {
    backend.split_once('/').map_or(backend, |(model, _)| model)
}

/// Stable FNV-1a 64-bit (local cache keys; not a crypto hash).
#[cfg(feature = "stems")]
fn fnv1a64(data: &[u8]) -> u64 {
    let mut hash = 0xcbf29ce484222325u64;
    for &b in data {
        hash ^= u64::from(b);
        hash = hash.wrapping_mul(0x100000001b3);
    }
    hash
}

/// Bounded collision-resistant cache file name under `stems_root`.
#[cfg(feature = "stems")]
fn stem_cache_key(track_id: &TrackId) -> String {
    format!("{:016x}", fnv1a64(track_id.as_str().as_bytes()))
}

#[cfg(all(test, feature = "stems"))]
fn stem_cache_path(stems_root: &Path, track_id: &TrackId) -> PathBuf {
    stems_root.join(format!("{}.stem.mp4", stem_cache_key(track_id)))
}

/// Distinct sibling path for one generation of a track's stem cache.
///
/// Encoding never touches the currently referenced cache path, so a failed
/// encode or DB commit cannot destroy a valid cache.
#[cfg(feature = "stems")]
fn staged_stem_cache_path(stems_root: &Path, track_id: &TrackId) -> PathBuf {
    static NEXT_GENERATION: AtomicU64 = AtomicU64::new(0);
    let generation = NEXT_GENERATION.fetch_add(1, Ordering::Relaxed);
    let nanos = std::time::SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    stems_root.join(".staging").join(format!(
        "{}.{}-{nanos}-{generation}.stem.mp4",
        stem_cache_key(track_id),
        std::process::id(),
    ))
}

/// Fingerprint of the decoded source used to build stems (path mtime/size + PCM shape).
fn source_fingerprint(path: &Path, audio: &LoadedAudio) -> String {
    let (mtime, size) = source_file_mtime_size(path);
    format!(
        "v1:{}:{}:{}:{}:{}:{}",
        path.display(),
        mtime,
        size,
        audio.sample_rate,
        audio.channels,
        audio.samples.len()
    )
}

fn source_file_mtime_size(path: &Path) -> (u64, u64) {
    let meta = std::fs::metadata(path).ok();
    let mtime = meta
        .as_ref()
        .and_then(|m| m.modified().ok())
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let size = meta.map(|m| m.len()).unwrap_or(0);
    (mtime, size)
}

/// True when the cached stem row still matches the source file's path/mtime/size prefix.
///
/// Cheap prepare-path check (no decode). Full PCM fingerprint is validated on ensure.
pub(crate) fn cache_matches_source_file(info: &TrackStemsInfo, source: &Path) -> bool {
    let (mtime, size) = source_file_mtime_size(source);
    info.source_fingerprint
        .starts_with(&format!("v1:{}:{}:{}:", source.display(), mtime, size))
}

fn expected_backend(model_name: &str, scnet_overlap: &str) -> String {
    if model_name == crate::SCNET_STEMS_MODEL && scnet_overlap != crate::LEGACY_SCNET_OVERLAP {
        format!("{model_name}@{scnet_overlap}")
    } else {
        model_name.to_string()
    }
}

/// stem-splitter-core keeps a process-global ONNX session; serialize Demucs so
/// analyze + deck-load cannot run two splits for the same (or any) track at once.
fn demucs_lock() -> &'static Mutex<()> {
    static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
    LOCK.get_or_init(|| Mutex::new(()))
}

pub(crate) fn has_track_stems(db: &Db, track_id: &TrackId) -> Result<bool> {
    Ok(get_track_stems(db, track_id)?.is_some_and(|info| info.all_files_exist()))
}

fn has_valid_track_stems(
    db: &Db,
    track_id: &TrackId,
    fingerprint: &str,
    backend: &str,
    format: &str,
) -> Result<bool> {
    Ok(get_track_stems(db, track_id)?
        .is_some_and(|info| info.matches(fingerprint, backend, format)))
}

fn normalize_stems_format(format: &str) -> &'static str {
    match format {
        "flac" => "flac",
        // AAC encode is not in-tree yet; treat as opus until it ships.
        _ => "opus",
    }
}

pub(crate) fn get_track_stems(db: &Db, track_id: &TrackId) -> Result<Option<TrackStemsInfo>> {
    let row = TrackStemEntity::find_by_id(track_id.as_str())
        .one(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(row.map(|r| TrackStemsInfo::from_row(&r)))
}

pub(crate) fn delete_track_stems(db: &Db, track_id: &TrackId) -> Result<()> {
    TrackStemEntity::delete_by_id(track_id.as_str())
        .exec(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(())
}

pub(crate) fn upsert_track_stems(db: &Db, track_id: &TrackId, info: &TrackStemsInfo) -> Result<()> {
    let active = track_stem::ActiveModel {
        track_id: Set(track_id.as_str().to_string()),
        backend: Set(info.backend.clone()),
        source_fingerprint: Set(info.source_fingerprint.clone()),
        format: Set(info.format.clone()),
        sample_rate: Set(info.sample_rate),
        path: Set(info.path.to_string_lossy().into_owned()),
        generated_at: Set(info.generated_at.clone()),
    };

    TrackStemEntity::insert(active)
        .on_conflict(
            OnConflict::column(track_stem::Column::TrackId)
                .update_columns([
                    track_stem::Column::Backend,
                    track_stem::Column::SourceFingerprint,
                    track_stem::Column::Format,
                    track_stem::Column::SampleRate,
                    track_stem::Column::Path,
                    track_stem::Column::GeneratedAt,
                ])
                .to_owned(),
        )
        .exec(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(())
}

/// Write one staged stem file, removing only the staged path on failure.
#[cfg(feature = "stems")]
fn write_staged_stem<F>(path: &Path, encode: F) -> Result<()>
where
    F: FnOnce(&Path) -> std::result::Result<(), String>,
{
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| LibraryError::Backend {
            backend: "stems",
            message: stem_io_message(&e),
        })?;
    }
    if let Err(message) = encode(path) {
        let _ = std::fs::remove_file(path);
        return Err(LibraryError::Backend {
            backend: "stems",
            message,
        });
    }
    if !path.is_file() {
        let _ = std::fs::remove_file(path);
        return Err(LibraryError::Backend {
            backend: "stems",
            message: format!("missing published stem {}", path.display()),
        });
    }
    Ok(())
}

/// Point the DB row at a newly encoded cache, then remove the previous file.
///
/// The old row and file stay valid until `commit` succeeds. A failed commit
/// removes only the new file; the old cache remains untouched.
fn publish_generated_stem<F>(db: &Db, id: &TrackId, info: &TrackStemsInfo, commit: F) -> Result<()>
where
    F: FnOnce(&Db, &TrackId, &TrackStemsInfo) -> Result<()>,
{
    let previous_path = match get_track_stems(db, id) {
        Ok(row) => row.map(|old| old.path),
        Err(error) => {
            let _ = std::fs::remove_file(&info.path);
            return Err(error);
        }
    };
    if let Err(error) = commit(db, id, info) {
        let _ = std::fs::remove_file(&info.path);
        return Err(error);
    }
    if let Some(old_path) = previous_path {
        if old_path != info.path {
            let _ = std::fs::remove_file(old_path);
        }
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn generate_stem_files(
    id: &TrackId,
    stems_root: &Path,
    models_root: &Path,
    audio: &LoadedAudio,
    fingerprint: &str,
    format: &str,
    model_name: &str,
    backend: &str,
    scnet_overlap: &str,
    progress: Option<StemProgressFn>,
) -> Result<TrackStemsInfo> {
    let report = |phase: &str, fraction: Option<f32>| {
        if let Some(cb) = progress.as_ref() {
            cb(phase, fraction);
        }
    };

    #[cfg(feature = "stems")]
    {
        let format = normalize_stems_format(format);

        let mux_format = match format {
            "flac" => codec::StemMuxFormat::Flac,
            _ => codec::StemMuxFormat::Opus,
        };
        let stem_rate = analyzer_stems::STEM_SAMPLE_RATE;
        let mux_rate = match mux_format {
            codec::StemMuxFormat::Opus => codec::OPUS_SAMPLE_RATE,
            codec::StemMuxFormat::Flac => stem_rate,
        };

        let handle = analyzer_stems::resolve_model(models_root, model_name, None).map_err(|e| {
            LibraryError::Backend {
                backend: "stems",
                message: e.to_string(),
            }
        })?;

        report("stems_separate", None);
        let progress_for_split = progress.clone();
        let scnet_config = if model_name == crate::SCNET_STEMS_MODEL {
            let overlap: u8 = scnet_overlap.parse().unwrap_or_else(|_| {
                crate::DEFAULT_SCNET_OVERLAP
                    .parse()
                    .expect("default SCNet overlap is numeric")
            });
            Some(
                analyzer_stems::ScnetConfig::from_overlap_percent(overlap).map_err(|e| {
                    LibraryError::Backend {
                        backend: "stems",
                        message: e.to_string(),
                    }
                })?,
            )
        } else {
            None
        };
        let (stems, ep) = analyzer_stems::separate_with_model(
            model_name,
            &handle.local_path,
            &audio.samples,
            audio.sample_rate,
            scnet_config,
            Some(&|done: usize, total: usize| {
                if total > 0 {
                    if let Some(cb) = progress_for_split.as_ref() {
                        if done == 0 {
                            cb("stems_separate", None);
                        } else {
                            cb("stems_separate", Some(done as f32 / total as f32));
                        }
                    }
                }
            }),
        )
        .map_err(|e| LibraryError::Backend {
            backend: "stems",
            message: e.to_string(),
        })?;

        report("stems_encode", Some(0.0));

        let mixdown = analyzer_stems::resample_interleaved_stereo(
            &audio.samples,
            audio.sample_rate,
            mux_rate,
        )
        .map_err(|e| LibraryError::Backend {
            backend: "stems",
            message: format!("resample mixdown: {e}"),
        })?;

        let stems_at_rate: [Vec<f32>; 4] = if mux_rate == stem_rate {
            stems
        } else {
            let mut out = std::array::from_fn(|_| Vec::new());
            for (i, stem) in stems.into_iter().enumerate() {
                out[i] = analyzer_stems::resample_interleaved_stereo(&stem, stem_rate, mux_rate)
                    .map_err(|e| LibraryError::Backend {
                        backend: "stems",
                        message: format!("resample stem {i}: {e}"),
                    })?;
            }
            out
        };

        let final_path = staged_stem_cache_path(stems_root, id);

        let stem_refs = [
            stems_at_rate[0].as_slice(),
            stems_at_rate[1].as_slice(),
            stems_at_rate[2].as_slice(),
            stems_at_rate[3].as_slice(),
        ];
        write_staged_stem(&final_path, |path| {
            codec::encode_stem_mp4(
                path,
                mux_format,
                mux_rate,
                &mixdown,
                stem_refs,
                &codec::StemAtom::default_ni(),
            )
            .map_err(|e| e.to_string())
        })?;

        report("stems_encode", Some(1.0));

        Ok(TrackStemsInfo {
            backend: format!("{backend}/{ep}"),
            source_fingerprint: fingerprint.to_string(),
            format: format.to_string(),
            sample_rate: mux_rate as i32,
            path: final_path,
            generated_at: crate::unix_secs_string(),
        })
    }

    #[cfg(not(feature = "stems"))]
    {
        let _ = (
            id,
            stems_root,
            models_root,
            audio,
            fingerprint,
            format,
            model_name,
            backend,
            scnet_overlap,
            report,
        );
        Err(LibraryError::Unsupported(
            "stem separation is unavailable on this platform (built without the `stems` feature)",
        ))
    }
}

/// Generate and persist stems when missing or stale.
///
/// Reached from the standalone `GenerateStems` action and from deck load, never
/// from analyze. Takes `&Mutex<LibraryManager>` so decode / Demucs work does not
/// hold the library lock.
pub fn ensure_track_stems(
    library: &Mutex<LibraryManager>,
    id: &TrackId,
    stems_root: &Path,
    models_root: &Path,
    format: &str,
    model_name: &str,
    scnet_overlap: &str,
) -> Result<()> {
    ensure_track_stems_with_progress(
        library,
        id,
        stems_root,
        models_root,
        format,
        model_name,
        scnet_overlap,
        None,
    )
}

/// Like [`ensure_track_stems`] with optional phase progress callbacks.
#[allow(clippy::too_many_arguments)]
pub fn ensure_track_stems_with_progress(
    library: &Mutex<LibraryManager>,
    id: &TrackId,
    stems_root: &Path,
    models_root: &Path,
    format: &str,
    model_name: &str,
    scnet_overlap: &str,
    progress: Option<StemProgressFn>,
) -> Result<()> {
    let report = |phase: &str, fraction: Option<f32>| {
        if let Some(cb) = progress.as_ref() {
            cb(phase, fraction);
        }
    };

    let scnet_overlap = crate::normalize_scnet_overlap(scnet_overlap);
    let backend = expected_backend(model_name, scnet_overlap);
    let format = normalize_stems_format(format);
    let path = {
        let lib = LibraryManager::lock_library(library)?;
        let source = lib
            .get_track(id)?
            .ok_or_else(|| LibraryError::NotFound(id.to_string()))?;
        source
            .file()
            .ok_or(LibraryError::Unsupported("stream tracks have no stems"))?
            .path()
            .to_path_buf()
    };

    if codec::is_stem_path(&path) {
        return Ok(());
    }

    report("decode", None);
    // Double-checked cache: decode off the library lock. A racing miss may decode
    // twice; re-get before insert drops the duplicate Arc.
    let cached = {
        let lib = LibraryManager::lock_library(library)?;
        let mut cache = LibraryManager::lock_decode_cache(&lib.decode_cache)?;
        cache.get(id)
    };

    let audio = if let Some(cached) = cached {
        cached
    } else {
        let source = {
            let lib = LibraryManager::lock_library(library)?;
            lib.get_track(id)?
                .ok_or_else(|| LibraryError::NotFound(id.to_string()))?
        };
        if source.file().is_none() {
            return Err(LibraryError::Unsupported("stream tracks have no stems"));
        }
        let loaded = Arc::new(source.load().map_err(|e| LibraryError::Backend {
            backend: "stems",
            message: format!("failed to decode track for stems: {e}"),
        })?);
        let lib = LibraryManager::lock_library(library)?;
        let mut cache = LibraryManager::lock_decode_cache(&lib.decode_cache)?;
        if let Some(existing) = cache.get(id) {
            existing
        } else {
            cache.insert(id.clone(), loaded)
        }
    };

    if audio.channels != 2 {
        return Err(LibraryError::Backend {
            backend: "stems",
            message: format!(
                "stem separation requires interleaved stereo (got {} channels)",
                audio.channels
            ),
        });
    }

    let fingerprint = source_fingerprint(&path, &audio);
    {
        let lib = LibraryManager::lock_library(library)?;
        if has_valid_track_stems(&lib.db, id, &fingerprint, &backend, format)? {
            report("stems_ready", Some(1.0));
            return Ok(());
        }
    }

    let _demucs = demucs_lock().lock().unwrap_or_else(|e| e.into_inner());
    {
        let lib = LibraryManager::lock_library(library)?;
        if has_valid_track_stems(&lib.db, id, &fingerprint, &backend, format)? {
            report("stems_ready", Some(1.0));
            return Ok(());
        }
    }

    report("stems_model", None);
    let info = generate_stem_files(
        id,
        stems_root,
        models_root,
        &audio,
        &fingerprint,
        format,
        model_name,
        &backend,
        scnet_overlap,
        progress.clone(),
    )?;
    let lib = LibraryManager::lock_library(library)?;
    if has_valid_track_stems(&lib.db, id, &fingerprint, &backend, format)? {
        // A concurrent job committed a valid row while this one generated:
        // drop this run's staged file instead of leaving it orphaned.
        let _ = std::fs::remove_file(&info.path);
        report("stems_ready", Some(1.0));
        return Ok(());
    }
    publish_generated_stem(&lib.db, id, &info, upsert_track_stems)?;
    report("stems_ready", Some(1.0));
    Ok(())
}

/// Recursive byte sum of files under `root`. Missing root → 0.
pub fn dir_size(root: &Path) -> u64 {
    fn walk(path: &Path, acc: &mut u64) {
        let Ok(entries) = std::fs::read_dir(path) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let Ok(meta) = entry.metadata() else {
                continue;
            };
            if meta.is_file() {
                *acc = acc.saturating_add(meta.len());
            } else if meta.is_dir() {
                walk(&path, acc);
            }
        }
    }
    let mut total = 0u64;
    if root.is_dir() {
        walk(root, &mut total);
    }
    total
}

/// Size of a SQLite DB file plus WAL/SHM sidecars (missing → 0).
pub fn sqlite_db_bytes(db_path: &Path) -> u64 {
    let mut total = 0u64;
    for path in [
        db_path.to_path_buf(),
        PathBuf::from(format!("{}-wal", db_path.display())),
        PathBuf::from(format!("{}-shm", db_path.display())),
    ] {
        if let Ok(meta) = std::fs::metadata(&path) {
            if meta.is_file() {
                total = total.saturating_add(meta.len());
            }
        }
    }
    total
}

/// Delete all `track_stem` rows and wipe `stems_root` (recreate empty). Never touches library audio.
pub fn clear_all_track_stems(db: &Db, stems_root: &Path) -> Result<()> {
    TrackStemEntity::delete_many()
        .filter(track_stem::Column::TrackId.is_not_null())
        .exec(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    if stems_root.exists() {
        std::fs::remove_dir_all(stems_root).map_err(|e| LibraryError::Backend {
            backend: "stems",
            message: format!("clear stems cache: {e}"),
        })?;
    }
    std::fs::create_dir_all(stems_root).map_err(|e| LibraryError::Backend {
        backend: "stems",
        message: format!("recreate stems root: {e}"),
    })?;
    Ok(())
}

/// Crash/failed-generation leftovers in `.staging/` older than this are reclaimed by sync.
const STAGED_STEM_STALE_AFTER: Duration = Duration::from_secs(60 * 60);

fn is_stale(metadata: &std::fs::Metadata, stale_after: Duration) -> bool {
    metadata
        .modified()
        .ok()
        .and_then(|mtime| SystemTime::now().duration_since(mtime).ok())
        .is_some_and(|age| age > stale_after)
}

/// Drop DB rows whose cache file is missing, and delete on-disk files under
/// `stems_root` that no row references. In `.staging/`, referenced files and
/// fresh generations (in-flight writes) are kept, while unreferenced files
/// older than the stale threshold are reclaimed; the directory is removed once
/// empty. Never touches library audio or files outside `stems_root`. Returns
/// how many filesystem entries were removed.
pub fn sync_stem_cache_with_db(db: &Db, stems_root: &Path) -> Result<u32> {
    sync_stem_cache_with_db_stale_after(db, stems_root, STAGED_STEM_STALE_AFTER)
}

fn sync_stem_cache_with_db_stale_after(
    db: &Db,
    stems_root: &Path,
    stale_after: Duration,
) -> Result<u32> {
    let rows = TrackStemEntity::find()
        .all(db.conn()?.as_connection())
        .map_err(db::db_err)?;

    let mut keep = std::collections::HashSet::new();
    for row in &rows {
        let path = PathBuf::from(&row.path);
        if path.is_file() {
            if let Ok(canon) = path.canonicalize() {
                keep.insert(canon);
            } else {
                keep.insert(path);
            }
        } else {
            delete_track_stems(db, &TrackId::new(&row.track_id))?;
        }
    }

    if !stems_root.exists() {
        return Ok(0);
    }
    let root = stems_root
        .canonicalize()
        .unwrap_or_else(|_| stems_root.to_path_buf());

    let mut removed = 0u32;
    let mut stack = vec![root.clone()];
    let mut dirs = Vec::new();
    while let Some(dir) = stack.pop() {
        let entries = match std::fs::read_dir(&dir) {
            Ok(entries) => entries,
            Err(_) => continue,
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let Ok(file_type) = entry.file_type() else {
                continue;
            };
            if file_type.is_dir() {
                if path.file_name() == Some(std::ffi::OsStr::new(".staging")) {
                    if let Ok(staged_entries) = std::fs::read_dir(&path) {
                        let mut remaining = false;
                        for staged in staged_entries.flatten() {
                            let staged_path = staged.path();
                            let Ok(staged_type) = staged.file_type() else {
                                remaining = true;
                                continue;
                            };
                            let canon = staged_path
                                .canonicalize()
                                .unwrap_or_else(|_| staged_path.clone());
                            let stale = staged_type.is_file()
                                && staged
                                    .metadata()
                                    .ok()
                                    .is_some_and(|meta| is_stale(&meta, stale_after));
                            if !keep.contains(&canon)
                                && stale
                                && std::fs::remove_file(&staged_path).is_ok()
                            {
                                removed = removed.saturating_add(1);
                                continue;
                            }
                            remaining = true;
                        }
                        if !remaining {
                            let _ = std::fs::remove_dir(&path);
                        }
                    }
                    continue;
                }
                stack.push(path.clone());
                dirs.push(path);
            } else if file_type.is_file() {
                let canon = path.canonicalize().unwrap_or_else(|_| path.clone());
                if !keep.contains(&canon) && std::fs::remove_file(&path).is_ok() {
                    removed = removed.saturating_add(1);
                }
            }
        }
    }
    // Deepest dirs first so nested empties clear.
    dirs.sort_by_key(|p| std::cmp::Reverse(p.components().count()));
    for dir in dirs {
        let _ = std::fs::remove_dir(&dir);
    }
    Ok(removed)
}

/// Wipe `models_root` and recreate empty.
pub fn clear_model_cache(models_root: &Path) -> Result<()> {
    let wipe = || {
        if models_root.exists() {
            std::fs::remove_dir_all(models_root).map_err(|e| LibraryError::Backend {
                backend: "stems",
                message: format!("clear model cache: {e}"),
            })?;
        }
        std::fs::create_dir_all(models_root).map_err(|e| LibraryError::Backend {
            backend: "stems",
            message: format!("recreate models root: {e}"),
        })?;
        Ok(())
    };
    #[cfg(feature = "stems")]
    {
        analyzer_stems::with_model_cache_clear(models_root, wipe)
    }
    #[cfg(not(feature = "stems"))]
    {
        wipe()
    }
}

impl LibraryManager {
    /// Load stored stem cache path for a track, if present and the `.stem.mp4` exists.
    pub fn get_track_stems(&self, id: &TrackId) -> Result<Option<TrackStemsInfo>> {
        Ok(get_track_stems(&self.db, id)?.filter(|info| info.path.is_file()))
    }

    /// True when a complete stem row exists and the cached `.stem.mp4` is on disk.
    pub fn has_track_stems(&self, id: &TrackId) -> Result<bool> {
        has_track_stems(&self.db, id)
    }

    /// Generate and persist stem files when missing.
    ///
    /// Backs the standalone `GenerateStems` action. Takes `&Mutex<Self>` so
    /// decode / Demucs work does not hold the library lock.
    pub fn ensure_track_stems(
        library: &Mutex<Self>,
        id: &TrackId,
        stems_root: &Path,
        models_root: &Path,
        format: &str,
        model_name: &str,
        scnet_overlap: &str,
    ) -> Result<()> {
        ensure_track_stems(
            library,
            id,
            stems_root,
            models_root,
            format,
            model_name,
            scnet_overlap,
        )
    }

    /// Delete all `track_stem` rows and wipe `stems_root` (recreate empty).
    pub fn clear_stem_cache(&self, stems_root: &Path) -> Result<()> {
        clear_all_track_stems(&self.db, stems_root)?;
        self.clear_decode_cache();
        Ok(())
    }

    /// Remove orphan stem cache files and rows that no longer match on disk.
    pub fn sync_stem_cache(&self, stems_root: &Path) -> Result<u32> {
        sync_stem_cache_with_db(&self.db, stems_root)
    }
}

#[cfg(feature = "analysis")]
pub(crate) fn prepare_native_stem_for_playback(
    library: &Mutex<LibraryManager>,
    mut source: AudioSource,
    path: PathBuf,
) -> Result<PreparedTrackPlayback> {
    let track_id = source.id().clone();
    let bundle = decode_stem_file(&path).map_err(|e| LibraryError::Backend {
        backend: "codec",
        message: format!("failed to decode native stem file {}: {e}", path.display()),
    })?;

    let (needs, cue_threshold_db) = {
        let lib = LibraryManager::lock_library(library)?;
        (
            lib.needs_playback_analysis(&track_id)?,
            lib.cue_threshold_db(),
        )
    };
    if needs {
        let options = AnalyzeTrackOptions {
            force: false,
            analysis_duration: AnalysisDurationMode::Fast,
            cue_threshold_db: Some(cue_threshold_db),
        };
        let mut config = AnalysisConfig {
            cue_threshold_db,
            ..Default::default()
        };
        let tag_metadata = crate::tags::read_tags(&path)?;
        config.max_duration_ms = options
            .analysis_duration
            .resolve_max_duration_ms(tag_metadata.duration_ms);
        let analysis = analyze_stem_mixdown_pcm(&bundle.mixdown, bundle.sample_rate, &config)?;
        let replaygain_track_gain_db = crate::tags::read_replaygain_track_gain_db(&path)?;
        let canonical_loudness_lufs =
            preferred_loudness_lufs(analysis.loudness_lufs, replaygain_track_gain_db);
        let computed = ComputedFileAnalysis {
            min_bpm_confidence: config.min_bpm_confidence,
            min_key_confidence: config.min_key_confidence,
            canonical_loudness_lufs,
            // A native `.stem.mp4` is outside the ID3 containers this reader
            // understands, so only the ordinary tags are available here. The
            // empty payload carries no container, which adoption reports as
            // "not applicable" instead of marking a zero-kind adoption.
            tag_metadata,
            embedded_metadata: crate::serato_adoption::VendorRead::Payload(
                codec::SeratoPayload::default(),
            ),
            analysis,
            force: options.force,
        };
        let plan = {
            let lib = LibraryManager::lock_library(library)?;
            if lib.needs_playback_analysis(&track_id)? {
                let (_, plan) = lib.persist_file_analysis(&path, &computed, false)?;
                plan
            } else {
                None
            }
        };
        // File I/O for tag write-back runs after the manager lock is released.
        if let Some(plan) = plan {
            plan.execute_off_mutex(library);
        }
        source = {
            let lib = LibraryManager::lock_library(library)?;
            lib.get_track(&track_id)?
                .ok_or_else(|| LibraryError::NotFound(track_id.to_string()))?
        };
    }

    let loudness_lufs = {
        let lib = LibraryManager::lock_library(library)?;
        lib.track_loudness_lufs(&track_id)?
    };
    source.metadata_mut().loudness_lufs = loudness_lufs;
    let (audio, stems) = loaded_from_stem_bundle(&path, bundle);
    Ok(PreparedTrackPlayback {
        track_id,
        source,
        audio,
        stems: Some(stems),
        loudness_lufs,
    })
}

#[cfg(feature = "analysis")]
pub(crate) fn loaded_from_stem_bundle(
    path: &Path,
    bundle: StemPcmBundle,
) -> (Arc<LoadedAudio>, [Arc<LoadedAudio>; 4]) {
    let source_id = path.display().to_string();
    let sample_rate = bundle.sample_rate;
    let mixdown = Arc::new(LoadedAudio {
        samples: bundle.mixdown,
        sample_rate,
        channels: 2,
        source_id: source_id.clone(),
    });
    let [drums, bass, other, vocals] = bundle.stems;
    let stems = [
        Arc::new(LoadedAudio {
            samples: drums,
            sample_rate,
            channels: 2,
            source_id: format!("{source_id}#drums"),
        }),
        Arc::new(LoadedAudio {
            samples: bass,
            sample_rate,
            channels: 2,
            source_id: format!("{source_id}#bass"),
        }),
        Arc::new(LoadedAudio {
            samples: other,
            sample_rate,
            channels: 2,
            source_id: format!("{source_id}#other"),
        }),
        Arc::new(LoadedAudio {
            samples: vocals,
            sample_rate,
            channels: 2,
            source_id: format!("{source_id}#vocals"),
        }),
    ];
    (mixdown, stems)
}

#[cfg(test)]
mod tests {
    use super::*;
    use library_core::LibraryConfig;
    use std::sync::Mutex;

    #[test]
    fn stem_io_message_maps_disk_full() {
        let enospc = std::io::Error::from(std::io::ErrorKind::StorageFull);
        assert_eq!(
            stem_io_message(&enospc),
            "Stem cache write failed: disk full"
        );
        let quota = std::io::Error::other("Disk quota exceeded");
        assert_eq!(
            stem_io_message(&quota),
            "Stem cache write failed: disk full"
        );
        let other = std::io::Error::other("permission denied");
        assert!(stem_io_message(&other).contains("permission denied"));
    }

    #[test]
    fn ensure_track_stems_missing_track_errors() {
        let dir = tempfile::tempdir().unwrap();
        let db_path = dir.path().join("library.db");
        let library = Mutex::new(LibraryManager::open(&db_path, LibraryConfig::default()).unwrap());
        let id = TrackId::new("/missing/track.wav");
        // Stems are opt-in per track now, so an unknown id is a hard error
        // rather than a silent no-op.
        assert!(ensure_track_stems(
            &library,
            &id,
            dir.path(),
            dir.path(),
            "opus",
            "htdemucs_mixxx_v1",
            "75"
        )
        .is_err());
        let lib = library.lock().unwrap();
        assert!(!has_track_stems(&lib.db, &id).unwrap());
    }

    #[cfg(feature = "stems")]
    #[test]
    fn stem_cache_key_is_bounded_and_stable() {
        let a = TrackId::new("/music/foo bar/track.wav");
        let b = TrackId::new("/music/foo_bar/track.wav");
        assert_eq!(stem_cache_key(&a).len(), 16);
        assert_ne!(stem_cache_key(&a), stem_cache_key(&b));
        assert_eq!(stem_cache_key(&a), stem_cache_key(&a));
    }

    #[cfg(feature = "stems")]
    #[test]
    fn stem_cache_path_uses_stem_mp4_suffix() {
        let root = Path::new("/stems");
        let id = TrackId::new("/music/track.wav");
        let path = stem_cache_path(root, &id);
        assert!(path.to_string_lossy().ends_with(".stem.mp4"));
        assert_eq!(path.parent().unwrap(), root);
    }

    #[test]
    fn dir_size_sums_nested_files() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(dir.path().join("a/b")).unwrap();
        std::fs::write(dir.path().join("a/one.bin"), [0u8; 10]).unwrap();
        std::fs::write(dir.path().join("a/b/two.bin"), [0u8; 5]).unwrap();
        assert_eq!(dir_size(dir.path()), 15);
        assert_eq!(dir_size(&dir.path().join("missing")), 0);
    }

    #[test]
    fn dir_size_includes_dot_ephemeral_files() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("abcd1234efgh5678.stem.mp4"), [0u8; 20]).unwrap();
        std::fs::write(
            dir.path().join(".abcd1234efgh5678.stem.mp4.tmp"),
            [0u8; 100],
        )
        .unwrap();
        assert_eq!(dir_size(dir.path()), 120);
    }

    #[test]
    fn clear_all_track_stems_wipes_files() {
        let dir = tempfile::tempdir().unwrap();
        let stems = dir.path().join("stems");
        std::fs::create_dir_all(stems.join("legacy_dir")).unwrap();
        std::fs::write(stems.join("abcd.stem.mp4"), b"stem").unwrap();
        std::fs::write(stems.join("legacy_dir/vocals.opus"), b"opus").unwrap();
        let db_path = dir.path().join("library.db");
        let library = LibraryManager::open(&db_path, LibraryConfig::default()).unwrap();

        clear_all_track_stems(&library.db, &stems).unwrap();
        assert!(get_track_stems(&library.db, &TrackId::new("/music/t.wav"))
            .unwrap()
            .is_none());
        assert!(stems.is_dir());
        assert!(stems.read_dir().unwrap().next().is_none());
    }

    #[test]
    fn clear_model_cache_empties_dir() {
        let dir = tempfile::tempdir().unwrap();
        let models = dir.path().join("models");
        std::fs::create_dir_all(&models).unwrap();
        std::fs::write(models.join("x.onnx"), b"onnx").unwrap();
        clear_model_cache(&models).unwrap();
        assert!(models.is_dir());
        assert!(models.read_dir().unwrap().next().is_none());
    }

    #[cfg(feature = "stems")]
    #[test]
    fn clear_model_cache_aborts_in_flight_model_downloads() {
        use std::io::{ErrorKind, Write};
        use std::net::TcpListener;
        use std::sync::mpsc;
        use std::time::Instant;

        const CONTENT: &[u8] = b"mixar-test-model";
        for hold_body in [false, true] {
            let dir = tempfile::tempdir().unwrap();
            let models = dir.path().join("models");
            let listener = TcpListener::bind("127.0.0.1:0").unwrap();
            listener.set_nonblocking(true).unwrap();
            let manifest = analyzer_stems::ModelManifest {
                name: "delayed-model".into(),
                sample_rate: 44_100,
                artifacts: vec![analyzer_stems::Artifact {
                    file: "m.onnx".into(),
                    sha256: "4777239d151b012185acba78386c96c57c777c1998d5cda9ea917c1a19153cde"
                        .into(),
                    size_bytes: CONTENT.len() as u64,
                    url: format!("http://{}/m.onnx", listener.local_addr().unwrap()),
                    format: "onnx".into(),
                }],
            };
            std::thread::scope(|scope| {
                let download =
                    scope.spawn(|| analyzer_stems::ensure_from_manifest(&models, &manifest));
                let deadline = Instant::now() + Duration::from_secs(3);
                let mut response = loop {
                    match listener.accept() {
                        Ok((response, _)) => break response,
                        Err(error) if error.kind() == ErrorKind::WouldBlock => {
                            assert!(Instant::now() < deadline, "no download request");
                            std::thread::sleep(Duration::from_millis(2));
                        }
                        Err(error) => panic!("accept download request: {error}"),
                    }
                };
                if hold_body {
                    response
                        .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 16\r\n\r\n")
                        .unwrap();
                    let deadline = Instant::now() + Duration::from_secs(3);
                    while models.read_dir().unwrap().next().is_none() {
                        assert!(Instant::now() < deadline, "no in-flight staging file");
                        std::thread::sleep(Duration::from_millis(2));
                    }
                }

                let (cleared, result) = mpsc::channel();
                let models = &models;
                scope.spawn(move || cleared.send(clear_model_cache(models)).unwrap());
                let cleared = result.recv_timeout(Duration::from_secs(2));
                // Release HTTP even if a regression makes clear wait on the download.
                if !hold_body {
                    response
                        .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 16\r\n\r\n")
                        .unwrap();
                }
                response.write_all(CONTENT).unwrap();
                drop(response);

                cleared.expect("clear must not wait on HTTP").unwrap();
                let error = download
                    .join()
                    .unwrap()
                    .expect_err("a download started before clear must not install");
                assert!(
                    error.to_string().contains("model cache was cleared"),
                    "{error:#}"
                );
                assert!(models.read_dir().unwrap().next().is_none());
            });
        }
    }

    #[test]
    fn scnet_overlap_selects_cache_variant() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("cache.stem.mp4");
        std::fs::write(&path, b"x").unwrap();
        let default_row = TrackStemsInfo {
            backend: "scnet_int8_v1/cpu".into(),
            source_fingerprint: "fp".into(),
            format: "opus".into(),
            sample_rate: 48_000,
            path: path.clone(),
            generated_at: "1".into(),
        };
        assert_eq!(
            expected_backend("scnet_int8_v1", crate::LEGACY_SCNET_OVERLAP),
            "scnet_int8_v1"
        );
        assert_eq!(
            expected_backend("scnet_int8_v1", crate::DEFAULT_SCNET_OVERLAP),
            "scnet_int8_v1@50"
        );
        assert_eq!(crate::DEFAULT_SCNET_OVERLAP, "50");

        assert!(default_row.matches("fp", &expected_backend("scnet_int8_v1", "75"), "opus"));
        assert!(
            !default_row.matches(
                "fp",
                &expected_backend("scnet_int8_v1", crate::DEFAULT_SCNET_OVERLAP),
                "opus"
            ),
            "the new 50% default must not reuse legacy 75% caches"
        );

        let fast_row = TrackStemsInfo {
            backend: "scnet_int8_v1@50/cpu".into(),
            ..default_row
        };
        assert!(fast_row.matches("fp", &expected_backend("scnet_int8_v1", "50"), "opus"));
        assert!(!fast_row.matches("fp", &expected_backend("scnet_int8_v1", "75"), "opus"));

        assert_eq!(
            expected_backend("htdemucs_mixxx_v1", "50"),
            "htdemucs_mixxx_v1"
        );
    }

    #[test]
    fn stems_format_mismatch_fails_matches() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("cache.stem.mp4");
        std::fs::write(&path, b"x").unwrap();
        let info = TrackStemsInfo {
            backend: "htdemucs_mixxx_v1".into(),
            source_fingerprint: "fp".into(),
            format: "opus".into(),
            sample_rate: 48_000,
            path,
            generated_at: "1".into(),
        };
        assert!(info.matches("fp", "htdemucs_mixxx_v1", "opus"));
        assert!(!info.matches("fp", "htdemucs_mixxx_v1", "flac"));
        assert!(!info.matches("fp", "scnet_int8_v1", "opus"));
    }

    #[test]
    fn normalize_stems_format_defaults_unknown_to_opus() {
        assert_eq!(normalize_stems_format("flac"), "flac");
        assert_eq!(normalize_stems_format("opus"), "opus");
        assert_eq!(normalize_stems_format("aac"), "opus");
        assert_eq!(normalize_stems_format("wav"), "opus");
        assert_eq!(normalize_stems_format(""), "opus");
    }

    #[test]
    fn is_stem_source_path_is_detected() {
        assert!(codec::is_stem_path(Path::new("/music/track.stem.mp4")));
        assert!(!codec::is_stem_path(Path::new("/music/track.wav")));
    }

    #[test]
    fn sync_stem_cache_removes_orphans_keeps_referenced() {
        use std::io::Write;

        let dir = tempfile::tempdir().unwrap();
        let stems = dir.path().join("stems");
        std::fs::create_dir_all(&stems).unwrap();
        let keep = stems.join("keep.stem.mp4");
        let orphan = stems.join("orphan.stem.mp4");
        std::fs::write(&keep, b"keep").unwrap();
        std::fs::write(&orphan, b"orphan").unwrap();

        let wav = dir.path().join("track.wav");
        {
            let mut file = std::fs::File::create(&wav).unwrap();
            let data_size: u32 = 16;
            let file_size: u32 = 36 + data_size;
            file.write_all(b"RIFF").unwrap();
            file.write_all(&file_size.to_le_bytes()).unwrap();
            file.write_all(b"WAVEfmt ").unwrap();
            file.write_all(&16u32.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&8000u32.to_le_bytes()).unwrap();
            file.write_all(&8000u32.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&8u16.to_le_bytes()).unwrap();
            file.write_all(b"data").unwrap();
            file.write_all(&data_size.to_le_bytes()).unwrap();
            file.write_all(&[0u8; 16]).unwrap();
        }

        let library = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let id = library.import_file_path(&wav).unwrap().id().clone();
        upsert_track_stems(
            &library.db,
            &id,
            &TrackStemsInfo {
                backend: "htdemucs_mixxx_v1".into(),
                source_fingerprint: "fp".into(),
                format: "opus".into(),
                sample_rate: 48_000,
                path: keep.clone(),
                generated_at: "1".into(),
            },
        )
        .unwrap();

        let removed = sync_stem_cache_with_db(&library.db, &stems).unwrap();
        assert_eq!(removed, 1);
        assert!(keep.is_file());
        assert!(!orphan.exists());
    }

    #[test]
    fn sync_stem_cache_reclaims_stale_staged_files_and_keeps_active_and_fresh() {
        use std::io::Write;
        use std::time::{Duration, SystemTime};

        let dir = tempfile::tempdir().unwrap();
        let stems = dir.path().join("stems");
        let staging = stems.join(".staging");
        std::fs::create_dir_all(&staging).unwrap();
        let active = staging.join("active.stem.mp4");
        let fresh = staging.join("fresh.stem.mp4");
        let stale = staging.join("stale.stem.mp4");
        let orphan = stems.join("orphan.stem.mp4");
        std::fs::write(&active, b"active").unwrap();
        std::fs::write(&fresh, b"fresh").unwrap();
        std::fs::write(&stale, b"stale").unwrap();
        std::fs::write(&orphan, b"orphan").unwrap();

        let old_time = SystemTime::now() - Duration::from_secs(3600);
        for path in [&active, &stale] {
            std::fs::File::options()
                .write(true)
                .open(path)
                .unwrap()
                .set_modified(old_time)
                .unwrap();
        }

        let wav = dir.path().join("track.wav");
        {
            let mut file = std::fs::File::create(&wav).unwrap();
            let data_size: u32 = 16;
            let file_size: u32 = 36 + data_size;
            file.write_all(b"RIFF").unwrap();
            file.write_all(&file_size.to_le_bytes()).unwrap();
            file.write_all(b"WAVEfmt ").unwrap();
            file.write_all(&16u32.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&8000u32.to_le_bytes()).unwrap();
            file.write_all(&8000u32.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&8u16.to_le_bytes()).unwrap();
            file.write_all(b"data").unwrap();
            file.write_all(&data_size.to_le_bytes()).unwrap();
            file.write_all(&[0u8; 16]).unwrap();
        }

        let library = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let id = library.import_file_path(&wav).unwrap().id().clone();
        upsert_track_stems(
            &library.db,
            &id,
            &TrackStemsInfo {
                backend: "htdemucs_mixxx_v1".into(),
                source_fingerprint: "fp".into(),
                format: "opus".into(),
                sample_rate: 48_000,
                path: active.clone(),
                generated_at: "1".into(),
            },
        )
        .unwrap();

        let removed =
            sync_stem_cache_with_db_stale_after(&library.db, &stems, Duration::from_secs(60))
                .unwrap();
        assert_eq!(removed, 2);
        assert!(active.is_file());
        assert!(fresh.is_file());
        assert!(!stale.exists());
        assert!(!orphan.exists());
        assert!(staging.is_dir());
        let row = get_track_stems(&library.db, &id).unwrap().unwrap();
        assert_eq!(row.path, active);
    }

    #[test]
    fn sync_stem_cache_removes_empty_staging_directory() {
        use std::time::{Duration, SystemTime};

        let dir = tempfile::tempdir().unwrap();
        let stems = dir.path().join("stems");
        let staging = stems.join(".staging");
        std::fs::create_dir_all(&staging).unwrap();
        let stale = staging.join("stale.stem.mp4");
        std::fs::write(&stale, b"stale").unwrap();
        std::fs::File::options()
            .write(true)
            .open(&stale)
            .unwrap()
            .set_modified(SystemTime::now() - Duration::from_secs(3600))
            .unwrap();

        let library = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let removed =
            sync_stem_cache_with_db_stale_after(&library.db, &stems, Duration::from_secs(60))
                .unwrap();
        assert_eq!(removed, 1);
        assert!(!stale.exists());
        assert!(!staging.exists());
        assert!(stems.is_dir());
    }

    #[test]
    fn sync_stem_cache_keeps_fresh_staged_files() {
        use std::io::Write;

        let dir = tempfile::tempdir().unwrap();
        let stems = dir.path().join("stems");
        let staging = stems.join(".staging");
        std::fs::create_dir_all(&staging).unwrap();
        let keep = stems.join("keep.stem.mp4");
        let staged = staging.join("unique.stem.mp4");
        let orphan = stems.join("orphan.stem.mp4");
        std::fs::write(&keep, b"keep").unwrap();
        std::fs::write(&staged, b"staged").unwrap();
        std::fs::write(&orphan, b"orphan").unwrap();

        let wav = dir.path().join("track.wav");
        {
            let mut file = std::fs::File::create(&wav).unwrap();
            let data_size: u32 = 16;
            let file_size: u32 = 36 + data_size;
            file.write_all(b"RIFF").unwrap();
            file.write_all(&file_size.to_le_bytes()).unwrap();
            file.write_all(b"WAVEfmt ").unwrap();
            file.write_all(&16u32.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&8000u32.to_le_bytes()).unwrap();
            file.write_all(&8000u32.to_le_bytes()).unwrap();
            file.write_all(&1u16.to_le_bytes()).unwrap();
            file.write_all(&8u16.to_le_bytes()).unwrap();
            file.write_all(b"data").unwrap();
            file.write_all(&data_size.to_le_bytes()).unwrap();
            file.write_all(&[0u8; 16]).unwrap();
        }

        let library = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let id = library.import_file_path(&wav).unwrap().id().clone();
        upsert_track_stems(
            &library.db,
            &id,
            &TrackStemsInfo {
                backend: "htdemucs_mixxx_v1".into(),
                source_fingerprint: "fp".into(),
                format: "opus".into(),
                sample_rate: 48_000,
                path: keep.clone(),
                generated_at: "1".into(),
            },
        )
        .unwrap();

        let removed = sync_stem_cache_with_db(&library.db, &stems).unwrap();
        assert_eq!(removed, 1);
        assert!(keep.is_file());
        assert!(staged.is_file());
        assert!(!orphan.exists());
        let row = get_track_stems(&library.db, &id).unwrap().unwrap();
        assert_eq!(row.path, keep);
    }

    #[test]
    fn failed_commit_keeps_old_cache_and_row_and_removes_staged_file() {
        let dir = tempfile::tempdir().unwrap();
        let stems_root = dir.path().join("stems");
        std::fs::create_dir_all(&stems_root).unwrap();
        let mut library = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let id = library_core::WritableLibrary::import_track(
            &mut library,
            Path::new("/music/track.wav"),
            &library_core::TrackMetadata::default(),
        )
        .unwrap()
        .source
        .id()
        .clone();

        let old_path = stems_root.join("old.stem.mp4");
        std::fs::write(&old_path, b"old").unwrap();
        let old_info = TrackStemsInfo {
            backend: "htdemucs_mixxx_v1/cpu".into(),
            source_fingerprint: "old".into(),
            format: "opus".into(),
            sample_rate: 48_000,
            path: old_path.clone(),
            generated_at: "1".into(),
        };
        upsert_track_stems(&library.db, &id, &old_info).unwrap();

        let staged = stems_root.join("new.stem.mp4");
        std::fs::write(&staged, b"new").unwrap();
        let new_info = TrackStemsInfo {
            path: staged.clone(),
            ..old_info.clone()
        };
        let result = publish_generated_stem(&library.db, &id, &new_info, |_, _, _| {
            Err(LibraryError::Backend {
                backend: "stems",
                message: "commit failed".into(),
            })
        });
        assert!(result.is_err());
        assert_eq!(std::fs::read(&old_path).unwrap(), b"old");
        assert!(!staged.exists());
        let row = get_track_stems(&library.db, &id).unwrap().unwrap();
        assert_eq!(row.path, old_path);
    }

    #[test]
    fn publish_removes_staged_file_when_db_read_fails() {
        use sea_orm::{ConnectionTrait, DatabaseBackend, Statement};

        let dir = tempfile::tempdir().unwrap();
        let stems_root = dir.path().join("stems");
        let staging = stems_root.join(".staging");
        std::fs::create_dir_all(&staging).unwrap();
        let staged = staging.join("new.stem.mp4");
        std::fs::write(&staged, b"new").unwrap();

        let db = crate::db::open_in_memory().unwrap();
        db.conn()
            .unwrap()
            .as_connection()
            .execute_raw(Statement::from_string(
                DatabaseBackend::Sqlite,
                "DROP TABLE track_stem".to_string(),
            ))
            .unwrap();

        let info = TrackStemsInfo {
            backend: "htdemucs_mixxx_v1/cpu".into(),
            source_fingerprint: "fp".into(),
            format: "opus".into(),
            sample_rate: 48_000,
            path: staged.clone(),
            generated_at: "1".into(),
        };
        let result = publish_generated_stem(
            &db,
            &TrackId::new("/music/track.wav"),
            &info,
            upsert_track_stems,
        );
        assert!(result.is_err());
        assert!(!staged.exists());
    }

    #[test]
    fn successful_replacement_points_row_at_new_path_and_deletes_old_file() {
        let dir = tempfile::tempdir().unwrap();
        let stems_root = dir.path().join("stems");
        std::fs::create_dir_all(&stems_root).unwrap();
        let mut library = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let id = library_core::WritableLibrary::import_track(
            &mut library,
            Path::new("/music/track.wav"),
            &library_core::TrackMetadata::default(),
        )
        .unwrap()
        .source
        .id()
        .clone();

        let old_path = stems_root.join("old.stem.mp4");
        std::fs::write(&old_path, b"old").unwrap();
        let old_info = TrackStemsInfo {
            backend: "scnet_int8_v1/cpu".into(),
            source_fingerprint: "fp".into(),
            format: "opus".into(),
            sample_rate: 48_000,
            path: old_path.clone(),
            generated_at: "1".into(),
        };
        upsert_track_stems(&library.db, &id, &old_info).unwrap();

        let new_path = stems_root.join("new.stem.mp4");
        std::fs::write(&new_path, b"new").unwrap();
        let new_info = TrackStemsInfo {
            backend: "scnet_int8_v1@50/cpu".into(),
            path: new_path.clone(),
            generated_at: "2".into(),
            ..old_info
        };
        publish_generated_stem(&library.db, &id, &new_info, upsert_track_stems).unwrap();

        assert!(new_path.is_file());
        assert!(!old_path.exists());
        let row = get_track_stems(&library.db, &id).unwrap().unwrap();
        assert_eq!(row.path, new_path);
        assert_eq!(row.backend, "scnet_int8_v1@50/cpu");
    }

    #[cfg(feature = "stems")]
    #[test]
    fn failed_encode_keeps_old_cache_and_removes_only_staged_file() {
        let dir = tempfile::tempdir().unwrap();
        let stems_root = dir.path().join("stems");
        std::fs::create_dir_all(&stems_root).unwrap();
        let id = TrackId::new("/music/track.wav");
        let old_path = stems_root.join("old.stem.mp4");
        std::fs::write(&old_path, b"old").unwrap();
        let staged = staged_stem_cache_path(&stems_root, &id);
        assert_ne!(staged, old_path);
        assert_ne!(staged, staged_stem_cache_path(&stems_root, &id));
        assert!(staged.to_string_lossy().ends_with(".stem.mp4"));
        let staging = stems_root.join(".staging");
        assert_eq!(staged.parent(), Some(staging.as_path()));

        let result = write_staged_stem(&staged, |path| {
            std::fs::write(path, b"partial").unwrap();
            Err("encode failed".into())
        });
        assert!(result.is_err());
        assert_eq!(std::fs::read(&old_path).unwrap(), b"old");
        assert!(!staged.exists());
    }

    #[test]
    fn cache_matches_source_file_uses_path_mtime_size_prefix() {
        let dir = tempfile::tempdir().unwrap();
        let source = dir.path().join("track.wav");
        std::fs::write(&source, b"pcm").unwrap();
        let (mtime, size) = source_file_mtime_size(&source);
        let info = TrackStemsInfo {
            backend: "htdemucs_mixxx_v1/cpu".into(),
            source_fingerprint: format!("v1:{}:{}:{}:48000:2:100", source.display(), mtime, size),
            format: "opus".into(),
            sample_rate: 48_000,
            path: dir.path().join("cache.stem.mp4"),
            generated_at: "1".into(),
        };
        assert!(cache_matches_source_file(&info, &source));

        std::fs::write(&source, b"pcm-changed").unwrap();
        assert!(!cache_matches_source_file(&info, &source));
    }
}
