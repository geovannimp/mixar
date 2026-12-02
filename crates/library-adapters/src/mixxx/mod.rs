//! Read-only Mixxx library adapter.
//!
//! [`MixxxLibrary::open`] opens a Mixxx `mixxxdb.sqlite` read-only and loads the
//! track pool, playlists, crates, and watched directories into memory. The type
//! implements [`library_core::Library`] for browsing and
//! [`library_core::Migratable`] to copy the whole library into the user’s
//! canonical manager.

mod schema;

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

use library_core::{
    camelot_to_musical, path_label, path_under_folder, AudioSource, Collection, CollectionConfig,
    CollectionEntry, CollectionEntryId, CollectionId, CollectionType, ColorLabel, FileAudioSource,
    Library, LibraryError, Migratable, MigrateOptions, MigrateReport, NewCollection, Result,
    TrackId, TrackMetadata, WritableLibrary,
};
use rusqlite::{Connection, OpenFlags};

use schema::{backend, LibrarySchema};

/// Name of the catch-all collection that holds every imported Mixxx track.
const CATCH_ALL_NAME: &str = "Mixxx";

/// A track row loaded from the Mixxx `library` table.
#[derive(Clone, Debug)]
pub(crate) struct MixxxTrack {
    pub library_id: i64,
    pub path: PathBuf,
    pub metadata: TrackMetadata,
    /// File was absent on disk when the library was opened. Computed here so the
    /// migration's write phase never touches the filesystem.
    pub missing: bool,
}

#[derive(Clone, Debug)]
struct MixxxList {
    members: Vec<i64>,
    sortable: bool,
}

/// Counts used to confirm an import before running it.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct MixxxPreview {
    /// Non-deleted tracks in the Mixxx library.
    pub track_count: usize,
    /// Tracks whose file is currently absent on disk.
    pub missing_file_count: usize,
    /// Visible user playlists.
    pub playlist_count: usize,
    /// Crates.
    pub crate_count: usize,
    /// Watched root directories.
    pub folder_count: usize,
}

/// A read-only view over a Mixxx `mixxxdb.sqlite`.
pub struct MixxxLibrary {
    tracks: Vec<MixxxTrack>,
    track_index: HashMap<i64, usize>,
    collections: Vec<Collection>,
    /// Collection id → index into `collections`.
    collection_index: HashMap<String, usize>,
    lists: HashMap<String, MixxxList>,
    folders: Vec<(CollectionId, PathBuf)>,
    /// Folder collection id → index into `folders`.
    folder_index: HashMap<String, usize>,
}

impl MixxxLibrary {
    /// Open a Mixxx database read-only and load its contents.
    pub fn open(path: impl AsRef<Path>) -> Result<Self> {
        let path = path.as_ref();
        let conn = Connection::open_with_flags(
            path,
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(|e| backend(format!("open {}: {e}", path.display())))?;
        conn.execute_batch("PRAGMA query_only = 1;")
            .map_err(|e| backend(format!("set query_only: {e}")))?;

        let schema = schema::detect(&conn)?;

        let tracks = load_tracks(&conn, &schema)?;
        let mut track_index = HashMap::with_capacity(tracks.len());
        for (index, track) in tracks.iter().enumerate() {
            track_index.insert(track.library_id, index);
        }

        let folders = load_folders(&conn)?;
        let mut collections: Vec<Collection> = folders
            .iter()
            .map(|(id, path)| Collection {
                id: id.clone(),
                name: folder_name(path),
                config: CollectionConfig::Folder {
                    fs_path: path.clone(),
                    scan_folder_tree: true,
                },
            })
            .collect();

        let mut lists: HashMap<String, MixxxList> = HashMap::new();
        for (collection, members, sortable) in load_playlists(&conn)?
            .into_iter()
            .chain(load_crates(&conn)?)
        {
            lists.insert(
                collection.id.as_str().to_string(),
                MixxxList { members, sortable },
            );
            collections.push(collection);
        }

        collections.sort_by(|a, b| {
            a.name
                .to_lowercase()
                .cmp(&b.name.to_lowercase())
                .then_with(|| a.id.as_str().cmp(b.id.as_str()))
        });

        let collection_index = collections
            .iter()
            .enumerate()
            .map(|(index, collection)| (collection.id.as_str().to_string(), index))
            .collect();
        let folder_index = folders
            .iter()
            .enumerate()
            .map(|(index, (id, _))| (id.as_str().to_string(), index))
            .collect();

        Ok(Self {
            tracks,
            track_index,
            collections,
            collection_index,
            lists,
            folders,
            folder_index,
        })
    }

    /// Summary counts for an import confirmation.
    pub fn preview(&self) -> MixxxPreview {
        MixxxPreview {
            track_count: self.tracks.len(),
            missing_file_count: self.missing_file_count(),
            playlist_count: self.playlist_count(),
            crate_count: self.crate_count(),
            folder_count: self.folders.len(),
        }
    }

    /// Non-deleted tracks loaded from the Mixxx library.
    pub fn track_count(&self) -> usize {
        self.tracks.len()
    }

    /// Loaded tracks whose file is currently absent on disk.
    pub fn missing_file_count(&self) -> usize {
        self.tracks.iter().filter(|track| track.missing).count()
    }

    /// Visible user playlists.
    pub fn playlist_count(&self) -> usize {
        self.lists.values().filter(|list| list.sortable).count()
    }

    /// Crates.
    pub fn crate_count(&self) -> usize {
        self.lists.values().filter(|list| !list.sortable).count()
    }

    /// Watched root directories.
    pub fn folder_count(&self) -> usize {
        self.folders.len()
    }

    fn source(&self, track: &MixxxTrack) -> AudioSource {
        AudioSource::File(FileAudioSource::new(
            TrackId::new(format!("mixxx:track:{}", track.library_id)),
            track.path.clone(),
            track.metadata.clone(),
        ))
    }
}

impl Library for MixxxLibrary {
    fn name(&self) -> &'static str {
        "mixxx"
    }

    fn get_track(&self, id: &TrackId) -> Result<Option<AudioSource>> {
        let Some(library_id) = parse_track_id(id) else {
            return Ok(None);
        };
        Ok(self
            .track_index
            .get(&library_id)
            .map(|index| self.source(&self.tracks[*index])))
    }

    fn list_collections(&self) -> Result<Vec<Collection>> {
        Ok(self.collections.clone())
    }

    fn get_collection(&self, id: &CollectionId) -> Result<Option<Collection>> {
        Ok(self
            .collection_index
            .get(id.as_str())
            .map(|index| self.collections[*index].clone()))
    }

    fn list_collection_tracks(&self, collection_id: &CollectionId) -> Result<Vec<AudioSource>> {
        if let Some(index) = self.folder_index.get(collection_id.as_str()) {
            let folder = &self.folders[*index].1;
            return Ok(self
                .tracks
                .iter()
                .filter(|track| path_under_folder(&track.path, folder))
                .map(|track| self.source(track))
                .collect());
        }

        let Some(list) = self.lists.get(collection_id.as_str()) else {
            return Err(LibraryError::NotFound(collection_id.to_string()));
        };
        Ok(list
            .members
            .iter()
            .filter_map(|library_id| self.track_index.get(library_id))
            .map(|index| self.source(&self.tracks[*index]))
            .collect())
    }

    fn list_collection_entries(
        &self,
        collection_id: &CollectionId,
    ) -> Result<Vec<CollectionEntry>> {
        let Some(list) = self.lists.get(collection_id.as_str()) else {
            if self.folder_index.contains_key(collection_id.as_str()) {
                return Err(LibraryError::WrongCollectionType {
                    expected: "playlist",
                    got: "folder",
                });
            }
            return Err(LibraryError::NotFound(collection_id.to_string()));
        };
        Ok(list
            .members
            .iter()
            .filter(|library_id| self.track_index.contains_key(library_id))
            .enumerate()
            .map(|(index, library_id)| CollectionEntry {
                id: CollectionEntryId::new(format!("{}:entry:{index}", collection_id)),
                collection_id: collection_id.clone(),
                track_id: TrackId::new(format!("mixxx:track:{library_id}")),
                position: list.sortable.then_some(index as i32),
            })
            .collect())
    }
}

impl Migratable for MixxxLibrary {
    fn migrate(
        &self,
        target: &mut dyn WritableLibrary,
        options: &MigrateOptions,
    ) -> Result<MigrateReport> {
        let mut report = MigrateReport::default();

        // Snapshot the target once, before any mutation: folder ids detect
        // already-registered watched directories, and list names make re-imports
        // idempotent.
        let mut existing_folder_ids: HashSet<String> = HashSet::new();
        let mut existing_lists: HashSet<(String, bool)> = HashSet::new();
        let existing_collections = target.list_collections()?;
        for collection in &existing_collections {
            match collection.collection_type() {
                CollectionType::Folder => {
                    existing_folder_ids.insert(collection.id.as_str().to_string());
                }
                CollectionType::Playlist => {
                    existing_lists
                        .insert((collection.name.trim().to_string(), collection.sortable()));
                }
            }
        }

        // Import every loaded track once, remembering the target id per Mixxx id.
        let mut target_ids: HashMap<i64, TrackId> = HashMap::with_capacity(self.tracks.len());
        for track in &self.tracks {
            match target.import_track(&track.path, &track.metadata) {
                Ok(imported) => {
                    if imported.created {
                        report.tracks_added += 1;
                    } else {
                        report.tracks_updated += 1;
                    }
                    if track.missing {
                        report.tracks_missing_files += 1;
                    }
                    target_ids.insert(track.library_id, imported.source.id().clone());
                }
                Err(err) => {
                    report.failed += 1;
                    report
                        .errors
                        .push(format!("{}: {err}", path_label(&track.path)));
                }
            }
        }

        if options.include_folders {
            for (_, path) in &self.folders {
                if !path.is_dir() {
                    report.failed += 1;
                    report
                        .errors
                        .push(format!("watched directory missing: {}", path_label(path)));
                    continue;
                }
                match target.add_collection(&NewCollection::folder(path)) {
                    Ok(created) => {
                        if existing_folder_ids.insert(created.id.as_str().to_string()) {
                            report.folders_imported += 1;
                        } else {
                            report.collections_skipped += 1;
                        }
                    }
                    // The folder already backs a collection: a re-run skips it
                    // instead of failing the import.
                    Err(LibraryError::AlreadyExists(_)) => {
                        report.collections_skipped += 1;
                    }
                    Err(err) => {
                        report.failed += 1;
                        report.errors.push(format!("{}: {err}", path_label(path)));
                    }
                }
            }
        }

        // Tracks are only reachable through a collection, so every imported
        // track also goes into a catch-all "Mixxx" playlist (a set, so re-runs
        // merge instead of duplicating). This is created even when playlists,
        // crates, or folders are excluded, so nothing is lost.
        if !target_ids.is_empty() {
            let catch_all_id: Option<CollectionId> =
                match existing_collections.iter().find(|collection| {
                    collection.collection_type() == CollectionType::Playlist
                        && !collection.sortable()
                        && collection.name.trim() == CATCH_ALL_NAME
                }) {
                    Some(existing) => Some(existing.id.clone()),
                    None => match target
                        .add_collection(&NewCollection::playlist(CATCH_ALL_NAME, false))
                    {
                        Ok(created) => {
                            existing_lists.insert((CATCH_ALL_NAME.to_string(), false));
                            Some(created.id)
                        }
                        Err(err) => {
                            report.failed += 1;
                            report.errors.push(format!("{CATCH_ALL_NAME}: {err}"));
                            None
                        }
                    },
                };
            if let Some(catch_all_id) = catch_all_id {
                for track_id in target_ids.values() {
                    if let Err(err) = target.add_collection_entry(&catch_all_id, track_id, None) {
                        report.failed += 1;
                        report.errors.push(format!("{CATCH_ALL_NAME}: {err}"));
                    }
                }
            }
        }

        let mut lists: Vec<(&Collection, &Vec<i64>, bool)> = self
            .lists
            .iter()
            .filter_map(|(id, list)| {
                self.collection_index
                    .get(id)
                    .map(|index| (&self.collections[*index], &list.members, list.sortable))
            })
            .collect();
        lists.sort_by_key(|a| a.0.name.to_lowercase());

        for (collection, members, sortable) in lists {
            let include = if sortable {
                options.include_playlists
            } else {
                options.include_crates
            };
            if !include {
                continue;
            }

            // Dedupe by name+kind, but never collapse unnamed lists: a blank
            // name is not an identity, so each unnamed list imports.
            let name = collection.name.trim().to_string();
            let dedupe = options.skip_existing_lists && !name.is_empty();
            let key = (name.clone(), sortable);
            if dedupe && existing_lists.contains(&key) {
                report.collections_skipped += 1;
                continue;
            }

            let created = match target.add_collection(&NewCollection::playlist(&name, sortable)) {
                Ok(created) => {
                    // Only remember the list once it exists, so a failed
                    // add_collection does not suppress a retry later in the run.
                    if !name.is_empty() {
                        existing_lists.insert(key);
                    }
                    created
                }
                Err(err) => {
                    report.failed += 1;
                    report.errors.push(format!("{}: {err}", collection.name));
                    continue;
                }
            };

            for (position, library_id) in members.iter().enumerate() {
                let Some(track_id) = target_ids.get(library_id) else {
                    continue;
                };
                let position = sortable.then_some(position as i32);
                if let Err(err) = target.add_collection_entry(&created.id, track_id, position) {
                    report.failed += 1;
                    report.errors.push(format!("{}: {err}", collection.name));
                }
            }

            if sortable {
                report.playlists_imported += 1;
            } else {
                report.crates_imported += 1;
            }
        }

        Ok(report)
    }
}

/// Default Mixxx database location for the current OS, when it exists.
///
/// Mixxx stores `mixxxdb.sqlite` in a settings directory that varies by
/// install: native (`~/.mixxx`), Flatpak (`~/.var/app/org.mixxx.Mixxx/.mixxx`),
/// Snap (`~/snap/mixxx/...`), XDG (`$XDG_DATA_HOME/mixxx`), and the macOS /
/// Windows equivalents. The first existing candidate wins. `MIXXX_DATABASE`
/// (a file) and `MIXXX_SETTINGS_PATH` / `MIXXX_SETTINGS_DIR` (a directory)
/// override the search.
pub fn default_database_path() -> Option<PathBuf> {
    candidate_database_paths()
        .into_iter()
        .find(|path| path.is_file())
}

fn candidate_database_paths() -> Vec<PathBuf> {
    let mut candidates = Vec::new();
    if let Some(explicit) = nonempty_env("MIXXX_DATABASE") {
        candidates.push(explicit);
    }
    for key in ["MIXXX_SETTINGS_PATH", "MIXXX_SETTINGS_DIR"] {
        if let Some(dir) = nonempty_env(key) {
            candidates.push(dir.join("mixxxdb.sqlite"));
        }
    }

    let home = nonempty_env("HOME");
    let xdg_data_home = nonempty_env("XDG_DATA_HOME");
    let local_app_data = nonempty_env("LOCALAPPDATA");
    for dir in settings_dirs(
        home.as_deref(),
        xdg_data_home.as_deref(),
        local_app_data.as_deref(),
    ) {
        candidates.push(dir.join("mixxxdb.sqlite"));
    }
    candidates
}

fn settings_dirs(
    home: Option<&Path>,
    xdg_data_home: Option<&Path>,
    local_app_data: Option<&Path>,
) -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    if cfg!(target_os = "windows") {
        if let Some(local) = local_app_data {
            dirs.push(local.join("Mixxx"));
        }
    } else if cfg!(target_os = "macos") {
        if let Some(home) = home {
            dirs.push(home.join("Library/Application Support/Mixxx"));
        }
    } else {
        if let Some(home) = home {
            // Native install, then Flatpak and Snap sandboxes.
            dirs.push(home.join(".mixxx"));
            dirs.push(home.join(".var/app/org.mixxx.Mixxx/.mixxx"));
            dirs.push(home.join("snap/mixxx/current/.mixxx"));
            dirs.push(home.join("snap/mixxx/common/.mixxx"));
            dirs.push(home.join(".local/share/mixxx"));
        }
        if let Some(data) = xdg_data_home {
            dirs.push(data.join("mixxx"));
        }
    }
    dirs
}

fn nonempty_env(key: &str) -> Option<PathBuf> {
    std::env::var_os(key)
        .filter(|value| !value.is_empty())
        .map(PathBuf::from)
}

fn parse_track_id(id: &TrackId) -> Option<i64> {
    id.as_str().strip_prefix("mixxx:track:")?.parse().ok()
}

fn clean(value: Option<String>) -> Option<String> {
    value
        .map(|text| text.trim().to_string())
        .filter(|text| !text.is_empty())
}

fn folder_name(path: &Path) -> String {
    path.file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .filter(|name| !name.is_empty())
        .unwrap_or_else(|| path.display().to_string())
}

fn load_tracks(conn: &Connection, schema: &LibrarySchema) -> Result<Vec<MixxxTrack>> {
    let sql = format!(
        "SELECT {} FROM library l {} {}",
        schema.metadata_select(),
        schema.track_join(),
        schema.deleted_filter()
    );
    let mut stmt = conn
        .prepare(&sql)
        .map_err(|e| backend(format!("prepare track query: {e}")))?;
    let rows = stmt
        .query_map([], |row| {
            let library_id: i64 = row.get("id")?;
            let path: Option<String> = row.get("path")?;
            let metadata = metadata_from_row(row)?;
            Ok((library_id, path, metadata))
        })
        .map_err(|e| backend(format!("query tracks: {e}")))?;

    let mut tracks = Vec::new();
    for row in rows {
        let (library_id, path, metadata) = row.map_err(|e| backend(format!("read track: {e}")))?;
        let Some(path) = path.filter(|path| !path.trim().is_empty()) else {
            continue;
        };
        let path = PathBuf::from(path);
        let missing = !path.is_file();
        tracks.push(MixxxTrack {
            library_id,
            path,
            metadata,
            missing,
        });
    }
    Ok(tracks)
}

fn metadata_from_row(row: &rusqlite::Row<'_>) -> rusqlite::Result<TrackMetadata> {
    let bpm: Option<f64> = row.get("bpm")?;
    let key: Option<String> = row.get("key")?;
    let duration: Option<f64> = row.get("duration")?;
    let sample_rate: Option<i64> = row.get("samplerate")?;
    let channels: Option<i64> = row.get("channels")?;
    let bitrate: Option<i64> = row.get("bitrate")?;
    let replaygain: Option<f64> = row.get("replaygain")?;
    let rating: Option<i64> = row.get("rating")?;
    // Mixxx stores `color` as a 24-bit RGB integer (`0` black, `0xFFFFFF`
    // white), so only an in-range integer is a colour. A NULL, text, or wider
    // integer stays unimported instead of being truncated into another colour.
    let color_rgb = match row.get_ref("color")? {
        rusqlite::types::ValueRef::Integer(value) if (0..=0x00FF_FFFF).contains(&value) => {
            Some(value as u32)
        }
        _ => None,
    };
    let year: Option<String> = row.get("year")?;
    let track_number: Option<String> = row.get("tracknumber")?;
    let disc_number: Option<String> = row.get("discnumber")?;

    Ok(TrackMetadata {
        title: clean(row.get("title")?),
        artist: clean(row.get("artist")?),
        album: clean(row.get("album")?),
        genre: clean(row.get("genre")?),
        bpm: bpm.filter(|value| value.is_finite() && *value > 0.0),
        key: clean(key).map(|key| camelot_to_musical(&key).unwrap_or(key)),
        duration_ms: duration
            .filter(|value| value.is_finite() && *value > 0.0)
            .map(|value| (value * 1000.0).round().clamp(0.0, i32::MAX as f64) as i32),
        sample_rate: sample_rate
            .filter(|value| *value > 0)
            .map(|value| value.min(u32::MAX as i64) as u32),
        channels: channels
            .filter(|value| *value > 0)
            .map(|value| value.min(u16::MAX as i64) as u16),
        bitrate_kbps: bitrate
            .filter(|value| *value > 0)
            .map(|value| value.min(u32::MAX as i64) as u32),
        // Mixxx stores a linear ratio (1.0 = unity). 1.0 means "unset/neutral",
        // so it maps to `None` rather than a bogus 0 dB gain.
        replaygain_track_gain_db: replaygain
            .filter(|value| value.is_finite() && *value > 0.0 && *value != 1.0)
            .map(|value| 20.0 * value.log10()),
        comment: clean(row.get("comment")?),
        rating: rating
            .filter(|value| (1..=5).contains(value))
            .map(|value| value as u8),
        year: parse_leading_u16(year.as_deref()),
        track_number: parse_leading_u16(track_number.as_deref()),
        disc_number: parse_leading_u16(disc_number.as_deref()),
        // Exact RGB is kept even when no palette label matches (a custom hue,
        // black, white); `color_label` is that RGB's exact swatch, if any.
        color_rgb,
        color_label: color_rgb.and_then(ColorLabel::from_rgb),
        ..TrackMetadata::default()
    })
}

/// Leading decimal number of a text column (`"3"`, `"03"`, `"3/12"`).
fn parse_leading_u16(raw: Option<&str>) -> Option<u16> {
    let digits: String = raw?
        .trim()
        .chars()
        .take_while(char::is_ascii_digit)
        .collect();
    digits.parse().ok().filter(|value| *value > 0)
}

fn load_folders(conn: &Connection) -> Result<Vec<(CollectionId, PathBuf)>> {
    if !schema::table_exists(conn, "directories")? {
        return Ok(Vec::new());
    }

    let mut stmt = conn
        .prepare("SELECT directory FROM directories")
        .map_err(|e| backend(format!("prepare directories query: {e}")))?;
    let rows = stmt
        .query_map([], |row| row.get::<_, Option<String>>(0))
        .map_err(|e| backend(format!("query directories: {e}")))?;

    let mut folders = Vec::new();
    for row in rows {
        let directory = row.map_err(|e| backend(format!("read directory: {e}")))?;
        let Some(directory) = directory.filter(|value| !value.trim().is_empty()) else {
            continue;
        };
        let path = PathBuf::from(directory);
        folders.push((
            CollectionId::new(format!("mixxx:folder:{}", path.display())),
            path,
        ));
    }
    Ok(folders)
}

fn load_playlists(conn: &Connection) -> Result<Vec<(Collection, Vec<i64>, bool)>> {
    if !schema::table_exists(conn, "Playlists")? {
        return Ok(Vec::new());
    }

    // One membership query for every playlist, grouped in Rust (avoids N+1).
    let mut memberships = load_memberships(
        conn,
        "PlaylistTracks",
        "playlist_id",
        "ORDER BY playlist_id, position, id",
    )?;

    let mut stmt = conn
        .prepare(
            "SELECT id, name FROM Playlists WHERE COALESCE(hidden, 0) = 0 ORDER BY position, id",
        )
        .map_err(|e| backend(format!("prepare playlists query: {e}")))?;
    let rows = stmt
        .query_map([], |row| {
            Ok((row.get::<_, i64>(0)?, row.get::<_, Option<String>>(1)?))
        })
        .map_err(|e| backend(format!("query playlists: {e}")))?;

    let mut lists = Vec::new();
    for row in rows {
        let (id, name) = row.map_err(|e| backend(format!("read playlist: {e}")))?;
        let collection = Collection {
            id: CollectionId::new(format!("mixxx:playlist:{id}")),
            name: name.unwrap_or_default(),
            config: CollectionConfig::Playlist { sortable: true },
        };
        let members = memberships.remove(&id).unwrap_or_default();
        lists.push((collection, members, true));
    }
    Ok(lists)
}

fn load_crates(conn: &Connection) -> Result<Vec<(Collection, Vec<i64>, bool)>> {
    if !schema::table_exists(conn, "crates")? {
        return Ok(Vec::new());
    }

    let mut memberships =
        load_memberships(conn, "crate_tracks", "crate_id", "ORDER BY crate_id, rowid")?;

    let mut stmt = conn
        .prepare("SELECT id, name FROM crates ORDER BY name, id")
        .map_err(|e| backend(format!("prepare crates query: {e}")))?;
    let rows = stmt
        .query_map([], |row| {
            Ok((row.get::<_, i64>(0)?, row.get::<_, Option<String>>(1)?))
        })
        .map_err(|e| backend(format!("query crates: {e}")))?;

    let mut lists = Vec::new();
    for row in rows {
        let (id, name) = row.map_err(|e| backend(format!("read crate: {e}")))?;
        let collection = Collection {
            id: CollectionId::new(format!("mixxx:crate:{id}")),
            name: name.unwrap_or_default(),
            config: CollectionConfig::Playlist { sortable: false },
        };
        let members = memberships.remove(&id).unwrap_or_default();
        lists.push((collection, members, false));
    }
    Ok(lists)
}

/// Load all `(owner_id, track_id)` membership rows for a list table in one
/// query, grouped by owner. `table`, `owner_column`, and `order` are
/// `&'static str` so the SQL cannot be built from runtime input.
fn load_memberships(
    conn: &Connection,
    table: &'static str,
    owner_column: &'static str,
    order: &'static str,
) -> Result<HashMap<i64, Vec<i64>>> {
    if !schema::table_exists(conn, table)? {
        return Ok(HashMap::new());
    }
    let sql = format!("SELECT {owner_column}, track_id FROM {table} {order}");
    let mut stmt = conn
        .prepare(&sql)
        .map_err(|e| backend(format!("prepare {table} query: {e}")))?;
    let rows = stmt
        .query_map([], |row| Ok((row.get::<_, i64>(0)?, row.get::<_, i64>(1)?)))
        .map_err(|e| backend(format!("query {table}: {e}")))?;
    let mut memberships: HashMap<i64, Vec<i64>> = HashMap::new();
    for row in rows {
        let (owner, track) = row.map_err(|e| backend(format!("read {table} row: {e}")))?;
        memberships.entry(owner).or_default().push(track);
    }
    Ok(memberships)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn metadata_from_row_keeps_only_ratings_from_1_to_5() {
        let conn = rusqlite::Connection::open_in_memory().unwrap();
        let metadata = |rating: i64| {
            conn.query_row(
                "SELECT NULL AS bpm, NULL AS key, NULL AS duration,
                        NULL AS samplerate, NULL AS channels, NULL AS bitrate,
                        NULL AS replaygain, ?1 AS rating, NULL AS color,
                        NULL AS year,
                        NULL AS tracknumber, NULL AS discnumber, NULL AS title,
                        NULL AS artist, NULL AS album, NULL AS genre,
                        NULL AS comment",
                [rating],
                metadata_from_row,
            )
            .unwrap()
        };
        assert_eq!(metadata(4).rating, Some(4));
        assert_eq!(metadata(0).rating, None);
        assert_eq!(metadata(6).rating, None);
    }

    #[test]
    fn parses_leading_number_of_text_columns() {
        assert_eq!(parse_leading_u16(Some("3")), Some(3));
        assert_eq!(parse_leading_u16(Some("03")), Some(3));
        assert_eq!(parse_leading_u16(Some("3/12")), Some(3));
        assert_eq!(parse_leading_u16(Some("0")), None);
        assert_eq!(parse_leading_u16(Some("")), None);
        assert_eq!(parse_leading_u16(Some("abc")), None);
    }

    #[test]
    #[cfg(target_os = "linux")]
    fn settings_dirs_cover_native_flatpak_and_snap() {
        let home = Path::new("/home/user");
        let dirs = settings_dirs(Some(home), Some(Path::new("/home/user/.local/share")), None);
        assert!(dirs.contains(&home.join(".mixxx")));
        assert!(dirs.contains(&home.join(".var/app/org.mixxx.Mixxx/.mixxx")));
        assert!(dirs.contains(&home.join("snap/mixxx/current/.mixxx")));
        assert!(dirs.contains(&PathBuf::from("/home/user/.local/share/mixxx")));
    }
}
