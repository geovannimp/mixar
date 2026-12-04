//! SQLite index for history sessions.

use std::collections::HashMap;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError};
use std::time::SystemTime;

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

/// How many per-session play summaries the cache retains.
///
/// Retained history is never pruned, so a multi-year library can exceed this
/// cap. Beyond it the least recently used summary is dropped and the next
/// lookup re-parses that one session: the cache stays bounded instead of
/// growing with the whole history.
const PLAY_COUNT_CACHE_CAPACITY: usize = 1024;

/// File identity for a cached session summary: path, byte length, and mtime.
type SessionKey = (PathBuf, u64, Option<SystemTime>);

/// What one session contributes to play counts: how many plays it records per
/// track, and per `file://` location for entries committed without a track id.
///
/// Only counts are retained, never the entries' text or the parsed document, so
/// a cached session costs a few map entries instead of its whole entry list.
#[derive(Default)]
struct SessionSummary {
    by_track_id: HashMap<String, u32>,
    by_location: HashMap<String, u32>,
}

impl SessionSummary {
    fn from_document(document: &HistoryDocument) -> Self {
        let mut summary = Self::default();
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
        }
        summary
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

struct CachedSummary {
    summary: Arc<SessionSummary>,
    last_used: u64,
}

/// Process-wide cache of per-session play summaries used by play counts.
///
/// Retained history is never pruned, so re-parsing every session on each lookup
/// would grow with the user's lifetime of sets. The [`SessionKey`] carries the
/// file's length and modification time, so a rewritten session misses the cache
/// instead of serving a stale count.
struct PlayCountCache {
    summaries: HashMap<SessionKey, CachedSummary>,
    clock: u64,
}

impl PlayCountCache {
    fn new() -> Self {
        Self {
            summaries: HashMap::new(),
            clock: 0,
        }
    }

    fn tick(&mut self) -> u64 {
        self.clock += 1;
        self.clock
    }

    fn get(&mut self, key: &SessionKey) -> Option<Arc<SessionSummary>> {
        let tick = self.tick();
        let cached = self.summaries.get_mut(key)?;
        cached.last_used = tick;
        Some(Arc::clone(&cached.summary))
    }

    fn insert(&mut self, key: SessionKey, summary: Arc<SessionSummary>) {
        let tick = self.tick();
        if self.summaries.len() >= PLAY_COUNT_CACHE_CAPACITY && !self.summaries.contains_key(&key) {
            let oldest = self
                .summaries
                .iter()
                .min_by_key(|(_, cached)| cached.last_used)
                .map(|(key, _)| key.clone());
            if let Some(oldest) = oldest {
                self.summaries.remove(&oldest);
            }
        }
        self.summaries.insert(
            key,
            CachedSummary {
                summary,
                last_used: tick,
            },
        );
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
/// Lookup, parse and insert share one lock scope. Two overlapping resolves of
/// the same session must not both parse it, and parsing here is cheap: a small
/// local file, no network, and this path only runs for the open drawer.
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

/// Adds the plays recorded in the snapshot's session files to its baseline.
///
/// Each committed entry counts once: an entry with a track id matches only that
/// id, while an entry without one falls back to the exact canonical `file://`
/// URI of the track. A session file that no longer exists contributes nothing;
/// any other read or parse failure is returned as an error. Per-session
/// summaries are cached by file state, so repeated lookups do not re-read the
/// retained history.
pub fn resolve_play_count(snapshot: &PlayCountSnapshot) -> Result<i64> {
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

    struct Fixture {
        _dir: tempfile::TempDir,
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
        let dir = tempfile::tempdir().expect("tempdir");
        let db_path = dir.path().join("library.db");
        let mut lib = LibraryManager::open(&db_path, LibraryConfig::default()).expect("library");
        lib.set_buses(LibraryBuses::new());
        lib.set_history_settings(settings(true));
        Fixture {
            _dir: dir,
            db_path,
            lib,
        }
    }

    /// Imports a track through the normal insert path with a fixed baseline.
    fn add_track(fx: &mut Fixture, path: &str, baseline: i64) -> TrackId {
        let metadata = TrackMetadata {
            serato_play_count_baseline: baseline,
            ..TrackMetadata::default()
        };
        fx.lib
            .import_track(Path::new(path), &metadata)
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
        assert_eq!(canonical, "/music/uri.flac");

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
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("session.xspf");
        let mut doc = HistoryDocument::new_session("Set");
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
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("session.xspf");
        let mut doc = HistoryDocument::new_session("Set");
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
    fn play_count_cache_evicts_the_least_recently_used_session() {
        let mut cache = PlayCountCache::new();
        let key = |index: u64| (PathBuf::from(format!("/history/{index}.xspf")), index, None);

        let first = Arc::new(SessionSummary::default());
        cache.insert(key(0), Arc::clone(&first));
        for index in 1..PLAY_COUNT_CACHE_CAPACITY as u64 {
            cache.insert(key(index), Arc::new(SessionSummary::default()));
        }
        assert_eq!(cache.summaries.len(), PLAY_COUNT_CACHE_CAPACITY);

        // Touching the oldest entry makes the next one the eviction candidate.
        let cached = cache.get(&key(0)).expect("cached summary");
        assert!(Arc::ptr_eq(&cached, &first));
        cache.insert(
            key(PLAY_COUNT_CACHE_CAPACITY as u64),
            Arc::new(SessionSummary::default()),
        );

        assert_eq!(cache.summaries.len(), PLAY_COUNT_CACHE_CAPACITY);
        assert!(cache.get(&key(0)).is_some());
        assert!(cache.get(&key(1)).is_none());
    }

    #[test]
    fn play_count_cache_retains_more_sessions_than_a_small_library() {
        let mut cache = PlayCountCache::new();
        let key = |index: u64| (PathBuf::from(format!("/history/{index}.xspf")), index, None);

        // Well past the old 32-session cap: none of these may be evicted, or a
        // repeated lookup would re-parse sessions it had already summarised.
        for index in 0..40 {
            cache.insert(key(index), Arc::new(SessionSummary::default()));
        }

        assert_eq!(cache.summaries.len(), 40);
        for index in 0..40 {
            assert!(cache.get(&key(index)).is_some(), "session {index} evicted");
        }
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

    /// A path whose parent component is a regular file fails with
    /// `NotADirectory`, which root cannot bypass (unlike mode bits).
    #[cfg(unix)]
    #[test]
    fn play_count_errors_when_a_session_path_cannot_be_stat_ed() {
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
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("session.xspf");
        let mut doc = HistoryDocument::new_session("Set");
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
