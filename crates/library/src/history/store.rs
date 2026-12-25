//! SQLite index for history sessions.

use std::collections::{HashMap, HashSet};
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError};
use std::time::SystemTime;

#[cfg(test)]
use std::cell::Cell;

use library_core::{LibraryError, Result};
use sea_orm::sea_query::OnConflict;
use sea_orm::{ColumnTrait, EntityTrait, QueryFilter, QueryOrder, Set};

use crate::db::{self, Db};
use crate::entity::{history_sessions, HistorySessionEntity};
use crate::history::recorder;
use crate::history::xspf::{self, HistoryDocument};

#[derive(Clone, Debug, PartialEq)]
pub struct HistorySessionRow {
    pub id: String,
    pub xspf_path: String,
    pub title: String,
    pub started_at: String,
    pub last_activity_at: String,
    pub closed: bool,
    pub entry_count: u32,
}

/// One distinct track from a history session, in first-play order.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SessionPreviewTrack {
    pub track_id: Option<String>,
    pub location: String,
}

/// The summary a history session row needs: cover tracks and BPM range.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct SessionPreview {
    pub tracks: Vec<SessionPreviewTrack>,
    pub min_bpm: Option<f64>,
    pub max_bpm: Option<f64>,
}

/// A track's imported play-count baseline plus the history sessions to scan.
///
/// Built under the library lock by `LibraryManager::play_count_snapshot`, so
/// [`resolve_play_count`] can do the file I/O later with no lock held.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PlayCountSnapshot {
    pub track_id: String,
    pub baseline: i64,
    pub track_path: Option<String>,
    pub session_paths: Vec<PathBuf>,
}

/// File identity for a cached session summary: path, byte length, and mtime.
type SessionKey = (PathBuf, u64, Option<SystemTime>);

// Counts sessions actually read and parsed on the current thread.
//
// Test-only: it exists so a test can prove a resolve consults the cache before
// parsing. It is thread-local rather than global because the test binary runs
// its other play-count tests on parallel threads, and a shared counter would
// race with their parses.
#[cfg(test)]
thread_local! {
    static SESSION_PARSE_COUNT: Cell<usize> = const { Cell::new(0) };
}

/// What one session contributes to play counts: how many plays it records per
/// track, and per `file://` location for entries committed without a track id.
///
/// Only counts are retained, never the entries' text or the parsed document, so
/// a cached session costs a few map entries instead of its whole entry list.
#[derive(Default)]
struct SessionSummary {
    by_track_id: HashMap<String, u32>,
    by_location: HashMap<String, u32>,
    preview_tracks: Vec<SessionPreviewTrack>,
    min_bpm: Option<f64>,
    max_bpm: Option<f64>,
}

impl SessionSummary {
    fn from_document(document: &HistoryDocument) -> Self {
        let mut summary = Self::default();
        let mut seen_tracks = HashSet::new();
        for entry in &document.entries {
            // An entry with a track id counts for that id only; one without an
            // id can only be matched through its location later.
            let counts = match entry.track_id {
                Some(_) => &mut summary.by_track_id,
                None => &mut summary.by_location,
            };
            let key = entry.track_id.as_deref().unwrap_or(entry.location.as_str());
            let count = counts.entry(key.to_owned()).or_default();
            *count = count.saturating_add(1);

            if summary.preview_tracks.len() < 4 {
                let distinct_key = match entry.track_id.as_deref() {
                    Some(id) => format!("id:{id}"),
                    None => format!("loc:{}", entry.location),
                };
                if seen_tracks.insert(distinct_key) {
                    summary.preview_tracks.push(SessionPreviewTrack {
                        track_id: entry.track_id.clone(),
                        location: entry.location.clone(),
                    });
                }
            }
            if let Some(bpm) = entry.bpm.filter(|value| value.is_finite()) {
                summary.min_bpm = Some(summary.min_bpm.map_or(bpm, |low| low.min(bpm)));
                summary.max_bpm = Some(summary.max_bpm.map_or(bpm, |high| high.max(bpm)));
            }
        }
        summary
    }

    fn preview(&self) -> SessionPreview {
        SessionPreview {
            tracks: self.preview_tracks.clone(),
            min_bpm: self.min_bpm,
            max_bpm: self.max_bpm,
        }
    }

    /// Plays this session contributes to `track_id`.
    ///
    /// An entry with a track id matches only that id; an entry without one
    /// matches only the exact canonical `file://` URI. Both branches can match
    /// the same track, and each entry counts once in whichever branch it is in.
    fn plays_for(&self, track_id: &str, canonical_uri: Option<&str>) -> u32 {
        let mut plays = self.by_track_id.get(track_id).copied().unwrap_or(0);
        if let Some(uri) = canonical_uri {
            plays = plays.saturating_add(self.by_location.get(uri).copied().unwrap_or(0));
        }
        plays
    }
}

/// Process-wide cache of per-session play summaries used by play counts.
///
/// Retained history is never pruned, so re-parsing every session on each lookup
/// would grow with the user's lifetime of sets. The [`SessionKey`] carries the
/// file's length and modification time, so a rewritten session misses the cache
/// instead of serving a stale count.
///
/// The cache is bounded by the *current* history, not by a fixed entry cap:
/// each resolve prunes summaries whose session is no longer retained, so memory
/// is proportional to the retained history summaries rather than to process
/// lifetime. A fixed cap below the session count would be worse than useless
/// here: the full sequential scan visits every session, so it would evict the
/// entries the same pass is about to read, and every lookup would reparse the
/// whole history.
struct PlayCountCache {
    summaries: HashMap<SessionKey, Arc<SessionSummary>>,
}

impl PlayCountCache {
    fn new() -> Self {
        Self {
            summaries: HashMap::new(),
        }
    }

    fn get(&self, key: &SessionKey) -> Option<Arc<SessionSummary>> {
        self.summaries.get(key).map(Arc::clone)
    }

    fn insert(&mut self, key: SessionKey, summary: Arc<SessionSummary>) {
        // A rewrite changes the key but not the path; drop the superseded
        // summary so a session keeps at most one cached entry.
        self.summaries
            .retain(|(cached, _, _), _| cached.as_path() != key.0.as_path());
        self.summaries.insert(key, summary);
    }

    /// Drops summaries for sessions that are no longer in the history.
    fn retain(&mut self, session_paths: &[PathBuf]) {
        let retained: HashSet<&Path> = session_paths.iter().map(PathBuf::as_path).collect();
        self.summaries
            .retain(|(path, _, _), _| retained.contains(path.as_path()));
    }
}

fn play_count_cache() -> &'static Mutex<PlayCountCache> {
    static CACHE: OnceLock<Mutex<PlayCountCache>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(PlayCountCache::new()))
}

/// A panic while holding the cache lock must not wedge play counts forever.
fn lock_play_count_cache() -> MutexGuard<'static, PlayCountCache> {
    play_count_cache()
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
}

fn stat_error(err: std::io::Error) -> LibraryError {
    LibraryError::Backend {
        backend: "history",
        message: err.to_string(),
    }
}

/// Parses a session into its play summary, reusing the cached summary when the
/// file's length and modification time still match.
///
/// `Ok(None)` means the session vanished: a file or directory that no longer
/// exists contributes nothing to the count.
///
/// On a miss the file is read and parsed once, then its summary is cached under
/// the stat key above. On a rewrite the changed length or mtime yields a new
/// key, so the next resolve reparses the file; inserting the new summary drops
/// the superseded entry for the same path.
///
/// Lookup, parse and insert share one lock scope, and that is deliberate: two
/// overlapping resolves of the same session must not both parse it. Holding the
/// lock across the parse is accepted because parsing here is cheap (a small
/// local file, no network) and this path only runs for the open drawer.
fn load_session_summary(path: &Path) -> Result<Option<Arc<SessionSummary>>> {
    let metadata = match std::fs::metadata(path) {
        Ok(metadata) => metadata,
        Err(err) if err.kind() == ErrorKind::NotFound => return Ok(None),
        Err(err) => return Err(stat_error(err)),
    };
    let key = (path.to_path_buf(), metadata.len(), metadata.modified().ok());

    let mut cache = lock_play_count_cache();
    if let Some(summary) = cache.get(&key) {
        return Ok(Some(summary));
    }

    #[cfg(test)]
    SESSION_PARSE_COUNT.with(|count| count.set(count.get() + 1));

    let document = match xspf::read_document(path) {
        Ok(document) => document,
        Err(err) => {
            // The session can be removed between the stat above and this read;
            // it then contributes nothing, exactly like one missing up front.
            return match std::fs::metadata(path) {
                Err(stat) if stat.kind() == ErrorKind::NotFound => Ok(None),
                _ => Err(err),
            };
        }
    };
    let summary = Arc::new(SessionSummary::from_document(&document));
    cache.insert(key, Arc::clone(&summary));
    Ok(Some(summary))
}

/// Loads a session's cover/BPM preview through the shared summary cache.
///
/// Missing files yield `Ok(None)` so a stale session row can still render with
/// plain tiles instead of failing. Other stat/read/parse failures are returned
/// to the caller, which may treat them as an empty preview in the UI.
pub fn load_session_preview(path: &Path) -> Result<Option<SessionPreview>> {
    Ok(load_session_summary(path)?.map(|summary| summary.preview()))
}

/// Drops cached summaries for sessions that are no longer in the history.
///
/// Called once per resolve with the snapshot's session list, so the cache
/// tracks retained history instead of growing for the life of the process.
fn retain_only_cached_sessions(session_paths: &[PathBuf]) {
    lock_play_count_cache().retain(session_paths);
}

/// Adds the plays recorded in the snapshot's session files to its baseline.
///
/// Each committed entry counts once: an entry with a track id matches only that
/// id, while an entry without one falls back to the exact canonical `file://`
/// URI of the track. A session file that no longer exists contributes nothing;
/// any other read or parse failure is returned as an error. Per-session
/// summaries are cached by file state, so repeated lookups do not re-read the
/// retained history; each pass first drops summaries for sessions that are no
/// longer retained.
pub fn resolve_play_count(snapshot: &PlayCountSnapshot) -> Result<i64> {
    retain_only_cached_sessions(&snapshot.session_paths);
    let canonical_uri = snapshot
        .track_path
        .as_deref()
        .map(|path| recorder::file_uri(Some(path)));
    let mut total = snapshot.baseline;
    for path in &snapshot.session_paths {
        let Some(summary) = load_session_summary(path)? else {
            continue;
        };
        let plays = summary.plays_for(snapshot.track_id.as_str(), canonical_uri.as_deref());
        total = total.saturating_add(i64::from(plays));
    }
    Ok(total)
}

pub fn history_dir_for_db(db_path: &Path) -> PathBuf {
    db_path
        .parent()
        .unwrap_or_else(|| Path::new("."))
        .join("history")
}

pub fn list_sessions(db: &Db) -> Result<Vec<HistorySessionRow>> {
    let rows = HistorySessionEntity::find()
        .order_by_desc(history_sessions::Column::StartedAt)
        .all(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(rows.into_iter().map(row_from_model).collect())
}

pub fn get_session(db: &Db, id: &str) -> Result<Option<HistorySessionRow>> {
    let row = HistorySessionEntity::find_by_id(id)
        .one(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(row.map(row_from_model))
}

pub fn active_session(db: &Db) -> Result<Option<HistorySessionRow>> {
    let row = HistorySessionEntity::find()
        .filter(history_sessions::Column::Closed.eq(0))
        .order_by_desc(history_sessions::Column::StartedAt)
        .one(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(row.map(row_from_model))
}

pub fn upsert_session_index(db: &Db, doc: &HistoryDocument, xspf_path: &Path) -> Result<()> {
    let active = history_sessions::ActiveModel {
        id: Set(doc.session.id.clone()),
        xspf_path: Set(xspf_path.to_string_lossy().into_owned()),
        title: Set(doc.session.title.clone()),
        started_at: Set(doc.session.started_at.clone()),
        last_activity_at: Set(doc.session.last_activity_at.clone()),
        closed: Set(if doc.session.closed { 1 } else { 0 }),
        entry_count: Set(doc.entries.len() as i32),
    };
    HistorySessionEntity::insert(active)
        .on_conflict(
            OnConflict::column(history_sessions::Column::Id)
                .update_columns([
                    history_sessions::Column::Title,
                    history_sessions::Column::LastActivityAt,
                    history_sessions::Column::Closed,
                    history_sessions::Column::EntryCount,
                ])
                .to_owned(),
        )
        .exec(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(())
}

pub fn delete_session_index(db: &Db, id: &str) -> Result<()> {
    HistorySessionEntity::delete_by_id(id)
        .exec(db.conn()?.as_connection())
        .map_err(db::db_err)?;
    Ok(())
}

pub fn load_document(path: &Path) -> Result<HistoryDocument> {
    xspf::read_document(path)
}

pub fn save_document(path: &Path, doc: &HistoryDocument) -> Result<()> {
    xspf::write_document(path, doc)
}

fn row_from_model(model: history_sessions::Model) -> HistorySessionRow {
    HistorySessionRow {
        id: model.id,
        xspf_path: model.xspf_path,
        title: model.title,
        started_at: model.started_at,
        last_activity_at: model.last_activity_at,
        closed: model.closed != 0,
        entry_count: model.entry_count.max(0) as u32,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    use std::time::Duration;

    use audio_core::CrossfaderAssign;
    use library_core::{TrackMetadata, WritableLibrary};

    use crate::history::recorder::{DeckPlaySnapshot, HistorySettings};
    use crate::history::xspf::{write_document, HistoryEntry};
    use crate::{LibraryBuses, LibraryConfig, LibraryManager, TrackId};

    /// Serialises tests that share the process-wide play-count cache.
    ///
    /// A resolve prunes every cached session missing from its own snapshot, so
    /// a parallel test resolving a different library would evict this test's
    /// entries and turn a cache-hit assertion into a reparse.
    static PLAY_COUNT_TEST_LOCK: Mutex<()> = Mutex::new(());

    fn play_count_test_lock() -> MutexGuard<'static, ()> {
        PLAY_COUNT_TEST_LOCK
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    /// A lock-guarded session document that no test has written yet.
    ///
    /// The guard has to outlive the test body, so it comes back with the
    /// temporary directory instead of being acquired inside each test.
    fn play_count_session() -> (
        MutexGuard<'static, ()>,
        tempfile::TempDir,
        PathBuf,
        HistoryDocument,
    ) {
        let guard = play_count_test_lock();
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("session.xspf");
        let doc = HistoryDocument::new_session("Set");
        (guard, dir, path, doc)
    }

    struct Fixture {
        _dir: tempfile::TempDir,
        _lock: MutexGuard<'static, ()>,
        db_path: PathBuf,
        lib: LibraryManager,
    }

    fn settings(enabled: bool) -> HistorySettings {
        HistorySettings {
            enabled,
            session_idle_minutes: 60,
            min_play_seconds: 1,
            min_deck_volume: 0.2,
        }
    }

    fn fixture() -> Fixture {
        let lock = play_count_test_lock();
        let dir = tempfile::tempdir().expect("tempdir");
        let db_path = dir.path().join("library.db");
        let mut lib = LibraryManager::open(&db_path, LibraryConfig::default()).expect("library");
        lib.set_buses(LibraryBuses::new());
        lib.set_history_settings(settings(true));
        Fixture {
            _dir: dir,
            _lock: lock,
            db_path,
            lib,
        }
    }

    /// The real file behind a fixture path, so tag reads see what the test meant.
    fn fixture_track_path(fx: &Fixture, path: &str) -> PathBuf {
        fx._dir.path().join(format!(
            "{}.wav",
            path.trim_start_matches('/').replace('/', "_")
        ))
    }

    /// Imports a track through the normal insert path with a fixed baseline.
    fn add_track(fx: &mut Fixture, path: &str, baseline: i64) -> TrackId {
        // Adapter imports read the baseline from the file, so write a real one.
        let file = fixture_track_path(fx, path);
        if baseline == 0 {
            crate::tests::write_minimal_wav(&file);
        } else {
            crate::tests::write_tagged_wav(
                &file,
                &crate::tests::serato_play_count_tag(&baseline.to_string()),
            );
        }
        fx.lib
            .import_track(&file, &TrackMetadata::default())
            .expect("import")
            .source
            .id()
            .clone()
    }

    fn play_count(fx: &mut Fixture, id: &TrackId) -> i64 {
        let snapshot = fx.lib.play_count_snapshot(id).expect("snapshot");
        resolve_play_count(&snapshot).expect("resolve")
    }

    fn playing(track_id: Option<&str>, path: &str, volume: f32) -> DeckPlaySnapshot {
        DeckPlaySnapshot {
            playing: true,
            volume,
            crossfader_assign: CrossfaderAssign::A,
            track_id: track_id.map(str::to_string),
            track_path: Some(path.to_string()),
            title: None,
            artist: None,
            album: None,
            bpm: None,
            key: None,
            isrc: None,
            duration_ms: None,
        }
    }

    fn stopped(track_id: Option<&str>, path: &str) -> DeckPlaySnapshot {
        DeckPlaySnapshot {
            playing: false,
            ..playing(track_id, path, 1.0)
        }
    }

    fn deck(fx: &mut Fixture, deck_id: usize, snapshot: DeckPlaySnapshot) {
        fx.lib
            .history_on_deck_updated(deck_id, snapshot)
            .expect("deck");
    }

    fn tick(fx: &mut Fixture) {
        fx.lib.history_tick().expect("tick");
    }

    /// Starts a play, holds it past the configured threshold, commits, then ends it.
    fn qualifying_play(fx: &mut Fixture, deck_id: usize, track_id: Option<&str>, path: &str) {
        deck(fx, deck_id, playing(track_id, path, 1.0));
        std::thread::sleep(Duration::from_millis(1_100));
        tick(fx);
        deck(fx, deck_id, stopped(track_id, path));
    }

    fn entry(id: &str, track_id: Option<&str>, location: &str) -> HistoryEntry {
        HistoryEntry {
            id: id.into(),
            deck: 0,
            track_id: track_id.map(str::to_string),
            location: location.into(),
            title: None,
            artist: None,
            album: None,
            duration_sec: None,
            bpm: None,
            key: None,
            isrc: None,
            started_at: "2026-12-01T00:00:00Z".into(),
            ended_at: None,
            played_duration_ms: None,
        }
    }

    #[test]
    fn play_count_starts_at_the_imported_baseline() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);

        assert_eq!(play_count(&mut fx, &untagged), 0);
        assert_eq!(play_count(&mut fx, &tagged), 12);
        assert!(fx
            .lib
            .play_count_snapshot(&untagged)
            .expect("snapshot")
            .session_paths
            .is_empty());
    }

    #[test]
    fn play_count_adds_one_after_a_qualifying_play() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);

        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");
        qualifying_play(&mut fx, 0, Some(tagged.as_str()), "/music/tagged.flac");

        assert_eq!(play_count(&mut fx, &untagged), 1);
        assert_eq!(play_count(&mut fx, &tagged), 13);
    }

    #[test]
    fn play_count_ignores_short_and_quiet_plays() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);

        // Ends before the configured duration.
        deck(
            &mut fx,
            0,
            playing(Some(untagged.as_str()), "/music/untagged.flac", 1.0),
        );
        tick(&mut fx);
        deck(
            &mut fx,
            0,
            stopped(Some(untagged.as_str()), "/music/untagged.flac"),
        );

        // Holds past the duration but stays under the effective volume gate.
        deck(
            &mut fx,
            0,
            playing(Some(tagged.as_str()), "/music/tagged.flac", 0.1),
        );
        std::thread::sleep(Duration::from_millis(1_100));
        tick(&mut fx);
        deck(
            &mut fx,
            0,
            stopped(Some(tagged.as_str()), "/music/tagged.flac"),
        );

        assert_eq!(play_count(&mut fx, &untagged), 0);
        assert_eq!(play_count(&mut fx, &tagged), 12);
    }

    #[test]
    fn play_count_survives_end_updates_reopen_and_refresh() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);
        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");
        qualifying_play(&mut fx, 0, Some(tagged.as_str()), "/music/tagged.flac");

        // Ending the plays filled in the committed entries without duplicating them.
        let session_id = fx.lib.list_history_sessions().expect("sessions")[0]
            .id
            .clone();
        let entries = fx
            .lib
            .history_session_entries(&session_id)
            .expect("entries");
        assert_eq!(entries.len(), 2);
        assert!(entries
            .iter()
            .all(|e| e.ended_at.is_some() && e.played_duration_ms.is_some()));

        fx.lib = LibraryManager::open(&fx.db_path, LibraryConfig::default()).expect("reopen");
        assert_eq!(play_count(&mut fx, &untagged), 1);
        assert_eq!(play_count(&mut fx, &tagged), 13);

        // A refresh carrying a new tag value keeps the stored baseline.
        add_track(&mut fx, "/music/untagged.flac", 99);
        add_track(&mut fx, "/music/tagged.flac", 99);
        add_track(&mut fx, "/music/untagged.flac", 99);
        add_track(&mut fx, "/music/tagged.flac", 99);
        assert_eq!(play_count(&mut fx, &untagged), 1);
        assert_eq!(play_count(&mut fx, &tagged), 13);
    }

    #[test]
    fn play_count_counts_distinct_qualifying_plays() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);
        let unrelated = add_track(&mut fx, "/music/unrelated.flac", 3);

        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");
        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");
        qualifying_play(&mut fx, 0, Some(tagged.as_str()), "/music/tagged.flac");
        qualifying_play(&mut fx, 0, Some(tagged.as_str()), "/music/tagged.flac");

        assert_eq!(play_count(&mut fx, &untagged), 2);
        assert_eq!(play_count(&mut fx, &tagged), 14);
        assert_eq!(play_count(&mut fx, &unrelated), 3);
    }

    #[test]
    fn play_count_sums_across_retained_sessions() {
        let mut fx = fixture();
        let track = add_track(&mut fx, "/music/sessions.flac", 10);
        qualifying_play(&mut fx, 0, Some(track.as_str()), "/music/sessions.flac");

        fx.lib.history_new_session().expect("new session");
        qualifying_play(&mut fx, 0, Some(track.as_str()), "/music/sessions.flac");

        assert_eq!(fx.lib.list_history_sessions().expect("sessions").len(), 2);
        assert_eq!(play_count(&mut fx, &track), 12);
    }

    #[test]
    fn play_count_skips_plays_while_history_is_disabled() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);
        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");

        fx.lib.set_history_settings(settings(false));
        deck(
            &mut fx,
            0,
            playing(Some(untagged.as_str()), "/music/untagged.flac", 1.0),
        );
        std::thread::sleep(Duration::from_millis(1_100));
        tick(&mut fx);
        deck(
            &mut fx,
            0,
            stopped(Some(untagged.as_str()), "/music/untagged.flac"),
        );
        assert_eq!(play_count(&mut fx, &untagged), 1);
        assert_eq!(play_count(&mut fx, &tagged), 12);

        fx.lib.set_history_settings(settings(true));
        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");
        assert_eq!(play_count(&mut fx, &untagged), 2);
        assert_eq!(play_count(&mut fx, &tagged), 12);
    }

    #[test]
    fn play_count_keeps_saved_entries_when_settings_change() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);
        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");
        qualifying_play(&mut fx, 0, Some(tagged.as_str()), "/music/tagged.flac");

        fx.lib.set_history_settings(HistorySettings {
            enabled: true,
            session_idle_minutes: 60,
            min_play_seconds: 60,
            min_deck_volume: 0.9,
        });
        assert_eq!(play_count(&mut fx, &untagged), 1);
        assert_eq!(play_count(&mut fx, &tagged), 13);

        // The same play no longer qualifies, and nothing already saved is dropped.
        deck(
            &mut fx,
            0,
            playing(Some(untagged.as_str()), "/music/untagged.flac", 1.0),
        );
        tick(&mut fx);
        deck(
            &mut fx,
            0,
            stopped(Some(untagged.as_str()), "/music/untagged.flac"),
        );
        assert_eq!(play_count(&mut fx, &untagged), 1);
        assert_eq!(play_count(&mut fx, &tagged), 13);
    }

    #[test]
    fn play_count_returns_to_baseline_after_deleting_the_only_session() {
        let mut fx = fixture();
        let untagged = add_track(&mut fx, "/music/untagged.flac", 0);
        let tagged = add_track(&mut fx, "/music/tagged.flac", 12);
        qualifying_play(&mut fx, 0, Some(untagged.as_str()), "/music/untagged.flac");
        qualifying_play(&mut fx, 0, Some(tagged.as_str()), "/music/tagged.flac");

        let sessions = fx.lib.list_history_sessions().expect("sessions");
        assert_eq!(sessions.len(), 1);
        fx.lib
            .delete_history_session(&sessions[0].id)
            .expect("delete");

        assert_eq!(play_count(&mut fx, &untagged), 0);
        assert_eq!(play_count(&mut fx, &tagged), 12);
        assert!(fx
            .lib
            .play_count_snapshot(&tagged)
            .expect("snapshot")
            .session_paths
            .is_empty());
    }

    #[test]
    fn play_count_matches_entries_without_track_id_only_by_canonical_uri() {
        let mut fx = fixture();
        let track = add_track(&mut fx, "/music/uri.flac", 0);
        let canonical = fx
            .lib
            .play_count_snapshot(&track)
            .expect("snapshot")
            .track_path
            .expect("file path");
        // The library stores the canonical form, and a tempdir can sit behind
        // a symlink (macOS `/var` -> `/private/var`), so compare canonically.
        let expected = fixture_track_path(&fx, "/music/uri.flac");
        let expected = expected.canonicalize().expect("canonical path");
        assert_eq!(canonical, expected.to_string_lossy());

        // No id: matched by the exact canonical file URI.
        qualifying_play(&mut fx, 0, None, &canonical);
        assert_eq!(play_count(&mut fx, &track), 1);

        // No id: another location is not the canonical URI.
        qualifying_play(&mut fx, 0, None, "/music/elsewhere.flac");
        assert_eq!(play_count(&mut fx, &track), 1);

        // A different track id never falls back to the URI.
        qualifying_play(&mut fx, 0, Some("orphan-track"), &canonical);
        assert_eq!(play_count(&mut fx, &track), 1);
    }

    #[test]
    fn play_count_ignores_a_missing_session_file() {
        let mut fx = fixture();
        let track = add_track(&mut fx, "/music/gone.flac", 4);
        qualifying_play(&mut fx, 0, Some(track.as_str()), "/music/gone.flac");

        let snapshot = fx.lib.play_count_snapshot(&track).expect("snapshot");
        assert_eq!(snapshot.session_paths.len(), 1);
        std::fs::remove_file(&snapshot.session_paths[0]).expect("remove session");

        assert_eq!(resolve_play_count(&snapshot).expect("resolve"), 4);
    }

    #[test]
    fn play_count_errors_on_an_unreadable_session_file() {
        let mut fx = fixture();
        let track = add_track(&mut fx, "/music/broken.flac", 5);
        qualifying_play(&mut fx, 0, Some(track.as_str()), "/music/broken.flac");

        let snapshot = fx.lib.play_count_snapshot(&track).expect("snapshot");
        std::fs::write(&snapshot.session_paths[0], b"not an xspf document").expect("corrupt");

        assert!(resolve_play_count(&snapshot).is_err());
    }

    #[test]
    fn play_count_reflects_a_session_rewritten_after_a_cached_resolve() {
        let (_guard, _dir, path, mut doc) = play_count_session();
        doc.entries
            .push(entry("e1", Some("track-1"), "file:///music/a.flac"));
        write_document(&path, &doc).expect("write");

        let snapshot = PlayCountSnapshot {
            track_id: "track-1".into(),
            baseline: 0,
            track_path: None,
            session_paths: vec![path.clone()],
        };
        assert_eq!(resolve_play_count(&snapshot).expect("resolve"), 1);

        // The first resolve cached a summary for this session, so a changed
        // answer below must come from the file-state key, not a fresh parse.
        assert!(lock_play_count_cache()
            .summaries
            .keys()
            .any(|(cached, _, _)| cached == &path));

        // Rewriting through the normal write path must invalidate the cache
        // entry populated by the first resolve.
        doc.entries
            .push(entry("e2", Some("track-1"), "file:///music/a.flac"));
        write_document(&path, &doc).expect("rewrite");
        assert_eq!(resolve_play_count(&snapshot).expect("resolve"), 2);
    }

    #[test]
    fn play_count_keeps_tracks_separate_inside_a_cached_session() {
        let (_guard, _dir, path, mut doc) = play_count_session();
        doc.entries
            .push(entry("a1", Some("track-a"), "file:///music/a.flac"));
        doc.entries
            .push(entry("a2", Some("track-a"), "file:///music/a.flac"));
        doc.entries
            .push(entry("b1", Some("track-b"), "file:///music/b.flac"));
        write_document(&path, &doc).expect("write");

        let snapshot = |track_id: &str| PlayCountSnapshot {
            track_id: track_id.into(),
            baseline: 0,
            track_path: None,
            session_paths: vec![path.clone()],
        };

        // Every resolve after the first is served by the cached parse.
        assert_eq!(resolve_play_count(&snapshot("track-a")).expect("a"), 2);
        assert_eq!(resolve_play_count(&snapshot("track-b")).expect("b"), 1);
        assert_eq!(resolve_play_count(&snapshot("track-a")).expect("a"), 2);
    }

    #[test]
    fn play_count_consults_the_cache_before_parsing() {
        let (_guard, _dir, path, mut doc) = play_count_session();
        doc.entries
            .push(entry("e1", Some("track-1"), "file:///music/a.flac"));
        write_document(&path, &doc).expect("write");

        let snapshot = PlayCountSnapshot {
            track_id: "track-1".into(),
            baseline: 0,
            track_path: None,
            session_paths: vec![path.clone()],
        };

        assert_eq!(resolve_play_count(&snapshot).expect("first"), 1);
        let parsed = SESSION_PARSE_COUNT.with(Cell::get);

        // Same length and mtime: the cached summary must be reused, not re-read.
        assert_eq!(resolve_play_count(&snapshot).expect("cached"), 1);
        assert_eq!(
            SESSION_PARSE_COUNT.with(Cell::get),
            parsed,
            "an unchanged session was parsed again"
        );

        // A rewrite changes the file state, so the next resolve must parse it
        // again and see the new entry.
        doc.entries
            .push(entry("e2", Some("track-1"), "file:///music/a.flac"));
        write_document(&path, &doc).expect("rewrite");
        assert_eq!(resolve_play_count(&snapshot).expect("rewritten"), 2);
        assert!(
            SESSION_PARSE_COUNT.with(Cell::get) > parsed,
            "a rewritten session was served from the stale cache"
        );
    }

    #[test]
    fn play_count_cache_keeps_every_retained_session() {
        let mut cache = PlayCountCache::new();
        let key = |index: u64| (PathBuf::from(format!("/history/{index}.xspf")), index, None);

        // No fixed cap: every retained session stays cached, so a repeated
        // lookup never re-parses what an earlier pass already summarised.
        for index in 0..40 {
            cache.insert(key(index), Arc::new(SessionSummary::default()));
        }
        cache.retain(
            &(0..40)
                .map(|index| PathBuf::from(format!("/history/{index}.xspf")))
                .collect::<Vec<_>>(),
        );

        assert_eq!(cache.summaries.len(), 40);
        for index in 0..40 {
            assert!(cache.get(&key(index)).is_some(), "session {index} evicted");
        }
    }

    #[test]
    fn play_count_cache_drops_sessions_no_longer_in_history() {
        let mut cache = PlayCountCache::new();
        let path = |index: u64| PathBuf::from(format!("/history/{index}.xspf"));
        for index in 0..5 {
            cache.insert(
                (path(index), index, None),
                Arc::new(SessionSummary::default()),
            );
        }

        // Only sessions 1 and 4 are still retained.
        cache.retain(&[path(1), path(4)]);

        assert_eq!(cache.summaries.len(), 2);
        assert!(cache.get(&(path(1), 1, None)).is_some());
        assert!(cache.get(&(path(4), 4, None)).is_some());
        assert!(cache.get(&(path(0), 0, None)).is_none());
    }

    #[test]
    fn play_count_cache_keeps_only_the_current_summary_after_a_rewrite() {
        let mut cache = PlayCountCache::new();
        let path = PathBuf::from("/history/session.xspf");

        cache.insert((path.clone(), 1, None), Arc::new(SessionSummary::default()));
        cache.insert((path.clone(), 2, None), Arc::new(SessionSummary::default()));

        assert_eq!(cache.summaries.len(), 1);
        assert!(cache.get(&(path, 2, None)).is_some());
    }

    #[test]
    fn session_summary_splits_plays_by_id_and_location() {
        let mut doc = HistoryDocument::new_session("Set");
        doc.entries
            .push(entry("a1", Some("track-a"), "file:///music/a.flac"));
        doc.entries
            .push(entry("a2", Some("track-a"), "file:///music/a.flac"));
        doc.entries
            .push(entry("b1", Some("track-b"), "file:///music/b.flac"));
        // No id: only the location can match, even if the URI is track-a's.
        doc.entries.push(entry("c1", None, "file:///music/a.flac"));

        let summary = SessionSummary::from_document(&doc);

        assert_eq!(summary.by_track_id.get("track-a"), Some(&2));
        assert_eq!(summary.by_track_id.get("track-b"), Some(&1));
        assert_eq!(summary.by_location.get("file:///music/a.flac"), Some(&1));
        assert_eq!(
            summary.plays_for("track-a", Some("file:///music/a.flac")),
            3
        );
        assert_eq!(
            summary.plays_for("track-b", Some("file:///music/b.flac")),
            1
        );
        assert_eq!(summary.plays_for("track-b", None), 1);
        assert_eq!(summary.plays_for("other", None), 0);
    }

    #[test]
    fn session_preview_returns_four_distinct_tracks_in_play_order() {
        let (_guard, _dir, path, mut doc) = play_count_session();
        doc.entries
            .push(entry("a1", Some("track-a"), "file:///music/a.flac"));
        doc.entries
            .push(entry("a2", Some("track-a"), "file:///music/a2.flac"));
        doc.entries.push(entry("b1", None, "file:///music/b.flac"));
        doc.entries.push(entry("b2", None, "file:///music/b.flac"));
        doc.entries
            .push(entry("c1", Some("track-c"), "file:///music/c.flac"));
        doc.entries
            .push(entry("d1", Some("track-d"), "file:///music/d.flac"));
        doc.entries
            .push(entry("e1", Some("track-e"), "file:///music/e.flac"));
        write_document(&path, &doc).expect("write");

        let preview = load_session_preview(&path)
            .expect("preview")
            .expect("session exists");

        assert_eq!(
            preview.tracks,
            vec![
                SessionPreviewTrack {
                    track_id: Some("track-a".into()),
                    location: "file:///music/a.flac".into(),
                },
                SessionPreviewTrack {
                    track_id: None,
                    location: "file:///music/b.flac".into(),
                },
                SessionPreviewTrack {
                    track_id: Some("track-c".into()),
                    location: "file:///music/c.flac".into(),
                },
                SessionPreviewTrack {
                    track_id: Some("track-d".into()),
                    location: "file:///music/d.flac".into(),
                },
            ]
        );
    }

    #[test]
    fn session_preview_bpm_range_ignores_missing_values() {
        let (_guard, dir, path, mut doc) = play_count_session();
        let mut first = entry("a1", Some("track-a"), "file:///music/a.flac");
        first.bpm = Some(96.4);
        let mut second = entry("b1", Some("track-b"), "file:///music/b.flac");
        second.bpm = Some(78.2);
        let mut third = entry("c1", Some("track-c"), "file:///music/c.flac");
        third.bpm = Some(88.0);
        doc.entries.push(first);
        doc.entries.push(second);
        doc.entries.push(third);
        doc.entries
            .push(entry("d1", Some("track-d"), "file:///music/d.flac"));
        write_document(&path, &doc).expect("write");

        let preview = load_session_preview(&path)
            .expect("preview")
            .expect("session exists");
        assert_eq!(preview.min_bpm, Some(78.2));
        assert_eq!(preview.max_bpm, Some(96.4));

        let empty_path = dir.path().join("empty.xspf");
        let mut empty_doc = HistoryDocument::new_session("Empty");
        empty_doc
            .entries
            .push(entry("e1", Some("track-e"), "file:///music/e.flac"));
        write_document(&empty_path, &empty_doc).expect("write");
        let empty = load_session_preview(&empty_path)
            .expect("preview")
            .expect("session exists");
        assert_eq!(empty.min_bpm, None);
        assert_eq!(empty.max_bpm, None);
    }

    #[test]
    fn session_preview_returns_none_for_a_missing_file() {
        let (_guard, _dir, path, _doc) = play_count_session();
        assert!(load_session_preview(&path).expect("preview").is_none());
    }

    #[test]
    fn session_preview_refreshes_after_a_session_is_rewritten() {
        let (_guard, _dir, path, mut doc) = play_count_session();
        doc.entries
            .push(entry("a1", Some("track-a"), "file:///music/a.flac"));
        write_document(&path, &doc).expect("write");

        let first = load_session_preview(&path)
            .expect("first")
            .expect("session exists");
        assert_eq!(first.tracks.len(), 1);

        doc.entries
            .push(entry("b1", Some("track-b"), "file:///music/b.flac"));
        write_document(&path, &doc).expect("rewrite");
        let second = load_session_preview(&path)
            .expect("second")
            .expect("session exists");
        assert_eq!(second.tracks.len(), 2);
        assert_eq!(second.tracks[1].track_id.as_deref(), Some("track-b"));
    }

    /// A path whose parent component is a regular file fails with
    /// `NotADirectory`, which root cannot bypass (unlike mode bits).
    #[cfg(unix)]
    #[test]
    fn play_count_errors_when_a_session_path_cannot_be_stat_ed() {
        let _guard = play_count_test_lock();
        let dir = tempfile::tempdir().expect("tempdir");
        let blocker = dir.path().join("regular-file");
        std::fs::write(&blocker, b"not a directory").expect("regular file");
        let path = blocker.join("session.xspf");

        let snapshot = PlayCountSnapshot {
            track_id: "track-1".into(),
            baseline: 3,
            track_path: None,
            session_paths: vec![path],
        };
        assert!(resolve_play_count(&snapshot).is_err());
    }

    #[test]
    fn play_count_saturates_at_i64_max() {
        let (_guard, _dir, path, mut doc) = play_count_session();
        doc.entries
            .push(entry("e1", Some("track-1"), "file:///music/a.flac"));
        write_document(&path, &doc).expect("write");

        let snapshot = PlayCountSnapshot {
            track_id: "track-1".into(),
            baseline: i64::MAX,
            track_path: None,
            session_paths: vec![path],
        };
        assert_eq!(resolve_play_count(&snapshot).expect("resolve"), i64::MAX);
    }
}
